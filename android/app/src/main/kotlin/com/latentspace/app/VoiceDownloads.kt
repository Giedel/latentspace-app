package com.latentspace.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkInfo
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

/** Where downloaded voices are kept. Only complete and checked files have their final name. */
internal object VoiceFiles {
    fun directory(context: Context) = File(context.filesDir, "models/voices")

    /** Null unless the voice is installed. [name] can not lead out of the directory. */
    fun installed(context: Context, name: String?): File? =
        name?.let { File(directory(context), File(it).name) }?.takeIf { it.isFile }
}

/** Downloads one voice file and checks it. Continues after an interruption. */
class VoiceDownloadWorker(
    context: Context,
    parameters: WorkerParameters,
) : CoroutineWorker(context, parameters) {

    override suspend fun doWork(): Result {
        val url = inputData.getString(URL) ?: return failure("download")
        val name = inputData.getString(FILE) ?: return failure("download")
        val sha256 = inputData.getString(SHA256) ?: return failure("download")
        val directory = VoiceFiles.directory(applicationContext)
        if (!directory.isDirectory && !directory.mkdirs()) return failure("storage")
        if (VoiceFiles.installed(applicationContext, name) != null) return Result.success()
        val partFile = File(directory, "$name.part")
        return try {
            val outcome = ResumableDownload(
                url = url,
                partFile = partFile,
                expectedBytes = inputData.getLong(SIZE, 0L),
                isStopped = { isStopped },
                onProgress = { setProgress(workDataOf(DOWNLOADED to it)) },
            ).run()
            when (outcome) {
                ResumableDownload.Outcome.COMPLETE -> install(partFile, File(directory, name), sha256)
                ResumableDownload.Outcome.RETRY -> Result.retry()
                ResumableDownload.Outcome.NO_STORAGE -> failure("storage")
                ResumableDownload.Outcome.REFUSED -> failure("download")
            }
        } catch (error: IOException) {
            Log.w(TAG, "The download was interrupted", error)
            val isFull = error.message.orEmpty().contains("ENOSPC")
            if (isFull) failure("storage") else Result.retry()
        }
    }

    private fun install(partFile: File, file: File, sha256: String): Result {
        if (hashOf(partFile) != sha256) {
            partFile.delete()
            return failure("damaged")
        }
        return if (partFile.renameTo(file)) Result.success() else failure("storage")
    }

    private fun hashOf(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(1024 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count == -1) break
                digest.update(buffer, 0, count)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun failure(code: String) = Result.failure(workDataOf(ERROR to code))

    companion object {
        private const val TAG = "VoiceDownloadWorker"
        const val URL = "url"
        const val FILE = "file"
        const val SIZE = "size"
        const val SHA256 = "sha256"
        const val DOWNLOADED = "downloaded_bytes"
        const val ERROR = "error_code"
    }
}

/** Starts, watches and removes voice downloads for the app. */
class VoiceDownloadChannelHandler(context: Context) :
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    private val appContext = context.applicationContext
    private val workManager = WorkManager.getInstance(appContext)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var watching = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var events: EventChannel.EventSink? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val file = call.argument<String>("file")?.let { File(it).name }
        if (file.isNullOrEmpty()) {
            result.error("INVALID", null, null)
            return
        }
        when (call.method) {
            "download" -> answer(result) { download(file, call) }
            "remove" -> answer(result) { remove(file) }
            else -> result.notImplemented()
        }
    }

    private fun answer(result: MethodChannel.Result, work: () -> Unit) {
        scope.launch {
            val error = runCatching(work).exceptionOrNull()
            mainHandler.post {
                if (error == null) {
                    result.success(null)
                } else {
                    Log.w("VoiceDownloads", "The request failed", error)
                    result.error("FAILED", null, null)
                }
            }
        }
    }

    private fun download(file: String, call: MethodCall) {
        val request = OneTimeWorkRequestBuilder<VoiceDownloadWorker>()
            .setInputData(
                workDataOf(
                    VoiceDownloadWorker.URL to call.argument<String>("url"),
                    VoiceDownloadWorker.FILE to file,
                    VoiceDownloadWorker.SIZE to call.argument<Number>("size")?.toLong(),
                    VoiceDownloadWorker.SHA256 to call.argument<String>("sha256"),
                ),
            )
            .setConstraints(
                Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build(),
            )
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.SECONDS)
            .build()
        workManager.enqueueUniqueWork(workName(file), ExistingWorkPolicy.KEEP, request).result.get()
    }

    /** Also ends a running download. */
    private fun remove(file: String) {
        workManager.cancelUniqueWork(workName(file)).result.get()
        val directory = VoiceFiles.directory(appContext)
        for (name in listOf(file, "$file.part", VoicePace.nameFor(file))) {
            val target = File(directory, name)
            if (target.exists() && !target.delete()) throw IOException("The voice was not deleted")
        }
        report(file, null)
    }

    /** [arguments] are the file names to watch. */
    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        this.events = events
        watching.cancel()
        watching = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        for (file in (arguments as? List<*>).orEmpty().filterIsInstance<String>()) {
            watching.launch {
                workManager.getWorkInfosForUniqueWorkFlow(workName(file)).collect { works ->
                    report(file, works.firstOrNull { !it.state.isFinished } ?: works.lastOrNull())
                }
            }
        }
    }

    private fun report(file: String, work: WorkInfo?) {
        val status = when {
            VoiceFiles.installed(appContext, file) != null -> "installed"
            work == null -> "absent"
            work.state == WorkInfo.State.RUNNING -> "downloading"
            !work.state.isFinished -> "waiting"
            work.state == WorkInfo.State.FAILED -> "failed"
            else -> "absent"
        }
        val event = mapOf(
            "file" to file,
            "status" to status,
            "downloadedBytes" to (work?.progress?.getLong(VoiceDownloadWorker.DOWNLOADED, 0L) ?: 0L),
            "error" to work?.outputData?.getString(VoiceDownloadWorker.ERROR),
        )
        mainHandler.post { events?.success(event) }
    }

    override fun onCancel(arguments: Any?) {
        events = null
        watching.cancel()
    }

    fun dispose() {
        onCancel(null)
        scope.cancel()
    }

    private fun workName(file: String) = "voice-$file"

    companion object {
        const val METHOD_CHANNEL = "com.latentspace/voice_download"
        const val EVENT_CHANNEL = "com.latentspace/voice_download_progress"
    }
}
