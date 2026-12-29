package com.latentspace.app

import android.content.Context
import android.util.Log
import androidx.work.CoroutineWorker
import androidx.work.Data
import androidx.work.WorkerParameters
import java.io.File
import java.io.IOException
import java.net.SocketTimeoutException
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

        val outcome = ResumableDownload(
            url = "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/" +
                "resolve/${ModelDownloadContract.revision}/${ModelDownloadContract.fileName}",
            partFile = File(modelDirectory, "${ModelDownloadContract.fileName}.part"),
            expectedBytes = ModelDownloadContract.expectedSizeBytes,
            isStopped = { isStopped },
            onProgress = ::publishProgress,
        ).run()
        return when (outcome) {
            ResumableDownload.Outcome.COMPLETE -> Result.success()
            ResumableDownload.Outcome.RETRY -> Result.retry()
            ResumableDownload.Outcome.NO_STORAGE -> failure("storage")
            ResumableDownload.Outcome.REFUSED -> failure("download")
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
    }
}
