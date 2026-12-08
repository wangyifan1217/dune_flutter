package com.psyche.kelivo.background

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import nova.dunes.dunes_app.MainActivity
import nova.dunes.dunes_app.R
import java.lang.ref.WeakReference

data class BackgroundTask(
    val id: String,
    val conversationId: String,
    val title: String,
    val detail: String,
    val startedAt: Long,
    val tokens: Int,
    val outcome: String = "",
    val finishedAt: Long = 0,
) {
    companion object {
        fun fromMap(map: Map<*, *>): BackgroundTask = BackgroundTask(
            id = map["id"] as? String ?: "",
            conversationId = map["conversationId"] as? String ?: "",
            title = map["title"] as? String ?: "Turtle",
            detail = map["detail"] as? String ?: "",
            startedAt = (map["startedAt"] as? Number)?.toLong() ?: System.currentTimeMillis(),
            tokens = (map["tokens"] as? Number)?.toInt() ?: 0,
            outcome = map["outcome"] as? String ?: "",
            finishedAt = (map["finishedAt"] as? Number)?.toLong() ?: 0,
        )
    }
}

/**
 * 沙丘宿主侧的 Turtle 移动端后台保活运行时（对应 Dart 侧 `app.mobile_background` 通道）。
 * 仅使用 Android dataSync 前台服务 + WakeLock 保活，不依赖悬浮窗权限，不影响沙丘录音/通话服务。
 */
class TurtleBackgroundRuntime private constructor(private val context: Context) {
    companion object {
        const val CHANNEL_ID = "turtle_generation_status"
        const val NOTIFICATION_ID = 4307
        const val NOTIFICATION_PERMISSION_REQUEST = 4301
        const val CONVERSATION_EXTRA = "kelivo.background.conversation"
        private const val PENDING_CONVERSATION = "pending_conversation"

        @Volatile
        private var instance: TurtleBackgroundRuntime? = null

        fun get(context: Context): TurtleBackgroundRuntime {
            return instance ?: synchronized(this) {
                instance ?: TurtleBackgroundRuntime(context.applicationContext).also { instance = it }
            }
        }
    }

    private val prefs = context.getSharedPreferences("kelivo_background", Context.MODE_PRIVATE)
    private var channel: MethodChannel? = null
    private var activity = WeakReference<Activity>(null)
    private var dartReady = false
    private var revision = -1L
    private var serviceStarting = false
    private var blocked = false
    private var settings: Map<*, *> = emptyMap<String, Any>()
    private var labels: Map<*, *> = emptyMap<String, Any>()
    var tasks: List<BackgroundTask> = emptyList()
        private set
    var foreground = true
        private set
    var service: GenerationForegroundService? = null
        private set

    fun enabled(key: String) = settings[key] == true
    fun label(key: String, default: String) = labels[key] as? String ?: default
    fun shouldRunService() = enabled("androidEnabled") && tasks.isNotEmpty() && !blocked

    fun configure(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "app.mobile_background").also { ch ->
            ch.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "sync" -> {
                            sync(call.arguments as? Map<*, *> ?: emptyMap<String, Any>())
                            result.success(status())
                        }
                        "getStatus" -> result.success(status())
                        "takePendingConversation" -> {
                            dartReady = true
                            val id = prefs.getString(PENDING_CONVERSATION, null)
                            discardPendingConversation()
                            result.success(id)
                        }
                        "requestPermission" -> {
                            requestPermission(call.arguments as? String ?: "")
                            result.success(null)
                        }
                        "openSettings" -> {
                            openSettings(call.arguments as? String ?: "app")
                            result.success(null)
                        }
                        "audioOwner" -> result.success(null)
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    recordError(error.message ?: error.javaClass.simpleName)
                    result.error("background", error.message, null)
                }
            }
        }
        if (service == null && !serviceStarting) {
            context.getSystemService(NotificationManager::class.java)?.cancel(NOTIFICATION_ID)
        }
        if (service == null && prefs.getBoolean("service_was_active", false)) {
            recordError("previous_process_terminated")
            prefs.edit().putBoolean("service_was_active", false).apply()
        }
    }

    fun attachActivity(value: Activity) {
        activity = WeakReference(value)
    }

    fun detachActivity(value: Activity) {
        if (activity.get() === value) activity.clear()
    }

    fun setForeground(value: Boolean) {
        foreground = value
        if (value) blocked = false
        reconcileService()
        channel?.invokeMethod("statusChanged", null)
    }

    private fun sync(args: Map<*, *>) {
        val nextRevision = (args["revision"] as? Number)?.toLong() ?: return
        if (nextRevision <= revision) return
        revision = nextRevision
        val previousIds = tasks.map { it.id }.toSet()
        val wasEnabled = enabled("androidEnabled")
        val wasPrivate = enabled("privacyMode")
        settings = args["settings"] as? Map<*, *> ?: emptyMap<String, Any>()
        labels = args["labels"] as? Map<*, *> ?: emptyMap<String, Any>()
        tasks = (args["tasks"] as? List<*>)?.mapNotNull {
            (it as? Map<*, *>)?.let(BackgroundTask::fromMap)?.takeIf { task -> task.id.isNotEmpty() }
        } ?: emptyList()
        if ((!wasEnabled && enabled("androidEnabled")) ||
            (foreground && tasks.any { it.id !in previousIds })
        ) {
            blocked = false
        }
        if (!wasPrivate && enabled("privacyMode")) {
            clearCompletionNotifications()
        }
        reconcileService()
    }

    private fun reconcileService() {
        if (shouldRunService()) {
            val running = service
            if (running != null) {
                running.refresh()
            } else if (!serviceStarting) {
                try {
                    serviceStarting = true
                    ContextCompat.startForegroundService(
                        context,
                        Intent(context, GenerationForegroundService::class.java),
                    )
                } catch (error: RuntimeException) {
                    serviceStarting = false
                    blocked = true
                    recordError("foreground_service_start_failed: ${error.message}")
                }
            }
        } else {
            service?.stopGenerationService()
        }
    }

    fun serviceStarted(value: GenerationForegroundService) {
        serviceStarting = false
        service = value
        prefs.edit().putBoolean("service_was_active", true).apply()
        channel?.invokeMethod("statusChanged", null)
    }

    fun serviceStopped(value: GenerationForegroundService) {
        if (service === value) service = null
        serviceStarting = false
        prefs.edit().putBoolean("service_was_active", false).apply()
        channel?.invokeMethod("statusChanged", null)
    }

    fun stopTasks(reason: String? = null) {
        val ids = tasks.map { it.id }
        blocked = true
        if (reason != null) recordError(reason)
        channel?.invokeMethod(
            if (reason == null) "cancelTasks" else "interrupted",
            mapOf("ids" to ids, "reason" to reason),
        )
        service?.stopGenerationService()
    }

    fun onTaskRemoved() {
        if (!shouldRunService()) stopTasks()
    }

    fun discardPendingConversation() {
        prefs.edit().remove(PENDING_CONVERSATION).apply()
    }

    fun receiveConversation(intent: Intent?, recovering: Boolean = false) {
        val id = intent?.getStringExtra(CONVERSATION_EXTRA)?.takeIf { it.isNotBlank() } ?: return
        intent.removeExtra(CONVERSATION_EXTRA)
        if (recovering) return
        if (!dartReady) {
            prefs.edit().putString(PENDING_CONVERSATION, id).apply()
        } else {
            channel?.invokeMethod("openConversation", id)
        }
    }

    fun openIntent(id: String): Intent = Intent(context, MainActivity::class.java)
        .putExtra(CONVERSATION_EXTRA, id)
        .addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        )

    fun buildNotification(): Notification {
        ensureChannel()
        val task = tasks.firstOrNull()
        val title = if (tasks.size > 1) {
            "Turtle · ${tasks.size} ${label("tasks", "项任务")}"
        } else {
            task?.title?.ifBlank { "Turtle" } ?: "Turtle"
        }
        val content = task?.detail?.ifBlank { label("working", "后台生成中") }
            ?: label("working", "后台生成中")
        val open = PendingIntent.getActivity(
            context,
            4307,
            openIntent(task?.conversationId ?: ""),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val stop = PendingIntent.getService(
            context,
            4308,
            Intent(context, GenerationForegroundService::class.java)
                .setAction(GenerationForegroundService.STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(content)
            .setStyle(NotificationCompat.BigTextStyle().bigText(content))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setWhen(task?.startedAt ?: System.currentTimeMillis())
            .setUsesChronometer(true)
            .setContentIntent(open)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .addAction(0, label("stop", "停止任务"), stop)
            .build()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            context.getSystemService(NotificationManager::class.java)?.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Turtle 后台任务",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    setShowBadge(false)
                    setSound(null, null)
                }
            )
        }
    }

    fun status(): Map<String, Any> {
        val manager = context.getSystemService(NotificationManager::class.java)
        fun channelEnabled(id: String) = Build.VERSION.SDK_INT < 26 ||
            manager?.getNotificationChannel(id)?.importance != NotificationManager.IMPORTANCE_NONE
        return mapOf(
            "foregroundServiceActive" to (service != null && shouldRunService()),
            "activeTasks" to tasks.size,
            "notificationsAuthorized" to NotificationManagerCompat.from(context).areNotificationsEnabled(),
            "ongoingChannelEnabled" to channelEnabled(CHANNEL_ID),
            "completionChannelEnabled" to channelEnabled("kelivo_bg_chat_v2"),
            "batteryExempt" to (context.getSystemService(PowerManager::class.java)
                ?.isIgnoringBatteryOptimizations(context.packageName) == true),
            "overlayAuthorized" to false,
            "overlayVisible" to false,
            "liveUpdatesSupported" to false,
            "liveUpdatesAuthorized" to false,
            "liveUpdatePromoted" to false,
            "manufacturer" to Build.MANUFACTURER,
            "lastError" to (prefs.getString("last_error", "") ?: ""),
        )
    }

    fun serviceFailed(message: String) {
        blocked = true
        serviceStarting = false
        recordError(message)
        channel?.invokeMethod("statusChanged", null)
    }

    fun recordError(message: String) {
        prefs.edit().putString("last_error", message).apply()
        android.util.Log.w("TurtleBackground", message)
    }

    private fun clearCompletionNotifications() {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (Build.VERSION.SDK_INT >= 23) {
            for (item in manager.activeNotifications) {
                if (item.notification.channelId == "kelivo_bg_chat_v2") {
                    manager.cancel(item.tag, item.id)
                }
            }
        }
    }

    fun requestPermission(permission: String) {
        val host = activity.get() ?: return
        when (permission) {
            "notifications" -> if (Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS,
                ) != PackageManager.PERMISSION_GRANTED
            ) {
                ActivityCompat.requestPermissions(
                    host,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    NOTIFICATION_PERMISSION_REQUEST,
                )
            } else {
                openSettings("notifications")
            }
            "battery" -> openSettings("battery")
        }
    }

    fun permissionResult(requestCode: Int): Boolean {
        if (requestCode != NOTIFICATION_PERMISSION_REQUEST) return false
        channel?.invokeMethod("statusChanged", null)
        return true
    }

    fun openSettings(destination: String) {
        val host = activity.get() ?: return
        val packageUri = Uri.parse("package:${context.packageName}")
        val intents = mutableListOf<Intent>()
        when (destination) {
            "notifications" -> if (Build.VERSION.SDK_INT >= 26) {
                intents += Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            }
            "channels", "ongoingChannel" -> if (Build.VERSION.SDK_INT >= 26) {
                ensureChannel()
                intents += Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                    .putExtra(
                        Settings.EXTRA_CHANNEL_ID,
                        if (destination == "ongoingChannel") CHANNEL_ID else "kelivo_bg_chat_v2",
                    )
            }
            "battery" -> {
                intents += Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, packageUri)
                intents += Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            }
        }
        intents += Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, packageUri)
        for (intent in intents) {
            try {
                host.startActivity(intent)
                return
            } catch (_: Exception) {
            }
        }
    }
}
