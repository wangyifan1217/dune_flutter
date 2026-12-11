package nova.dunes.dunes_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

/**
 * Keeps Android network/CPU active while uploading long meeting recordings
 * in the background or with the screen locked, with a low-priority progress
 * notification and a bounded PARTIAL_WAKE_LOCK.
 */
class MeetingUploadForegroundService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            releaseWakeLock()
            stopForegroundCompat()
            stopSelf()
            return START_NOT_STICKY
        }

        val title = intent?.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() }
            ?: "正在上传会议录音"
        val progress = intent?.getIntExtra(EXTRA_PROGRESS, -1) ?: -1
        ensureWakeLock()
        startOrUpdateForeground(title, progress)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        releaseWakeLock()
        super.onDestroy()
    }

    private fun ensureWakeLock() {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            val existing = wakeLock
            if (existing == null) {
                val created = pm.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "dunes:MeetingUploadWakeLock",
                )
                created.setReferenceCounted(false)
                wakeLock = created
            }
            // Bounded 30-minute lock renewed on progress updates so it can never leak indefinitely.
            wakeLock?.acquire(30L * 60L * 1000L)
        } catch (_: Throwable) {
            // Ignore wake lock failures on restricted devices.
        }
    }

    private fun releaseWakeLock() {
        try {
            val wl = wakeLock
            if (wl != null && wl.isHeld) {
                wl.release()
            }
        } catch (_: Throwable) {
            // Ignore.
        }
        wakeLock = null
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    private fun startOrUpdateForeground(title: String, progress: Int) {
        ensureChannel()
        val notification = buildNotification(title, progress)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "会议录音上传",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                setShowBadge(false)
                description = "后台上传长会议录音时的进度提示"
            },
        )
    }

    private fun buildNotification(title: String, progress: Int): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val contentIntent = PendingIntent.getActivity(this, 0, openIntent, piFlags)

        val clamped = progress.coerceIn(0, 100)
        val indeterminate = progress < 0
        val text = if (indeterminate) {
            "正在后台同步录音，请稍候..."
        } else if (clamped >= 100) {
            "录音已上传完成，正在提交生成..."
        } else {
            "后台断点续传中 · $clamped%"
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setProgress(100, if (indeterminate) 0 else clamped, indeterminate)
            .setContentIntent(contentIntent)
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "dunes_meeting_upload_sync"
        private const val NOTIFICATION_ID = 4108
        private const val ACTION_START_OR_UPDATE = "nova.dunes.dunes_app.MEETING_UPLOAD_START"
        private const val ACTION_STOP = "nova.dunes.dunes_app.MEETING_UPLOAD_STOP"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_PROGRESS = "progress"

        fun startOrUpdate(context: Context, title: String, progress: Int) {
            val intent = Intent(context, MeetingUploadForegroundService::class.java).apply {
                action = ACTION_START_OR_UPDATE
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_PROGRESS, progress)
            }
            try {
                ContextCompat.startForegroundService(context, intent)
            } catch (_: Throwable) {
                // Ignore Android 12+ foreground start restrictions when app is already backgrounded.
            }
        }

        fun stop(context: Context) {
            val intent = Intent(context, MeetingUploadForegroundService::class.java).apply {
                action = ACTION_STOP
            }
            try {
                context.stopService(intent)
            } catch (_: Throwable) {
                // Ignore.
            }
        }
    }
}
