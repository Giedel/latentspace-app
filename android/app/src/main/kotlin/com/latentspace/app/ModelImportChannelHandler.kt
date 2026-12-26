package com.latentspace.app

import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.Build
import android.provider.OpenableColumns
import android.util.Log
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

/**
 * Handles Android Storage Access Framework (SAF) file selection and copying
 * of .litertlm model files directly into app internal storage without ADB.
 */
class ModelImportChannelHandler(
    private val activity: Activity
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler, PluginRegistry.ActivityResultListener {

    companion object {
        private const val TAG = "ModelImportHandler"
        const val METHOD_CHANNEL = "com.latentspace/model_import"
        const val EVENT_CHANNEL = "com.latentspace/import_progress"
        const val REQUEST_CODE_PICK_MODEL = 2001

        private const val MIN_HEADROOM_BYTES = 256L * 1024 * 1024 // 256 MB
        private const val BUFFER_SIZE = 256 * 1024 // 256 KB buffer
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private var pendingResult: MethodChannel.Result? = null
    private var eventSink: EventChannel.EventSink? = null

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        eventSink = sink
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickAndImportModel" -> {
                if (pendingResult != null) {
                    result.error("ALREADY_PICKING", "File selection already in progress.", null)
                    return
                }
                pendingResult = result
                launchFilePicker()
            }
            "listImportedModels" -> {
                scope.launch {
                    try {
                        val models = getImportedModelsList()
                        mainHandler.post { result.success(models) }
                    } catch (e: IOException) {
                        reportPlatformError(result, "LIST_FAILED", "Unable to list model files.", e)
                    } catch (e: SecurityException) {
                        reportPlatformError(result, "LIST_FAILED", "Unable to access model files.", e)
                    }
                }
            }
            "getAvailableStorageBytes" -> {
                scope.launch {
                    try {
                        val targetDir = modelDirectory()
                        if (!targetDir.exists() && !targetDir.mkdirs()) {
                            throw IOException("Unable to create the model directory.")
                        }
                        if (!targetDir.isDirectory) {
                            throw IOException("The model path is not a directory.")
                        }
                        val availableBytes = targetDir.usableSpace
                        mainHandler.post { result.success(availableBytes) }
                    } catch (e: IOException) {
                        reportPlatformError(
                            result,
                            "STORAGE_QUERY_FAILED",
                            "Unable to check model storage.",
                            e
                        )
                    } catch (e: SecurityException) {
                        reportPlatformError(
                            result,
                            "STORAGE_QUERY_FAILED",
                            "Unable to access model storage.",
                            e
                        )
                    }
                }
            }
            "getModelDirectoryPath" -> {
                scope.launch {
                    try {
                        val directory = modelDirectory()
                        if (!directory.exists() && !directory.mkdirs()) {
                            throw IOException("Unable to create the model directory.")
                        }
                        if (!directory.isDirectory) {
                            throw IOException("The model path is not a directory.")
                        }
                        mainHandler.post { result.success(directory.canonicalPath) }
                    } catch (e: IOException) {
                        reportPlatformError(
                            result,
                            "MODEL_DIRECTORY_FAILED",
                            "Unable to access the model directory.",
                            e
                        )
                    } catch (e: SecurityException) {
                        reportPlatformError(
                            result,
                            "MODEL_DIRECTORY_FAILED",
                            "Unable to access the model directory.",
                            e
                        )
                    }
                }
            }
            "getDeviceProfile" -> {
                scope.launch {
                    try {
                        val activityManager = activity.getSystemService(
                            Context.ACTIVITY_SERVICE
                        ) as ActivityManager
                        val memoryInfo = ActivityManager.MemoryInfo()
                        activityManager.getMemoryInfo(memoryInfo)
                        val profile = mapOf(
                            "androidApiLevel" to Build.VERSION.SDK_INT,
                            "totalPhysicalMemoryBytes" to memoryInfo.totalMem,
                            "availablePhysicalMemoryBytes" to memoryInfo.availMem,
                            "isLowRamDevice" to activityManager.isLowRamDevice
                        )
                        mainHandler.post { result.success(profile) }
                    } catch (e: SecurityException) {
                        reportPlatformError(
                            result,
                            "DEVICE_PROFILE_FAILED",
                            "Unable to check device resources.",
                            e
                        )
                    }
                }
            }
            "deleteModel" -> {
                val fileName = call.argument<String>("fileName")
                if (fileName.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "fileName required", null)
                    return
                }
                scope.launch {
                    val deleted = deleteImportedModel(fileName)
                    mainHandler.post { result.success(deleted) }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun launchFilePicker() {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            // Suggest .litertlm extension where supported
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/octet-stream", "*/*"))
        }
        try {
            activity.startActivityForResult(intent, REQUEST_CODE_PICK_MODEL)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to launch SAF document picker: ${e.message}", e)
            pendingResult?.error("PICKER_ERROR", "Cannot open file picker: ${e.message}", null)
            pendingResult = null
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE_PICK_MODEL) return false

        val result = pendingResult ?: return false
        pendingResult = null

        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            Log.i(TAG, "Model picker cancelled by user.")
            result.success(null)
            return true
        }

        val uri: Uri = data.data!!
        scope.launch {
            importModelFromUri(uri, result)
        }
        return true
    }

    private fun importModelFromUri(uri: Uri, result: MethodChannel.Result) {
        try {
            val contentResolver = activity.contentResolver
            var fileName = "model.litertlm"
            var fileSize = -1L

            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIdx != -1) {
                        val name = cursor.getString(nameIdx)
                        if (!name.isNullOrBlank()) fileName = name
                    }
                    val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (sizeIdx != -1) fileSize = cursor.getLong(sizeIdx)
                }
            }

            if (!fileName.endsWith(".litertlm", ignoreCase = true)) {
                postProgress("error", 0.0, "Selected file is not a .litertlm file: $fileName")
                mainHandler.post {
                    result.error("INVALID_FORMAT", "File must have .litertlm extension (got: $fileName)", null)
                }
                return
            }

            val targetDir = modelDirectory()
            if (!targetDir.exists()) targetDir.mkdirs()

            val usableSpace = targetDir.usableSpace
            val requiredSpace = if (fileSize > 0) fileSize + MIN_HEADROOM_BYTES else MIN_HEADROOM_BYTES
            if (usableSpace < requiredSpace) {
                postProgress("error", 0.0, "Insufficient storage")
                mainHandler.post {
                    result.error("INSUFFICIENT_STORAGE", "Need at least ${requiredSpace / (1024 * 1024)} MB, available: ${usableSpace / (1024 * 1024)} MB", null)
                }
                return
            }

            val targetFile = File(targetDir, fileName)
            Log.i(TAG, "Importing $fileName (${fileSize / (1024 * 1024)} MB) to ${targetFile.absolutePath}...")

            postProgress("copying", 0.0, "Starting import of $fileName...")

            val inputStream = contentResolver.openInputStream(uri)
                ?: throw IOException("Failed to open input stream for: $uri")
            val outputStream = FileOutputStream(targetFile)

            val buffer = ByteArray(BUFFER_SIZE)
            var bytesCopied = 0L
            var read: Int
            var lastReportedPercent = -1

            inputStream.use { input ->
                outputStream.use { output ->
                    while (input.read(buffer).also { read = it } != -1) {
                        output.write(buffer, 0, read)
                        bytesCopied += read

                        if (fileSize > 0) {
                            val percent = ((bytesCopied * 100) / fileSize).toInt()
                            if (percent != lastReportedPercent) {
                                lastReportedPercent = percent
                                postProgress("copying", bytesCopied.toDouble() / fileSize.toDouble(), "$percent% copied")
                            }
                        }
                    }
                    output.flush()
                }
            }

            if (!targetFile.exists() || targetFile.length() == 0L) {
                throw IOException("Copied file is missing or empty.")
            }

            Log.i(TAG, "Import completed successfully: ${targetFile.length() / (1024 * 1024)} MB written.")
            postProgress("completed", 1.0, "Import completed successfully.")

            val response = mapOf(
                "name" to targetFile.name,
                "path" to targetFile.canonicalPath,
                "relativePath" to "models/litert/${targetFile.name}",
                "sizeBytes" to targetFile.length()
            )
            mainHandler.post { result.success(response) }
        } catch (e: Throwable) {
            Log.e(TAG, "Failed importing model: ${e.message}", e)
            postProgress("error", 0.0, e.message ?: "Import failed")
            mainHandler.post {
                result.error("IMPORT_FAILED", e.message ?: "Import failed", null)
            }
        }
    }

    private fun postProgress(status: String, progress: Double, message: String) {
        mainHandler.post {
            eventSink?.success(mapOf(
                "status" to status,
                "progress" to progress,
                "message" to message
            ))
        }
    }

    private fun getImportedModelsList(): List<Map<String, Any>> {
        val targetDir = modelDirectory()
        if (!targetDir.exists()) return emptyList()
        if (!targetDir.isDirectory) {
            throw IOException("The model path is not a directory.")
        }

        val modelFiles = targetDir.listFiles { file ->
            file.isFile && file.name.endsWith(".litertlm", ignoreCase = true)
        } ?: throw IOException("Unable to list files in the model directory.")
        return modelFiles.map { file ->
            mapOf<String, Any>(
                "name" to file.name,
                "path" to file.canonicalPath,
                "relativePath" to "models/litert/${file.name}",
                "sizeBytes" to file.length()
            )
        }
    }

    private fun reportPlatformError(
        result: MethodChannel.Result,
        code: String,
        message: String,
        exception: Exception
    ) {
        Log.e(TAG, "$message ${exception.message}", exception)
        mainHandler.post { result.error(code, message, exception.message) }
    }

    private fun deleteImportedModel(fileName: String): Boolean {
        val targetDir = modelDirectory()
        val file = File(targetDir, fileName)
        return if (file.exists() && file.isFile) file.delete() else false
    }

    private fun modelDirectory(): File = File(activity.filesDir, "models/litert")
}
