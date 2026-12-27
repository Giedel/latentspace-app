package com.latentspace.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.ServiceInfo
import androidx.core.app.NotificationCompat
import androidx.work.ForegroundInfo
import java.util.Locale

/** Keeps the durable download visible in Android while the app is backgrounded. */
internal object ModelDownloadNotification {
    const val notificationId = 7314
    private const val channelId = "required_model_download"

    @Volatile
    var appVisible: Boolean = false
        private set

    fun setAppVisible(context: Context, visible: Boolean) {
        appVisible = visible
        if (visible) manager(context).cancel(notificationId)
    }

    fun foregroundInfo(context: Context, downloadedBytes: Long): ForegroundInfo =
        ForegroundInfo(
            notificationId,
            notification(context, downloadedBytes),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
        )

    fun show(context: Context, downloadedBytes: Long, status: String = "running") {
        val notificationManager = manager(context)
        if (appVisible) {
            notificationManager.cancel(notificationId)
        } else {
            try {
                notificationManager.notify(
                    notificationId,
                    notification(context, downloadedBytes, status),
                )
            } catch (_: SecurityException) {
                // Notification permission must never block the model transfer.
            }
        }
    }

    private fun notification(
        context: Context,
        downloadedBytes: Long,
        status: String = "running",
    ): Notification {
        val downloaded = downloadedBytes.coerceIn(0L, ModelDownloadContract.expectedSizeBytes)
        val percent = ((downloaded * 100L) / ModelDownloadContract.expectedSizeBytes).toInt()
        val details = when (status) {
            "waitingForConnection" -> "Waiting for an internet connection"
            "queued" -> "Waiting to download"
            else -> "${formatBytes(downloaded)} of ${formatBytes(ModelDownloadContract.expectedSizeBytes)} downloaded"
        }
        return NotificationCompat.Builder(context, channelId)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("Downloading Gemma 4 E2B IT")
            .setContentText(details)
            .setStyle(NotificationCompat.BigTextStyle().bigText(details))
            .setProgress(100, percent, status != "running")
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
    }

    private fun manager(context: Context): NotificationManager {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(
                channelId,
                "Model download",
                NotificationManager.IMPORTANCE_LOW,
            ),
        )
        return manager
    }

    private fun formatBytes(bytes: Long): String =
        if (bytes < 1_000_000_000L) {
            String.format(Locale.ROOT, "%.0f MB", bytes / 1_000_000.0)
        } else {
            String.format(Locale.ROOT, "%.2f GB", bytes / 1_000_000_000.0)
        }
}
