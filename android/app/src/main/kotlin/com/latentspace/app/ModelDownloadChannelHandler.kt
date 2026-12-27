package com.latentspace.app

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.StatFs
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkInfo
import androidx.work.WorkManager
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import java.io.File
import java.util.concurrent.TimeUnit

/** Flutter bridge for observing and starting the one durable model download. */
class ModelDownloadChannelHandler(context: Context) :
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    private val appContext = context.applicationContext
    private val workManager = WorkManager.getInstance(appContext)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var observation: Job? = null
    @Volatile private var eventSink: EventChannel.EventSink? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPaths" -> getPaths(result)
            "startDownload" -> enqueueDownload(result)
            else -> result.notImplemented()
        }
    }

    private fun getPaths(result: MethodChannel.Result) {
        scope.launch {
            try {
                val modelDirectory = File(appContext.filesDir, "models/litert")
                if (!modelDirectory.exists() && !modelDirectory.mkdirs()) {
                    errorOnMain(result, "storage", "Model storage is unavailable.")
                    return@launch
                }
                val modelFile = File(modelDirectory, MODEL_FILE_NAME)
                if (modelFile.exists()) {
                    val workInfos = workManager
                        .getWorkInfosForUniqueWork(UNIQUE_WORK_NAME)
                        .get()
                    if (workInfos.any { !it.state.isFinished }) {
                        workManager.cancelUniqueWork(UNIQUE_WORK_NAME)
                    }
                }
                resultOnMain(
                    result,
                    mapOf(
                        "modelPath" to modelFile.absolutePath,
                        "temporaryPath" to File(modelDirectory, "$MODEL_FILE_NAME.part").absolutePath,
                        "availableBytes" to StatFs(modelDirectory.absolutePath).availableBytes,
                    ),
                )
            } catch (_: Exception) {
                errorOnMain(result, "storage", "Model storage could not be checked.")
            }
        }
    }

    private fun enqueueDownload(result: MethodChannel.Result) {
        scope.launch {
            try {
                val directory = File(appContext.filesDir, "models/litert")
                if (!directory.exists() && !directory.mkdirs()) {
                    resultOnMain(result, mapOf("status" to "insufficientStorage"))
                    return@launch
                }
                val workInfos = workManager.getWorkInfosForUniqueWork(UNIQUE_WORK_NAME).get()
                val installedFile = File(directory, MODEL_FILE_NAME)
                if (installedFile.length() == EXPECTED_SIZE_BYTES) {
                    if (workInfos.any { !it.state.isFinished }) {
                        workManager.cancelUniqueWork(UNIQUE_WORK_NAME).result.get()
                    }
                    resultOnMain(result, mapOf("status" to "installed"))
                    return@launch
                }
                val existing = workInfos.firstOrNull { !it.state.isFinished }
                if (existing != null) {
                    resultOnMain(result, existing.toLifecycleMap())
                    return@launch
                }

                val temporaryFile = File(directory, "$MODEL_FILE_NAME.part")
                var partLength = temporaryFile.length()
                if (partLength > EXPECTED_SIZE_BYTES) {
                    if (!temporaryFile.delete()) {
                        resultOnMain(result, mapOf("status" to "failed", "errorCode" to "storage"))
                        return@launch
                    }
                    partLength = 0
                }
                val remainingBytes = EXPECTED_SIZE_BYTES - partLength
                if (StatFs(directory.absolutePath).availableBytes < remainingBytes + STORAGE_HEADROOM_BYTES) {
                    resultOnMain(result, mapOf("status" to "insufficientStorage"))
                    return@launch
                }

                val completedDownload = workInfos.firstOrNull {
                    it.state == WorkInfo.State.SUCCEEDED
                }
                if (completedDownload != null &&
                    temporaryFile.length() == EXPECTED_SIZE_BYTES
                ) {
                    resultOnMain(result, completedDownload.toLifecycleMap())
                    return@launch
                }

                val request = OneTimeWorkRequestBuilder<ModelDownloadWorker>()
                    .setConstraints(
                        Constraints.Builder()
                            .setRequiredNetworkType(NetworkType.CONNECTED)
                            .build(),
                    )
                    .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
                    .build()
                workManager.enqueueUniqueWork(UNIQUE_WORK_NAME, ExistingWorkPolicy.KEEP, request)
                    .result.get()
                resultOnMain(result, mapOf("status" to "queued"))
            } catch (error: Exception) {
                resultOnMain(result, mapOf("status" to "failed", "errorCode" to "download"))
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        eventSink = events
        observation?.cancel()
        observation = scope.launch {
            workManager.getWorkInfosForUniqueWorkFlow(UNIQUE_WORK_NAME).collect { infos ->
                val event = infos.firstOrNull { !it.state.isFinished }
                    ?.toLifecycleMap()
                    ?: infos.lastOrNull()?.toLifecycleMap()
                    ?: mapOf("status" to "idle", "downloadedBytes" to 0L, "totalBytes" to EXPECTED_SIZE_BYTES)
                eventSink?.let { sink ->
                    android.os.Handler(android.os.Looper.getMainLooper()).post {
                        if (eventSink === sink) sink.success(event)
                    }
                }
            }
        }
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        observation?.cancel()
        observation = null
    }

    fun dispose() {
        eventSink = null
        observation?.cancel()
        scope.cancel()
    }

    fun setAppVisible(visible: Boolean) {
        ModelDownloadNotification.setAppVisible(appContext, visible)
        if (visible) return

        scope.launch {
            val active = workManager.getWorkInfosForUniqueWork(UNIQUE_WORK_NAME)
                .get()
                .firstOrNull { !it.state.isFinished }
                ?: return@launch
            val downloaded = active.progress.getLong(MODEL_PROGRESS_KEY, 0L)
            val status = when (active.state) {
                WorkInfo.State.ENQUEUED, WorkInfo.State.BLOCKED ->
                    if (hasValidatedNetwork()) "queued" else "waitingForConnection"
                else -> "running"
            }
            ModelDownloadNotification.show(appContext, downloaded, status)
        }
    }

    private fun WorkInfo.toLifecycleMap(): Map<String, Any> {
        val downloaded = when {
            outputData.getBoolean(ModelDownloadContract.alreadyInstalled, false) ->
                EXPECTED_SIZE_BYTES
            state == WorkInfo.State.SUCCEEDED -> EXPECTED_SIZE_BYTES
            state == WorkInfo.State.FAILED ->
                outputData.getLong(MODEL_PROGRESS_KEY, progress.getLong(MODEL_PROGRESS_KEY, 0L))
            else -> progress.getLong(MODEL_PROGRESS_KEY, 0L)
        }
        val status = when (state) {
            WorkInfo.State.ENQUEUED, WorkInfo.State.BLOCKED ->
                if (hasValidatedNetwork()) "queued" else "waitingForConnection"
            WorkInfo.State.RUNNING -> "running"
            WorkInfo.State.SUCCEEDED -> "succeeded"
            WorkInfo.State.FAILED -> "failed"
            WorkInfo.State.CANCELLED -> "failed"
        }
        val lifecycleStatus = if (
            state == WorkInfo.State.SUCCEEDED &&
            outputData.getBoolean(ModelDownloadContract.alreadyInstalled, false)
        ) "installed" else status
        val errorCode = outputData.getString(MODEL_ERROR_CODE)
        return mapOf(
            "status" to lifecycleStatus,
            "downloadedBytes" to downloaded,
            "totalBytes" to EXPECTED_SIZE_BYTES,
            "errorCode" to (errorCode ?: "download"),
        )
    }

    private fun hasValidatedNetwork(): Boolean {
        val connectivity = appContext.getSystemService(ConnectivityManager::class.java)
            ?: return false
        val network = connectivity.activeNetwork ?: return false
        val capabilities = connectivity.getNetworkCapabilities(network) ?: return false
        return capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }

    private fun resultOnMain(result: MethodChannel.Result, value: Any) {
        android.os.Handler(android.os.Looper.getMainLooper()).post { result.success(value) }
    }

    private fun errorOnMain(result: MethodChannel.Result, code: String, message: String) {
        android.os.Handler(android.os.Looper.getMainLooper()).post {
            result.error(code, message, null)
        }
    }

    companion object {
        const val METHOD_CHANNEL = "com.latentspace/model_download"
        const val EVENT_CHANNEL = "com.latentspace/model_download_progress"
        private const val MODEL_FILE_NAME = "gemma-4-E2B-it.litertlm"
        private const val MODEL_PROGRESS_KEY = "downloaded_bytes"
        private const val MODEL_ERROR_CODE = "error_code"
        const val EXPECTED_SIZE_BYTES = 2481831936L
        const val STORAGE_HEADROOM_BYTES = 64L * 1024L * 1024L
        const val UNIQUE_WORK_NAME = "required-gemma-4-e2b-it-model"
    }
}
