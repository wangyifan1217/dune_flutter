package com.psyche.kelivo.background

import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Turtle 后台流式生成保活前台服务（dataSync 类型），与会议录音/语音通话服务独立运行。
 */
class GenerationForegroundService : Service() {
    companion object {
        const val STOP = "kelivo.background.STOP"
    }

    private val runtime get() = TurtleBackgroundRuntime.get(applicationContext)
    private var wakeLock: PowerManager.WakeLock? = null
    private var stopping = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        stopping = false
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(
                    TurtleBackgroundRuntime.NOTIFICATION_ID,
                    runtime.buildNotification(),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                startForeground(
                    TurtleBackgroundRuntime.NOTIFICATION_ID,
                    runtime.buildNotification(),
                )
            }
            runtime.serviceStarted(this)
            if (intent?.action == STOP) {
                runtime.stopTasks()
            } else if (!runtime.shouldRunService()) {
                stopGenerationService()
            } else {
                acquireWakeLock()
            }
        } catch (error: RuntimeException) {
            runtime.serviceFailed("foreground_service_failed: ${error.message}")
            stopGenerationService()
        }
        return START_NOT_STICKY
    }

    fun refresh() {
        if (stopping) return
        val manager = getSystemService(NotificationManager::class.java)
        manager?.notify(TurtleBackgroundRuntime.NOTIFICATION_ID, runtime.buildNotification())
    }

    @android.annotation.SuppressLint("WakelockTimeout")
    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        wakeLock = getSystemService(PowerManager::class.java)?.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "Dunes:TurtleGeneration",
        )?.apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        runtime.onTaskRemoved()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        runtime.stopTasks("foreground_service_timeout")
        stopGenerationService()
    }

    fun stopGenerationService() {
        if (stopping) return
        stopping = true
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        runtime.serviceStopped(this)
        stopSelf()
    }

    override fun onDestroy() {
        if (!stopping && runtime.shouldRunService()) {
            runtime.stopTasks("foreground_service_stopped")
        }
        stopGenerationService()
        super.onDestroy()
    }
}
