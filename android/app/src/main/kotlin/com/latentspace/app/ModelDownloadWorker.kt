package com.latentspace.app

import android.content.Context
import android.os.StatFs
import android.util.Log
import androidx.work.CoroutineWorker
import androidx.work.Data
import androidx.work.WorkerParameters
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import kotlin.coroutines.cancellation.CancellationException

internal object ModelDownloadContract {
    const val fileName = "gemma-4-E2B-it.litertlm"
    const val revision = "ee5aff3ceb300961612fa38b314dd4ff8dfabea0"
    const val expectedSizeBytes = 2481831936L
    const val uniqueWorkName = "required-gemma-4-e2b-it-model"
    const val progressDownloaded = "downloaded_bytes"
    const val progressTotal = "total_bytes"
    const val errorCode = "error_code"
    const val alreadyInstalled = "already_installed"
}

/** Downloads the single required model into application-private internal storage. */
class ModelDownloadWorker(
    appContext: Context,
    workerParameters: WorkerParameters,
) : CoroutineWorker(appContext, workerParameters) {

    override suspend fun doWork(): Result {
        return try {
            val modelFile = File(
                applicationContext.filesDir,
                "models/litert/${ModelDownloadContract.fileName}",
            )
            if (modelFile.length() == ModelDownloadContract.expectedSizeBytes) {
                return Result.success(
                    Data.Builder().putBoolean(ModelDownloadContract.alreadyInstalled, true).build(),
                )
            }
            enterForeground()
            ModelDownloadNotification.show(applicationContext, 0L)
            downloadModel()
        } catch (error: CancellationException) {
            // Stopped on purpose or by the system; WorkManager decides what follows.
            throw error
        } catch (error: SocketTimeoutException) {
            Result.retry()
        } catch (error: IOException) {
            val message = error.message.orEmpty().lowercase()
            if (message.contains("no space") || message.contains("enospc")) {
                failure("storage")
            } else {
                Result.retry()
            }
        } catch (error: SecurityException) {
            Result.failure(Data.Builder().putString(ModelDownloadContract.errorCode, "storage").build())
        } catch (error: Exception) {
            Result.failure(Data.Builder().putString(ModelDownloadContract.errorCode, "download").build())
        }
    }

    /**
     * Asks Android to keep the download running while the app is in the background.
     *
     * Android 12 and later refuse this when the work starts from the background. The download
     * then continues as normal work; if the system stops it, it resumes from the partial file.
     */
    private suspend fun enterForeground() {
        try {
            setForeground(ModelDownloadNotification.foregroundInfo(applicationContext, 0L))
        } catch (error: CancellationException) {
            // Also an IllegalStateException, so it has to be told apart first.
            throw error
        } catch (error: IllegalStateException) {
            Log.w(TAG, "Foreground start refused; downloading as background work", error)
        }
    }

    private suspend fun downloadModel(): Result {
        val modelDirectory = File(applicationContext.filesDir, "models/litert")
        if (!modelDirectory.exists() && !modelDirectory.mkdirs()) {
            return failure("storage")
        }

        val temporaryFile = File(modelDirectory, "${ModelDownloadContract.fileName}.part")
        var downloadedBytes = temporaryFile.length()
        if (downloadedBytes > ModelDownloadContract.expectedSizeBytes) {
            temporaryFile.delete()
            downloadedBytes = 0
        }

        if (downloadedBytes == ModelDownloadContract.expectedSizeBytes) {
            publishProgress(downloadedBytes)
            return Result.success()
        }
        publishProgress(downloadedBytes)

        val availableBytes = StatFs(modelDirectory.absolutePath).availableBytes
        val requiredBytes = ModelDownloadContract.expectedSizeBytes - downloadedBytes
        if (availableBytes < requiredBytes + STORAGE_HEADROOM_BYTES) {
            return failure("storage")
        }

        val url = URL(
            "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/" +
                "resolve/${ModelDownloadContract.revision}/${ModelDownloadContract.fileName}",
        )
        val connection = (url.openConnection() as HttpURLConnection).apply {
            connectTimeout = CONNECT_TIMEOUT_MILLIS
            readTimeout = READ_TIMEOUT_MILLIS
            instanceFollowRedirects = true
            setRequestProperty("Accept-Encoding", "identity")
            if (downloadedBytes > 0) setRequestProperty("Range", "bytes=$downloadedBytes-")
        }

        try {
            val responseCode = connection.responseCode
            if (responseCode == RANGE_NOT_SATISFIABLE) {
                if (downloadedBytes == ModelDownloadContract.expectedSizeBytes) {
                    publishProgress(downloadedBytes)
                    return Result.success()
                }
                temporaryFile.delete()
                return Result.retry()
            }
            if (responseCode >= 500) return Result.retry()
            if (responseCode !in listOf(HttpURLConnection.HTTP_OK, HttpURLConnection.HTTP_PARTIAL)) {
                return failure("download")
            }

            val contentRange = connection.getHeaderField("Content-Range")
            if (responseCode == HttpURLConnection.HTTP_PARTIAL &&
                contentRange?.startsWith("bytes $downloadedBytes-") != true
            ) {
                temporaryFile.delete()
                return Result.retry()
            }
            val append = downloadedBytes > 0 && responseCode == HttpURLConnection.HTTP_PARTIAL
            if (downloadedBytes > 0 && !append) {
                temporaryFile.delete()
                downloadedBytes = 0
            }

            connection.inputStream.use { input ->
                FileOutputStream(temporaryFile, append).use { output ->
                    val buffer = ByteArray(BUFFER_SIZE)
                    var lastProgressUpdate = System.nanoTime()
                    while (true) {
                        if (isStopped) return Result.retry()
                        val count = input.read(buffer)
                        if (count == -1) break
                        output.write(buffer, 0, count)
                        downloadedBytes += count
                        val now = System.nanoTime()
                        if (now - lastProgressUpdate >= PROGRESS_INTERVAL_NANOS) {
                            publishProgress(downloadedBytes)
                            lastProgressUpdate = now
                        }
                        if (downloadedBytes > ModelDownloadContract.expectedSizeBytes) {
                            temporaryFile.delete()
                            return failure("download")
                        }
                    }
                    output.fd.sync()
                }
            }
        } finally {
            connection.disconnect()
        }

        publishProgress(downloadedBytes)
        return if (downloadedBytes == ModelDownloadContract.expectedSizeBytes) {
            Result.success()
        } else {
            // A short response is safely resumable when the worker is retried.
            Result.retry()
        }
    }

    private fun progressData(downloadedBytes: Long): Data =
        Data.Builder()
            .putLong(ModelDownloadContract.progressDownloaded, downloadedBytes)
            .putLong(ModelDownloadContract.progressTotal, ModelDownloadContract.expectedSizeBytes)
            .build()

    private suspend fun publishProgress(downloadedBytes: Long) {
        setProgress(progressData(downloadedBytes))
        ModelDownloadNotification.show(applicationContext, downloadedBytes)
    }

    private fun failure(code: String): Result =
        Result.failure(Data.Builder().putString(ModelDownloadContract.errorCode, code).build())

    private companion object {
        const val TAG = "ModelDownloadWorker"
        const val BUFFER_SIZE = 256 * 1024
        const val CONNECT_TIMEOUT_MILLIS = 30_000
        const val READ_TIMEOUT_MILLIS = 60_000
        const val PROGRESS_INTERVAL_NANOS = 500_000_000L
        const val RANGE_NOT_SATISFIABLE = 416
        val STORAGE_HEADROOM_BYTES = 64L * 1024L * 1024L
    }
}
