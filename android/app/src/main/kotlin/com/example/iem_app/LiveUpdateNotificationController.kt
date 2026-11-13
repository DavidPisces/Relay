package com.example.iem_app

import android.annotation.TargetApi
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent

/**
 * Android 16+ progress-centric live update.
 *
 * The notification is only instantiated on API 36+, so the `ProgressStyle`
 * types are never loaded on older devices.
 */
@TargetApi(36)
class LiveUpdateNotificationController(private val context: Context) {
    fun show(
        method: String,
        completed: Int,
        total: Int,
        percent: Int,
        failed: Int,
    ) {
        val notification = build(method, completed, total, percent, failed)
        notificationManager().notify(NOTIFICATION_ID, notification)
    }

    fun cancel() {
        notificationManager().cancel(NOTIFICATION_ID)
    }

    private fun build(
        method: String,
        completed: Int,
        total: Int,
        percent: Int,
        failed: Int,
    ): Notification {
        val finished = method == "complete"
        val processed = (completed + failed).coerceAtMost(total)
        val remaining = (total - processed).coerceAtLeast(0)
        val barPercent = if (finished && total > 0) {
            (processed * 100 / total).coerceIn(0, 100)
        } else {
            percent.coerceIn(0, 100)
        }

        val title = when {
            !finished -> "正在同步照片"
            remaining > 0 -> "照片同步已中断"
            failed > 0 -> "照片同步结束"
            else -> "照片同步完成"
        }
        val content = when {
            !finished -> "正在同步 $total 张 · $barPercent%"
            remaining > 0 -> "已完成 $processed/$total 张"
            failed > 0 -> "完成 $completed/$total 张，失败 $failed 张"
            else -> "已同步 $completed/$total 张"
        }
        val shortText = when {
            !finished -> "$barPercent%"
            else -> "$completed/$total"
        }

        ensureChannel()
        val builder = Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_iem)
            .setContentTitle(title)
            .setContentText(content)
            .setSubText("Relay")
            .setContentIntent(contentIntent())
            .setOngoing(!finished)
            .setAutoCancel(finished)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setStyle(
                Notification.ProgressStyle()
                    .setStyledByProgress(false)
                    .setProgress(barPercent),
            )
            .setShortCriticalText(shortText.take(7))
        if (!finished) requestPromotion(builder)
        return builder.build()
    }

    /// The promotion flag (Android 16 QPR1+) is newer than the app's compile
    /// SDK, so it is attached reflectively. On the original Android 16 release
    /// the progress style still renders; the system simply decides whether to
    /// promote it.
    private fun requestPromotion(builder: Notification.Builder) {
        try {
            val method = Notification.Builder::class.java.getMethod(
                "setRequestPromotedOngoing",
                java.lang.Boolean.TYPE,
            )
            method.invoke(builder, true)
        } catch (_: Exception) {
            // API 36.0 does not expose this flag.
        }
    }

    private fun contentIntent(): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun ensureChannel() {
        val manager = notificationManager()
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "照片同步",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "显示照片同步的总进度"
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
        }
        manager.createNotificationChannel(channel)
    }

    private fun notificationManager(): NotificationManager =
        context.getSystemService(NotificationManager::class.java)

    private companion object {
        const val CHANNEL_ID = "iem_photo_sync"
        const val NOTIFICATION_ID = 1001
    }
}
