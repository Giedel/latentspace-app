package com.latentspace.app

import android.os.StatFs
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

/** Downloads a file of a known size, continuing where an earlier attempt stopped. */
internal class ResumableDownload(
    private val url: String,
    private val partFile: File,
    private val expectedBytes: Long,
    private val isStopped: () -> Boolean,
    private val onProgress: suspend (downloadedBytes: Long) -> Unit,
) {
    enum class Outcome { COMPLETE, RETRY, NO_STORAGE, REFUSED }

    suspend fun run(): Outcome {
        var downloadedBytes = partFile.length()
        if (downloadedBytes > expectedBytes) {
            partFile.delete()
            downloadedBytes = 0
        }
        onProgress(downloadedBytes)
        if (downloadedBytes == expectedBytes) return Outcome.COMPLETE

        val directory = partFile.parentFile ?: return Outcome.NO_STORAGE
        val availableBytes = StatFs(directory.absolutePath).availableBytes
        if (availableBytes < expectedBytes - downloadedBytes + STORAGE_HEADROOM_BYTES) {
            return Outcome.NO_STORAGE
        }

        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = CONNECT_TIMEOUT_MILLIS
            readTimeout = READ_TIMEOUT_MILLIS
            instanceFollowRedirects = true
            setRequestProperty("Accept-Encoding", "identity")
            if (downloadedBytes > 0) setRequestProperty("Range", "bytes=$downloadedBytes-")
        }
        try {
            val responseCode = connection.responseCode
            if (responseCode == RANGE_NOT_SATISFIABLE) {
                partFile.delete()
                return Outcome.RETRY
            }
            if (responseCode >= 500) return Outcome.RETRY
            if (responseCode !in listOf(HttpURLConnection.HTTP_OK, HttpURLConnection.HTTP_PARTIAL)) {
                return Outcome.REFUSED
            }

            val isPartial = responseCode == HttpURLConnection.HTTP_PARTIAL
            val contentRange = connection.getHeaderField("Content-Range")
            if (isPartial && contentRange?.startsWith("bytes $downloadedBytes-") != true) {
                partFile.delete()
                return Outcome.RETRY
            }
            val append = downloadedBytes > 0 && isPartial
            if (!append) downloadedBytes = 0

            connection.inputStream.use { input ->
                FileOutputStream(partFile, append).use { output ->
                    val buffer = ByteArray(BUFFER_SIZE)
                    var lastProgressUpdate = System.nanoTime()
                    while (true) {
                        if (isStopped()) return Outcome.RETRY
                        val count = input.read(buffer)
                        if (count == -1) break
                        output.write(buffer, 0, count)
                        downloadedBytes += count
                        if (downloadedBytes > expectedBytes) {
                            partFile.delete()
                            return Outcome.REFUSED
                        }
                        val now = System.nanoTime()
                        if (now - lastProgressUpdate >= PROGRESS_INTERVAL_NANOS) {
                            onProgress(downloadedBytes)
                            lastProgressUpdate = now
                        }
                    }
                    output.fd.sync()
                }
            }
        } finally {
            connection.disconnect()
        }
        onProgress(downloadedBytes)
        // A short response is safely resumable when the work is retried.
        return if (downloadedBytes == expectedBytes) Outcome.COMPLETE else Outcome.RETRY
    }

    companion object {
        const val STORAGE_HEADROOM_BYTES = 64L * 1024L * 1024L
        private const val BUFFER_SIZE = 256 * 1024
        private const val CONNECT_TIMEOUT_MILLIS = 30_000
        private const val READ_TIMEOUT_MILLIS = 60_000
        private const val PROGRESS_INTERVAL_NANOS = 500_000_000L
        private const val RANGE_NOT_SATISFIABLE = 416
    }
}
