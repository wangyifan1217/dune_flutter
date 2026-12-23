package nova.dunes.dunes_app

import android.content.Intent
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.CancellationSignal
import com.psyche.kelivo.workspace.WorkspacePlugin
import com.psyche.kelivo.DeviceLocalToolsHandler
import com.psyche.kelivo.background.TurtleBackgroundRuntime
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import android.util.AtomicFile
import android.net.wifi.WifiManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import org.json.JSONArray
import org.json.JSONObject

private const val RECORDER_TAG = "DunesRecorder"

class MainActivity : FlutterActivity() {
    private var turtleWorkspace: WorkspacePlugin? = null
    private var turtleDeviceTools: DeviceLocalToolsHandler? = null
    private var shareBridge: ShareBridge? = null
    private val voiceChannel = "dunes/audio_recorder"
    private val voiceStreamChannel = "dunes/audio_recorder_stream"
    private val voiceEventsChannel = "dunes/audio_recorder_events"
    private val meetingAudioChannel = "dunes/meeting_audio"
    private val mainHandler = Handler(Looper.getMainLooper())
    private var tpnsBridge: TpnsPushBridge? = null
    private var tauVoiceCallAudio: TauVoiceCallAudio? = null
    private var meetingAudioPicker: MeetingAudioFilePicker? = null
    private var voiceStreamSink: EventChannel.EventSink? = null
    private var recorderEventSink: EventChannel.EventSink? = null
    private var audioFocusRequest: AudioFocusRequest? = null

    // 16k/mono PCM 供实时转写；同时边录边编码为 AAC/m4a 供上传。
    private val sampleRate = 16000
    private val channelCount = 1
    private val bitsPerSample = 16
    private val frameBytes = channelCount * bitsPerSample / 8

    private var audioRecord: AudioRecord? = null
    private var recordThread: Thread? = null
    @Volatile private var streamingEncoder: StreamingAacM4aEncoder? = null
    @Volatile private var meetingEncoderUnavailable = false
    @Volatile private var meetingPcmSink: MeetingPcmSink? = null
    private val segmentPaths = mutableListOf<String>()
    private var recordBufferSize: Int = 0
    @Volatile private var isRecording = false
    @Volatile private var isPaused = false
    @Volatile private var pausedBySystemInterruption = false
    @Volatile private var capturedBytes = 0L
    @Volatile private var pauseReason = ""
    private var lastSilenceCheckMs = 0L
    @Volatile private var micConflictDetected = false
    private var outputPath: String? = null
    private var startedAtMs: Long = 0L
    private var accumulatedDurationMs: Long = 0L
    private var wakeLock: PowerManager.WakeLock? = null
    private var consecutiveReadErrors = 0
    /** 开录/续录后短时间内的空读不视为抢麦（设备刚就绪时常有短暂静音）。 */
    private var ignoreSilentConflictUntilMs: Long = 0L
    /** 小米等机型会掐断 VOICE_RECOGNITION，空读后重开麦克风的次数。 */
    private var audioSourceRecoveries = 0
    @Volatile private var recorderCleanupPending = false
    private var sessionTracking = false
    private var sessionTitle = ""
    @Volatile private var crashWav: CrashSafeWavWriter? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        turtleWorkspace = WorkspacePlugin(applicationContext).also {
            it.attachActivity(this)
            it.configure(flutterEngine.dartExecutor.binaryMessenger)
        }
        turtleDeviceTools = DeviceLocalToolsHandler(applicationContext).also {
            it.attachActivity(this)
            it.configure(flutterEngine.dartExecutor.binaryMessenger)
        }
        TurtleBackgroundRuntime.get(applicationContext).also {
            it.attachActivity(this)
            it.configure(flutterEngine.dartExecutor.binaryMessenger)
            it.receiveConversation(intent)
        }
        shareBridge = ShareBridge(applicationContext).also {
            it.attachActivity(this)
            it.configure(flutterEngine.dartExecutor.binaryMessenger)
            it.handleIncomingIntent(intent)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.dunes.app/biometric")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canAuthenticate" -> {
                        val can = when {
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.R -> {
                                val bm = getSystemService(BiometricManager::class.java)
                                bm?.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK) ==
                                    BiometricManager.BIOMETRIC_SUCCESS
                            }
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q -> {
                                @Suppress("DEPRECATION")
                                val bm = getSystemService(BiometricManager::class.java)
                                @Suppress("DEPRECATION")
                                bm?.canAuthenticate() == BiometricManager.BIOMETRIC_SUCCESS
                            }
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.P -> {
                                packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
                            }
                            else -> false
                        }
                        result.success(can)
                    }
                    "authenticate" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val reason = call.argument<String>("reason") ?: "验证身份以查看薪资明细"
                        val replied = java.util.concurrent.atomic.AtomicBoolean(false)
                        fun finish(ok: Boolean) {
                            if (replied.compareAndSet(false, true)) {
                                mainHandler.post { result.success(ok) }
                            }
                        }
                        try {
                            val prompt = BiometricPrompt.Builder(this)
                                .setTitle("身份验证")
                                .setSubtitle(reason)
                                .setNegativeButton("取消", mainExecutor) { _, _ -> finish(false) }
                                .build()
                            prompt.authenticate(
                                CancellationSignal(),
                                mainExecutor,
                                object : BiometricPrompt.AuthenticationCallback() {
                                    override fun onAuthenticationSucceeded(res: BiometricPrompt.AuthenticationResult?) {
                                        finish(true)
                                    }
                                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                                        finish(false)
                                    }
                                    override fun onAuthenticationFailed() {
                                        // Wait for system prompt retry or error/cancel.
                                    }
                                }
                            )
                        } catch (_: Exception) {
                            finish(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dunes/attendance_wifi")
            .setMethodCallHandler { call, result ->
                if (call.method != "currentNetwork") {
                    result.notImplemented()
                } else {
                    try {
                        @Suppress("DEPRECATION")
                        val info = (applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager).connectionInfo
                        @Suppress("DEPRECATION")
                        val ssid = info?.ssid?.takeUnless { it == WifiManager.UNKNOWN_SSID || it == "<unknown ssid>" }
                        val bssid = info?.bssid?.takeUnless { it == "02:00:00:00:00:00" }
                        result.success(mapOf("ssid" to ssid, "bssid" to bssid))
                    } catch (_: SecurityException) {
                        result.success(emptyMap<String, String>())
                    } catch (_: Exception) {
                        result.success(emptyMap<String, String>())
                    }
                }
            }
        MeetingRecordingService.taskRemovedListener = {
            flushLiveSessionForDeath()
        }
        tpnsBridge = TpnsPushBridge(applicationContext).also {
            it.attach(flutterEngine)
        }
        tauVoiceCallAudio = TauVoiceCallAudio(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, voiceChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> startRecord(call, result)
                    "pause" -> pauseRecord(result)
                    "resume" -> resumeRecord(result)
                    "stop" -> stopRecord(result, deleteFile = false)
                    "cancel" -> stopRecord(result, deleteFile = true)
                    "status" -> result.success(
                        mapOf(
                            "isRecording" to isRecording,
                            "isPaused" to isPaused,
                            "capturedBytes" to capturedBytes,
                            "durationMs" to if (sessionTracking) capturedBytes * 1000 / (sampleRate * frameBytes) else accumulatedDurationMs + currentSegmentDurationMs(),
                            "pauseReason" to pauseReason,
                            "pausedBySystemInterruption" to pausedBySystemInterruption,
                            "captureSilenced" to isCaptureSilenced(),
                        )
                    )
                    "consumeMeetingNotificationTap" -> {
                        val tapped = intent?.action == MeetingRecordingService.OPEN_MEETING_ACTION
                        if (tapped) intent.action = Intent.ACTION_MAIN
                        result.success(tapped)
                    }
                    "acknowledgeSavedRecording" -> {
                        val path = call.argument<String>("path").orEmpty()
                        if (path.isNotBlank()) AtomicFile(pendingRecordingFile(path)).delete()
                        result.success(true)
                    }
                    "abandonedSession" -> result.success(abandonedSessionPayload())
                    "recoverAbandonedSession" -> recoverAbandonedSession(result)
                    "discardAbandonedSession" -> {
                        discardAbandonedSession()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, voiceStreamChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    voiceStreamSink = events
                }

                override fun onCancel(arguments: Any?) {
                    voiceStreamSink = null
                }
            })
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, voiceEventsChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    recorderEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    recorderEventSink = null
                }
            })
        meetingAudioPicker = MeetingAudioFilePicker(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, meetingAudioChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickAudioFile" -> meetingAudioPicker?.pick(result)
                    "convertWavToM4a" -> {
                        val inputPath = call.argument<String>("inputPath")?.trim().orEmpty()
                        val outputPath = call.argument<String>("outputPath")?.trim().orEmpty()
                        if (inputPath.isEmpty() || outputPath.isEmpty()
                        ) {
                            result.error("INVALID_ARGS", "inputPath/outputPath required", null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            val ok = WavToM4aConverter.convert(inputPath, outputPath)
                            mainHandler.post {
                                if (ok) result.success(outputPath)
                                else result.error("CONVERT_FAILED", "wav to m4a failed", null)
                            }
                        }.start()
                    }
                    "startUploadForeground" -> {
                        val title = call.argument<String>("title")?.trim().orEmpty()
                            .ifEmpty { "正在上传会议录音" }
                        val progress = call.argument<Int>("progress") ?: -1
                        MeetingUploadForegroundService.startOrUpdate(applicationContext, title, progress)
                        result.success(true)
                    }
                    "stopUploadForeground" -> {
                        MeetingUploadForegroundService.stop(applicationContext)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (turtleWorkspace?.onActivityResult(requestCode, resultCode, data) == true) return
        if (meetingAudioPicker?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (TurtleBackgroundRuntime.get(applicationContext).permissionResult(requestCode)) return
        if (turtleWorkspace?.onRequestPermissionsResult(requestCode) == true) return
        if (turtleDeviceTools?.onRequestPermissionsResult(requestCode, grantResults) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun voiceRecordingDir(): File {
        // 用 filesDir，避免 cache 被系统清理导致中断后录音丢失。
        val dir = File(filesDir, "voice_recordings")
        if (!dir.exists()) dir.mkdirs()
        return dir
    }

    private fun newVoiceRecordingPath(prefix: String = "voice"): String {
        val stamp = System.currentTimeMillis()
        return File(voiceRecordingDir(), "$prefix-$stamp.m4a").absolutePath
    }

    private fun liveSessionFile(): File = File(voiceRecordingDir(), "live_session.json")

    private fun livePcmFile(): File = File(voiceRecordingDir(), "live_pcm.wav")

    private fun persistLiveSession() {
        if (!sessionTracking) return
        val segs = segmentPaths.filter { File(it).let { f -> f.exists() && f.length() > 0 } }.toMutableList()
        val current = outputPath
        if (!current.isNullOrBlank()) {
            val file = File(current)
            if (file.exists() && file.length() > 0 && !segs.contains(current)) {
                segs.add(current)
            }
        }
        val pcmPath = livePcmFile().absolutePath
        val pcmExists = livePcmFile().exists() && livePcmFile().length() > 44
        try {
            crashWav?.flushHeader()
            val json = JSONObject()
            json.put("title", sessionTitle)
            json.put("startedAtMs", startedAtMs)
            json.put(
                "durationMs",
                maxOf(capturedMs(), if (pcmExists) CrashSafeWavWriter.durationMs(pcmPath).toLong() else 0L)
            )
            json.put("segments", JSONArray(segs))
            json.put("pcmPath", pcmPath)
            liveSessionFile().writeText(json.toString())
        } catch (_: Exception) {
        }
    }

    private fun clearLiveSessionFile() {
        deleteQuietly(liveSessionFile())
    }

    // 会议录音只在真正暂停/结束时收尾编码器；固定 60 秒轮换会与采集线程并发
    // 操作 MediaCodec，部分 Vivo/OriginOS 设备会因此误触发麦克风占用暂停。
    private fun flushLiveSessionForDeath() {
        if (!isRecording || !sessionTracking) return
        if (!isPaused) {
            pauseRecordInternal(finalizeSegment = true)
            pausedBySystemInterruption = true
        } else {
            finalizeCurrentSegmentIfNeeded()
        }
        persistLiveSession()
        crashWav?.flushHeader()
    }

    private fun pendingRecordingFile(path: String): File =
        File(voiceRecordingDir(), "pending-${File(path).name}.json")

    // Persist the handoff before clearing the live index. Flutter acknowledges only
    // after a local copy AND its upload job (or explicit local save) are durable.
    private fun rememberStoppedRecording(path: String, durationMs: Long, title: String = sessionTitle) {
        val json = JSONObject().apply {
            put("title", title)
            put("durationMs", durationMs)
            put("pendingPath", path)
            put("segments", JSONArray().put(path))
            if (path.endsWith(".wav", ignoreCase = true)) put("pcmPath", path)
        }
        val atomic = AtomicFile(pendingRecordingFile(path))
        val stream = atomic.startWrite()
        try {
            stream.write(json.toString().toByteArray(Charsets.UTF_8))
            atomic.finishWrite(stream)
        } catch (e: Exception) {
            atomic.failWrite(stream)
            throw e
        }
    }

    private fun pendingRecording(): JSONObject? {
        for (file in voiceRecordingDir().listFiles().orEmpty().sortedBy { it.lastModified() }) {
            if (!file.name.startsWith("pending-") || !file.name.endsWith(".json")) continue
            try {
                val json = JSONObject(AtomicFile(file).openRead().bufferedReader().use { it.readText() })
                val path = json.optString("pendingPath")
                if (path.isNotBlank() && File(path).let { it.exists() && it.length() > 44 }) return json
            } catch (e: Exception) {
                Log.w(RECORDER_TAG, "Could not read pending recording", e)
            }
        }
        return null
    }

    private fun readAbandonedSession(includePending: Boolean = true): JSONObject? {
        if (isRecording && sessionTracking) return null
        if (includePending) pendingRecording()?.let { return it }
        val file = liveSessionFile()
        if (file.exists()) {
            try {
                return JSONObject(file.readText())
            } catch (_: Exception) {
            }
        }
        val pcm = livePcmFile()
        if (pcm.exists() && pcm.length() > 44) {
            return JSONObject().apply {
                put("title", "")
                put("durationMs", CrashSafeWavWriter.durationMs(pcm.absolutePath))
                put("segments", JSONArray())
                put("pcmPath", pcm.absolutePath)
            }
        }
        return null
    }

    private fun existingAbandonedSegments(json: JSONObject): List<String> {
        val raw = json.optJSONArray("segments") ?: JSONArray()
        val segs = mutableListOf<String>()
        for (i in 0 until raw.length()) {
            val path = raw.optString(i)
            val file = File(path)
            if (file.exists() && isPlayableAudio(path)) segs.add(path)
        }
        return segs
    }

    private fun abandonedPcmPath(json: JSONObject): String? {
        val path = json.optString("pcmPath")
        if (path.isBlank()) return null
        val file = File(path)
        if (!file.exists() || file.length() <= 44) return null
        return path
    }

    private fun abandonedSessionPayload(): Map<String, Any>? {
        val json = readAbandonedSession() ?: return null
        val pcm = abandonedPcmPath(json)
        val segs = existingAbandonedSegments(json)
        if (pcm == null && segs.isEmpty()) return null
        val durationMs = if (pcm != null) {
            maxOf(json.optLong("durationMs", 0L), CrashSafeWavWriter.durationMs(pcm).toLong())
        } else {
            json.optLong("durationMs", 0L)
        }
        return mapOf(
            "title" to json.optString("title"),
            "durationMs" to durationMs,
            "segmentCount" to maxOf(segs.size, if (pcm != null) 1 else 0),
        )
    }

    private fun recoverAbandonedSession(result: MethodChannel.Result) {
        val json = readAbandonedSession(includePending = !sessionTracking)
        if (json == null) {
            result.success(null)
            return
        }
        val pending = json.optString("pendingPath")
        val expected = maxOf(json.optLong("durationMs", 0L), if (sessionTracking) capturedMs() else 0L)
        val pcm = abandonedPcmPath(json)
        val raw = json.optJSONArray("segments") ?: JSONArray()
        val segs = List(raw.length()) { raw.optString(it) }
        Thread {
            if (pending.isNotBlank()) {
                val valid = if (pending.endsWith(".wav", ignoreCase = true)) {
                    validPcm(File(pending), expected)
                } else isCompleteMeetingAudio(pending, expected)
                mainHandler.post {
                    if (valid) result.success(mapOf("path" to pending, "durationMs" to expected))
                    else result.error("AUDIO_RECOVERY_FAILED", "录音完整性校验未通过，文件已保留", null)
                }
                return@Thread
            }
            if (pcm != null && validPcm(File(pcm), expected)) {
                val recovered = try {
                    detachLivePcm(File(pcm), json.optString("title"))
                } catch (e: Exception) {
                    Log.e(RECORDER_TAG, "PCM recovery could not preserve file", e)
                    mainHandler.post { result.error("AUDIO_RECOVERY_FAILED", "录音文件暂时无法保存，请检查手机空间后重试", null) }
                    return@Thread
                }
                val leftover = json.optJSONArray("segments") ?: JSONArray()
                for (i in 0 until leftover.length()) {
                    deleteQuietly(File(leftover.optString(i)))
                }
                val durationMs = CrashSafeWavWriter.durationMs(recovered)
                try {
                    completeStoppedSession(recovered, durationMs.toLong(), json.optString("title"))
                } catch (e: Exception) {
                    mainHandler.post { result.error("AUDIO_RECOVERY_FAILED", e.message, null) }
                    return@Thread
                }
                mainHandler.post {
                    result.success(
                        mapOf(
                            "path" to recovered,
                            "durationMs" to durationMs,
                        )
                    )
                }
                return@Thread
            }
            val durationMs = expected
            val path = try {
                completeSegments(segs, durationMs)
            } catch (e: Exception) {
                mainHandler.post { result.error("AUDIO_RECOVERY_FAILED", e.message, null) }
                return@Thread
            }
            try {
                if (path != null) {
                    completeStoppedSession(path, durationMs, json.optString("title"))
                    segs.filter { it != path }.forEach { deleteQuietly(File(it)) }
                }
            } catch (e: Exception) {
                mainHandler.post { result.error("AUDIO_RECOVERY_FAILED", e.message, null) }
                return@Thread
            }
            mainHandler.post {
                if (path.isNullOrBlank()) {
                    result.error("AUDIO_RECOVERY_FAILED", "无法确认录音完整，原始分段已保留", null)
                } else {
                    result.success(
                        mapOf(
                            "path" to path,
                            "durationMs" to durationMs,
                        )
                    )
                }
            }
        }.start()
    }

    private fun discardAbandonedSession(includePending: Boolean = true) {
        val json = readAbandonedSession(includePending)
        if (json != null && json.optString("pendingPath").isNotBlank()) {
            val path = json.optString("pendingPath")
            deleteQuietly(File(path))
            AtomicFile(pendingRecordingFile(path)).delete()
            return
        }
        if (json != null) {
            val raw = json.optJSONArray("segments") ?: JSONArray()
            for (i in 0 until raw.length()) {
                deleteQuietly(File(raw.optString(i)))
            }
            deleteQuietly(File(json.optString("pcmPath")))
        }
        closeCrashWav(deleteFile = true)
        clearLiveSessionFile()
    }

    private fun closeCrashWav(deleteFile: Boolean) {
        try {
            crashWav?.close()
        } catch (_: Exception) {
        }
        crashWav = null
        if (deleteFile) {
            deleteQuietly(livePcmFile())
        }
    }

    private fun startRecord(call: MethodCall, result: MethodChannel.Result) {
        if (recorderCleanupPending) {
            result.error("AUDIO_BUSY", "上一段录音已保存，麦克风仍在释放，请稍后重试", null)
            return
        }
        if (sessionTracking && !isRecording && liveSessionFile().exists()) {
            result.error("AUDIO_BUSY", "请先重试保存或放弃上一场会议录音", null)
            return
        }
        try {
            stopInternal(deleteFile = true)
            pruneOldVoiceRecordings()
            sessionTitle = call.argument<String>("title")?.trim().orEmpty()
            sessionTracking = call.argument<Boolean>("persistSession") == true
            capturedBytes = 0L
            pauseReason = ""
            lastSilenceCheckMs = 0L
            MeetingRecordingService.start(this)
            segmentPaths.clear()
            micConflictDetected = false
            consecutiveReadErrors = 0
            audioSourceRecoveries = 0
            meetingEncoderUnavailable = false

            // Meetings keep an independent PCM recording even if this device cannot encode AAC.
            if (sessionTracking) {
                closeCrashWav(deleteFile = true)
                crashWav = CrashSafeWavWriter(livePcmFile().absolutePath)
            }

            val m4aPath = newVoiceRecordingPath("voice")
            outputPath = m4aPath
            try {
                startNewSegmentEncoder(m4aPath)
            } catch (e: Exception) {
                if (!sessionTracking) throw e
                meetingEncoderUnavailable = true
                outputPath = null
                Log.w(RECORDER_TAG, "Meeting AAC unavailable; recording original WAV", e)
            }
            meetingPcmSink = if (sessionTracking) MeetingPcmSink(
                writeOriginal = { data, offset, length ->
                    checkNotNull(crashWav) { "Meeting PCM backup unavailable" }.write(data, offset, length)
                },
                writeEncoded = { data, offset, length -> streamingEncoder?.writePcm(data, offset, length) },
                onEncodingFailure = { error ->
                    meetingEncoderUnavailable = true
                    Log.w(RECORDER_TAG, "Meeting AAC write failed; continue recording WAV", error)
                },
            ).also { if (meetingEncoderUnavailable) it.disableEncoding() } else null
            openAudioRecordAndStart()

            isRecording = true
            isPaused = false
            pausedBySystemInterruption = false
            accumulatedDurationMs = 0L
            startedAtMs = System.currentTimeMillis()
            ignoreSilentConflictUntilMs = System.currentTimeMillis() + 3_000L
            ensureWakeLock()

            // 先准备崩溃保护文件，再启动采集线程，避免开录初始窗口丢掉 PCM。
            recordThread = Thread { writePcmLoop() }.also { it.start() }
            requestAudioFocusForRecording()
            persistLiveSession()
            refreshRecordingNotification()
            result.success(true)
        } catch (e: Exception) {
            stopInternal(deleteFile = true)
            result.error("AUDIO_START_FAILED", e.message, null)
        }
    }

    private fun startNewSegmentEncoder(path: String) {
        val encoder = StreamingAacM4aEncoder(
            outputPath = path,
            sampleRate = sampleRate,
            channels = channelCount,
        )
        encoder.start()
        streamingEncoder = encoder
        outputPath = path
    }

    private fun openAudioRecordAndStart() {
        releaseAudioRecordQuietly()
        val minBuf = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        )
        val bufferSize = if (minBuf > 0) minBuf * 2 else sampleRate * 2
        recordBufferSize = bufferSize
        val record = createAudioRecord(bufferSize)
        audioRecord = record
        record.startRecording()
        check(record.recordingState == AudioRecord.RECORDSTATE_RECORDING) { "麦克风未能开始采集，请检查权限或其他应用占用" }
    }

    /**
     * 长会议用 MIC，不要用 VOICE_RECOGNITION。
     * 小米 14 / HyperOS 会把识别源当成短语音会话，大约 3 分钟后静音并触发我们的「抢麦暂停」。
     */
    private fun createAudioRecord(bufferSize: Int): AudioRecord {
        val sources = mutableListOf(
            MediaRecorder.AudioSource.MIC,
            MediaRecorder.AudioSource.DEFAULT,
            MediaRecorder.AudioSource.CAMCORDER,
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
        )
        if (Build.VERSION.SDK_INT >= 24) {
            sources.add(1, MediaRecorder.AudioSource.UNPROCESSED)
        }
        for (source in sources) {
            val record = try {
                AudioRecord(
                    source,
                    sampleRate,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                    bufferSize
                )
            } catch (_: Exception) {
                continue
            }
            if (record.state == AudioRecord.STATE_INITIALIZED) {
                return record
            }
            record.release()
        }
        throw IllegalStateException("AudioRecord init failed")
    }

    private fun pauseRecord(result: MethodChannel.Result) {
        pausedBySystemInterruption = false
        pauseReason = "user"
        if (!isRecording) {
            result.success(false)
            return
        }
        if (isPaused) {
            result.success(true)
            return
        }
        try {
            pausedBySystemInterruption = false
            if (pauseRecordInternal(finalizeSegment = true)) {
                MeetingRecordingService.update(
                    this,
                    title = "沙丘 · 会议录音已暂停",
                    text = "点击继续后才会再采集，已录部分已保存"
                )
                result.success(true)
            } else {
                result.success(false)
            }
        } catch (e: Exception) {
            result.error("AUDIO_PAUSE_FAILED", e.message, null)
        }
    }

    /**
     * @param finalizeSegment 为 true 时立刻落盘当前片段（来电/其他语音软件抢麦时必须）。
     */
    private fun pauseRecordInternal(finalizeSegment: Boolean): Boolean {
        if (!isRecording || isPaused) return false
        accumulatedDurationMs += currentSegmentDurationMs()
        isPaused = true
        startedAtMs = 0L
        stopAudioRecordCapture()
        if (finalizeSegment) {
            finalizeCurrentSegmentIfNeeded()
        }
        try {
            crashWav?.flushHeader()
        } catch (e: Exception) {
            Log.w(RECORDER_TAG, "Paused PCM header flush failed; preserve raw data", e)
        }
        persistLiveSession()
        consecutiveReadErrors = 0
        return true
    }

    private fun stopAudioRecordCapture() {
        val record = audioRecord
        if (record != null &&
            record.recordingState == AudioRecord.RECORDSTATE_RECORDING
        ) {
            try {
                record.stop()
            } catch (_: IllegalStateException) {
            }
        }
    }

    private fun finalizeCurrentSegmentIfNeeded() {
        val encoder = streamingEncoder
        val path = outputPath
        streamingEncoder = null
        if (encoder == null || path.isNullOrBlank()) {
            outputPath = null
            return
        }
        val ok = try {
            if (sessionTracking && meetingEncoderUnavailable) {
                encoder.abort()
                false
            } else {
                encoder.finish()
            }
        } catch (_: Exception) {
            false
        }
        if (ok) {
            segmentPaths.add(path)
            persistLiveSession()
        } else {
            deleteQuietly(File(path))
        }
        outputPath = null
    }

    private fun resumeRecord(result: MethodChannel.Result) {
        if (!isRecording) {
            result.success(false)
            return
        }
        if (!isPaused) {
            result.success(true)
            return
        }
        try {
            resumeRecordInternal()
            pausedBySystemInterruption = false
            MeetingRecordingService.update(
                this,
                title = "沙丘 · 会议录音进行中",
                text = "正在后台录音，结束后生成纪要"
            )
            result.success(true)
        } catch (e: Exception) {
            isPaused = true
            result.error("AUDIO_RESUME_FAILED", e.message, null)
        }
    }

    private fun resumeRecordInternal() {
        requestAudioFocusForRecording()
        openAudioRecordAndStart()
        if (streamingEncoder == null && !meetingEncoderUnavailable) {
            startNewSegmentEncoder(newVoiceRecordingPath("voice"))
        }
        micConflictDetected = false
        pauseReason = ""
        consecutiveReadErrors = 0
        audioSourceRecoveries = 0
        isPaused = false
        startedAtMs = System.currentTimeMillis()
        ignoreSilentConflictUntilMs = System.currentTimeMillis() + 3_000L
        if (recordThread?.isAlive != true) {
            recordThread = Thread { writePcmLoop() }.also { it.start() }
        }
    }

    private fun tryNativeResumeAfterSystemInterruption() {
        if (!isRecording || !isPaused || !pausedBySystemInterruption) return
        try {
            resumeRecordInternal()
            pausedBySystemInterruption = false
            MeetingRecordingService.update(
                this,
                title = "沙丘 · 会议录音进行中",
                text = "正在后台录音，结束后生成纪要"
            )
            emitRecorderEvent("resumed", "system")
        } catch (_: Exception) {
            emitRecorderEvent("interruptionEnded")
        }
    }

    private fun writePcmLoop() {
        val bufferSize = if (recordBufferSize > 0) recordBufferSize else sampleRate * 2
        val buf = ByteArray(bufferSize)
        try {
            while (isRecording) {
                if (isPaused) {
                    Thread.sleep(50)
                    continue
                }
                val record = audioRecord
                if (record == null) {
                    handleMicConflict("audioRecordGone")
                    break
                }
                if (sessionTracking && System.currentTimeMillis() - lastSilenceCheckMs >= 1000L) {
                    lastSilenceCheckMs = System.currentTimeMillis()
                    // System-muted capture still returns bytes; zero-read detection cannot detect it.
                    if (isCaptureSilenced()) {
                        handleMicConflict("audioRecordSilent")
                        break
                    }
                }
                val read = try {
                    record.read(buf, 0, buf.size)
                } catch (e: Exception) {
                    Log.e(RECORDER_TAG, "AudioRecord read failed", e)
                    AudioRecord.ERROR_INVALID_OPERATION
                }
                when {
                    read > 0 -> {
                        consecutiveReadErrors = 0
                        val usable = read - (read % frameBytes)
                        if (usable > 0) {
                            if (sessionTracking) {
                                try {
                                    checkNotNull(meetingPcmSink) { "Meeting PCM sink unavailable" }.write(buf, 0, usable)
                                } catch (e: Exception) {
                                    Log.e(RECORDER_TAG, "Meeting PCM write failed", e)
                                    handleMicConflict("audioFileWriteError")
                                    break
                                }
                            } else {
                                // Chat voice retains its AAC path and existing return contract.
                                streamingEncoder?.writePcm(buf, 0, usable)
                            }
                            emitAudioChunk(buf, usable)
                            capturedBytes += usable
                        }
                    }
                    read == -6 /* ERROR_DEAD_OBJECT */ ||
                        read == AudioRecord.ERROR_INVALID_OPERATION ||
                        read == AudioRecord.ERROR_BAD_VALUE ||
                        read == AudioRecord.ERROR -> {
                        consecutiveReadErrors++
                        if (consecutiveReadErrors == 1) Log.w(RECORDER_TAG, "AudioRecord read error=$read")
                        if (consecutiveReadErrors >= 3) {
                            if (tryRecoverAudioRecord()) {
                                consecutiveReadErrors = 0
                                continue
                            }
                            handleMicConflict("audioRecordError")
                            break
                        }
                        Thread.sleep(30)
                    }
                    read == 0 -> {
                        consecutiveReadErrors++
                        // 约 3s 连续空读，且不在开录宽限期内，才判定为静默抢麦。
                        if (consecutiveReadErrors >= 150 &&
                            System.currentTimeMillis() >= ignoreSilentConflictUntilMs
                        ) {
                            if (tryRecoverAudioRecord()) {
                                consecutiveReadErrors = 0
                                continue
                            }
                            handleMicConflict("audioRecordSilent")
                            break
                        }
                        Thread.sleep(20)
                    }
                    else -> {
                        consecutiveReadErrors++
                        if (consecutiveReadErrors >= 5) {
                            handleMicConflict("audioRecordError")
                            break
                        }
                        Thread.sleep(30)
                    }
                }
            }
        } catch (e: Exception) {
            Log.e(RECORDER_TAG, "Audio capture loop failed", e)
            if (isRecording && !isPaused) {
                handleMicConflict("audioRecordException")
            }
        }
    }

    private fun tryRecoverAudioRecord(): Boolean {
        if (!isRecording || isPaused || !sessionTracking || audioSourceRecoveries >= 2) {
            return false
        }
        return try {
            openAudioRecordAndStart()
            audioSourceRecoveries++
            ignoreSilentConflictUntilMs = System.currentTimeMillis() + 3_000L
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun handleMicConflict(reason: String) {
        if (!isRecording || isPaused || micConflictDetected) return
        micConflictDetected = true
        mainHandler.post {
            if (!isRecording || isPaused) return@post
            if (pauseRecordInternal(finalizeSegment = true)) {
                pausedBySystemInterruption = reason != "audioFileWriteError"
                pauseReason = reason
                emitRecorderEvent("paused", reason)
                MeetingRecordingService.update(
                    this,
                    title = "沙丘 · 会议录音已暂停",
                    text = if (reason == "audioFileWriteError") "文件写入失败，请检查手机空间并尝试保存已录部分"
                        else "麦克风被占用，结束后将自动继续，已录部分已保存"
                )
            }
        }
    }

    private fun emitAudioChunk(buffer: ByteArray, size: Int) {
        val sink = voiceStreamSink ?: return
        val copy = buffer.copyOf(size)
        mainHandler.post {
            sink.success(copy)
        }
    }

    private fun capturedMs() = capturedBytes * 1000L / (sampleRate * frameBytes)

    private fun validPcm(file: File, expected: Long): Boolean =
        file.length() > 44 && CrashSafeWavWriter.durationMs(file.absolutePath).toLong() >= expected &&
            CrashSafeWavWriter.repairHeader(file.absolutePath)

    private fun completeSegments(paths: List<String>, expected: Long): String? =
        MeetingAudioIntegrity.select(paths, expected, ::isPlayableAudio, ::isCompleteMeetingAudio) {
            val merged = newVoiceRecordingPath("voice-merged")
            if (M4aSegmentMerger.merge(paths, merged)) merged else {
                deleteQuietly(File(merged))
                null
            }
        }

    private fun stopMeetingWithFallback(result: MethodChannel.Result) {
        recorderCleanupPending = true
        isRecording = false
        isPaused = true
        val saveDone = java.util.concurrent.atomic.AtomicBoolean(false)
        val nativeDone = java.util.concurrent.atomic.AtomicBoolean(false)
        fun releaseCleanupGuard() {
            if (saveDone.get() && nativeDone.get()) {
                recorderCleanupPending = recordThread?.isAlive == true ||
                    audioRecord != null || streamingEncoder != null
            }
        }
        Thread({
            var cleanupStarted = false
            try {
                closeCrashWav(deleteFile = false)
                val pcm = livePcmFile()
                check(validPcm(pcm, capturedMs())) { "录音文件暂时无法保存，请检查手机空间" }
                val duration = CrashSafeWavWriter.durationMs(pcm.absolutePath).toLong()
                val title = sessionTitle
                val fallback = File(voiceRecordingDir(), "voice-pcm-${System.currentTimeMillis()}.wav")
                // Renaming on the same filesystem does not copy/re-encode the recording.
                rememberStoppedRecording(fallback.absolutePath, duration, title)
                check(pcm.renameTo(fallback)) { "录音文件暂时无法保存，原始录音已保留，请重试" }
                val gate = MeetingRecordingSaveGate(fallback.absolutePath)
                Thread({
                    var encoded: String? = null
                    try {
                        // Normal path: finalize the AAC already encoded during capture.
                        // A vendor stop/release that hangs cannot block the fallback thread.
                        stopInternal(deleteFile = false)
                        val candidate = outputPath
                        if (!meetingEncoderUnavailable && candidate != null &&
                            isCompleteMeetingAudio(candidate, duration)) {
                            encoded = candidate
                        }
                        // The full WAV is already detached and indexed, even on timeout.
                        segmentPaths.filter { it != encoded }.forEach { deleteQuietly(File(it)) }
                        completeStoppedSession()
                    } catch (e: Exception) {
                        Log.w(RECORDER_TAG, "Native finalization failed; original WAV retained", e)
                    } finally {
                        if (!gate.complete(encoded) && encoded != null) {
                            // Timeout already returned WAV. Never swap/delete that chosen file.
                            deleteQuietly(File(encoded))
                        }
                        nativeDone.set(true)
                        releaseCleanupGuard()
                    }
                }, "dunes-meeting-finalize").start()
                cleanupStarted = true
                val selected = gate.awaitPath(3_500)
                // Usually the latch opens immediately. The deadline applies only to
                // slow/hung native finalization, not to recording duration.
                if (selected != fallback.absolutePath) {
                    rememberStoppedRecording(selected, duration, title)
                    AtomicFile(pendingRecordingFile(fallback.absolutePath)).delete()
                    deleteQuietly(fallback)
                }
                releaseWakeLock()
                MeetingRecordingService.stop(this)
                mainHandler.post { result.success(mapOf("path" to selected, "durationMs" to duration)) }
            } catch (e: Exception) {
                mainHandler.post { result.error("AUDIO_STOP_FAILED", e.message, null) }
            } finally {
                saveDone.set(true)
                if (cleanupStarted) releaseCleanupGuard()
                else recorderCleanupPending = recordThread?.isAlive == true
            }
        }, "dunes-meeting-save").start()
    }

    // A playable prefix is insufficient: a failed segment must not silently truncate
    // a meeting. PCM byte count is the independent reference duration.
    private fun isCompleteMeetingAudio(path: String, expectedDurationMs: Long): Boolean {
        if (!isPlayableAudio(path)) return false
        val extractor = MediaExtractor()
        return try {
            extractor.setDataSource(path)
            (0 until extractor.trackCount).any { index ->
                val format = extractor.getTrackFormat(index)
                format.getString(MediaFormat.KEY_MIME).orEmpty().startsWith("audio/") &&
                    format.containsKey(MediaFormat.KEY_DURATION) &&
                    format.getLong(MediaFormat.KEY_DURATION) / 1000 >= expectedDurationMs - 250
            }
        } catch (_: Exception) {
            false
        } finally {
            try { extractor.release() } catch (_: Exception) { }
        }
    }

    private fun stopRecord(result: MethodChannel.Result, deleteFile: Boolean) {
        if (recorderCleanupPending) {
            result.error("AUDIO_BUSY", "麦克风仍在释放，请稍后重试", null)
            return
        }
        if (sessionTracking && !deleteFile && livePcmFile().length() > 44 &&
            CrashSafeWavWriter.durationMs(livePcmFile().absolutePath).toLong() >= capturedMs()) {
            stopMeetingWithFallback(result)
            return
        }
        val meeting = sessionTracking
        Thread({
            try {
                val duration = stopInternal(deleteFile)
                val path = outputPath
                // 文件已交给 Flutter：清掉引用，避免下次 start/cancel 走 stopInternal(deleteFile = true)
                // 时把这场会议的录音当成「当前录音」删掉。
                val usable = !path.isNullOrBlank() && File(path).let { it.exists() && it.length() > 0 }
                if (usable || deleteFile) completeStoppedSession(if (meeting && !deleteFile) path else null, duration)
                if (!deleteFile && !path.isNullOrBlank() && !usable) {
                    Log.w(RECORDER_TAG, "stop returned missing file path=$path")
                }
                mainHandler.post {
                    if (!deleteFile && !usable && meeting) {
                        result.error("AUDIO_EMPTY_RECORDING", "未采集到有效录音，请检查麦克风权限或占用情况后重试", null)
                    } else if (deleteFile || !usable) {
                        result.success(null)
                    } else {
                        result.success(
                            mapOf(
                                "path" to path,
                                "durationMs" to duration
                            )
                        )
                    }
                }
            } catch (e: Exception) {
                Log.e(RECORDER_TAG, "stop failed deleteFile=$deleteFile", e)
                if (deleteFile) {
                    try {
                        stopInternal(deleteFile = true)
                    } catch (_: Exception) {
                    }
                    mainHandler.post {
                        result.error("AUDIO_STOP_FAILED", e.message, null)
                    }
                    return@Thread
                }
                // 结束保存出错时绝不删录音：先救回能用的文件交给 Flutter。
                val salvaged = try {
                    salvageAfterStopFailure()
                } catch (_: Exception) {
                    null
                }
                try {
                    if (salvaged != null) completeStoppedSession(if (meeting) salvaged.first else null, salvaged.second)
                } catch (handoffError: Exception) {
                    mainHandler.post { result.error("AUDIO_STOP_FAILED", handoffError.message, null) }
                    return@Thread
                }
                mainHandler.post {
                    if (salvaged != null) {
                        result.success(
                            mapOf(
                                "path" to salvaged.first,
                                "durationMs" to salvaged.second
                            )
                        )
                    } else {
                        result.error("AUDIO_STOP_FAILED", e.message, null)
                    }
                }
            }
        }, "dunes-audio-stop").start()
    }

    /** Clear recovery metadata only after a usable file has been selected or explicitly discarded. */
    private fun completeStoppedSession(path: String? = null, durationMs: Long = 0, title: String = sessionTitle) {
        if (path != null) rememberStoppedRecording(path, durationMs, title)
        if (sessionTracking && path != null) {
            segmentPaths.filter { it != path }.forEach { deleteQuietly(File(it)) }
            deleteQuietly(livePcmFile())
        }
        meetingPcmSink = null
        outputPath = null
        segmentPaths.clear()
        if (sessionTracking || path != null) clearLiveSessionFile()
        sessionTracking = false
        sessionTitle = ""
    }

    /** 结束后的录音不再由下一次 start 顺手删除，这里统一清掉 7 天前的旧文件。 */
    private fun pruneOldVoiceRecordings() {
        val cutoff = System.currentTimeMillis() - 7L * 24 * 60 * 60 * 1000
        val live = livePcmFile().absolutePath
        try {
            voiceRecordingDir().listFiles()?.forEach { f ->
                if (f.isFile && f.absolutePath != live && !pendingRecordingFile(f.absolutePath).exists() && f.name.startsWith("voice") &&
                    f.lastModified() < cutoff
                ) {
                    deleteQuietly(f)
                }
            }
        } catch (_: Exception) {
        }
    }

    /** stop 中途异常时，从兜底 PCM 或已收尾的分段里挑一个能用的文件。 */
    private fun salvageAfterStopFailure(): Pair<String, Long>? {
        isRecording = false
        isPaused = false
        try {
            stopAudioRecordCapture()
        } catch (_: Exception) {
        }
        try {
            releaseAudioRecordQuietly()
        } catch (_: Exception) {
        }
        try {
            releaseWakeLock()
        } catch (_: Exception) {
        }
        try {
            MeetingRecordingService.stop(this)
        } catch (_: Exception) {
        }
        try {
            crashWav?.close()
        } catch (_: Exception) {
        }
        crashWav = null
        val candidates = (segmentPaths.toList() + listOfNotNull(outputPath)).distinct()
        val pcm = livePcmFile()
        if (sessionTracking && validPcm(pcm, capturedMs())) {
            val durationMs = CrashSafeWavWriter.durationMs(pcm.absolutePath).toLong()
            val path = detachLivePcm(pcm)
            for (item in candidates) {
                if (item != path) deleteQuietly(File(item))
            }
            return Pair(path, durationMs)
        }
        if (sessionTracking) {
            val expected = capturedMs()
            return completeSegments(candidates, expected)?.let { Pair(it, expected) }
        }
        val playable = candidates.filter { isPlayableAudio(it) }
        val best = M4aSegmentMerger.largestExistingPath(playable) ?: return null
        return Pair(best, accumulatedDurationMs)
    }

    /**
     * 把兜底 PCM 改名成独立文件再交出去。否则 live_pcm.wav 会被下一场录音覆盖，
     * 下次启动还会被误判成「未完成的会议录音」。
     */
    private fun detachLivePcm(pcm: File, title: String = sessionTitle): String {
        val dest = File(voiceRecordingDir(), "voice-pcm-${System.currentTimeMillis()}.wav")
        rememberStoppedRecording(dest.absolutePath, CrashSafeWavWriter.durationMs(pcm.absolutePath).toLong(), title)
        if (pcm.renameTo(dest)) return dest.absolutePath
        // Never hand out live_pcm.wav: the next recording would overwrite it.
        try {
            pcm.copyTo(dest, overwrite = false)
            check(dest.length() == pcm.length() && dest.length() > 44) { "PCM copy incomplete" }
            deleteQuietly(pcm)
            return dest.absolutePath
        } catch (e: Exception) {
            deleteQuietly(dest)
            throw e
        }
    }

    /** 只看大小不够：编码器收尾失败的 m4a 有内容但没有索引，放不出来。 */
    private fun isPlayableAudio(path: String): Boolean {
        val file = File(path)
        if (!file.exists() || file.length() <= 0) return false
        val extractor = MediaExtractor()
        return try {
            extractor.setDataSource(path)
            var ok = false
            for (i in 0 until extractor.trackCount) {
                val mime = extractor.getTrackFormat(i).getString(MediaFormat.KEY_MIME).orEmpty()
                if (mime.startsWith("audio/")) {
                    extractor.selectTrack(i)
                    if (extractor.sampleTime >= 0) {
                        ok = true
                        break
                    }
                }
            }
            ok
        } catch (_: Exception) {
            false
        } finally {
            try {
                extractor.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun currentSegmentDurationMs(): Long {
        if (!isRecording || isPaused || startedAtMs <= 0L) return 0L
        return (System.currentTimeMillis() - startedAtMs).coerceAtLeast(0L)
    }

    private fun stopInternal(deleteFile: Boolean): Long {
        if (isRecording && !isPaused) {
            accumulatedDurationMs += currentSegmentDurationMs()
        }
        val duration = accumulatedDurationMs
        val cancelTrackedSession = deleteFile && sessionTracking
        val stopTrackedSession = sessionTracking
        isRecording = false
        isPaused = false
        pausedBySystemInterruption = false
        micConflictDetected = false
        // 先停采集，避免录音线程卡在 read() 上，join 把主线程拖死。
        stopAudioRecordCapture()
        try {
            recordThread?.join(3000)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        check(recordThread?.isAlive != true) { "录音正在收尾，请稍后重试保存" }
        recordThread = null

        releaseAudioRecordQuietly()
        startedAtMs = 0L
        accumulatedDurationMs = 0L
        consecutiveReadErrors = 0
        audioSourceRecoveries = 0
        releaseWakeLock()
        abandonAudioFocusForRecording()
        MeetingRecordingService.stop(this)

        if (deleteFile) {
            streamingEncoder?.abort()
            streamingEncoder = null
            deleteQuietly(outputPath?.let { File(it) })
            outputPath = null
            for (path in segmentPaths) {
                deleteQuietly(File(path))
            }
            segmentPaths.clear()
            if (stopTrackedSession) {
                closeCrashWav(deleteFile = true)
            }
            if (cancelTrackedSession) {
                // Cancelling the live capture must not delete a completed handoff.
                discardAbandonedSession(includePending = false)
            }
            if (stopTrackedSession) {
                sessionTracking = false
                sessionTitle = ""
            }
            return 0L
        }

        try {
            crashWav?.flushHeader()
        } catch (e: Exception) {
            Log.w(RECORDER_TAG, "PCM header flush failed; will repair from file length", e)
        }
        closeCrashWav(deleteFile = false)
        finalizeCurrentSegmentIfNeeded()
        val paths = segmentPaths.toList()
        val pcm = livePcmFile()
        if (stopTrackedSession) {
            val expected = capturedMs()
            persistLiveSession()
            outputPath = completeSegments(paths, expected)
            if (outputPath == null && validPcm(pcm, expected)) outputPath = detachLivePcm(pcm)
            return expected
        }
        Log.i(RECORDER_TAG, "stop segments=${paths.size} pcmBytes=${if (pcm.exists()) pcm.length() else -1}")

        // Ordinary chat voice only.
        if (paths.size <= 1) {
            outputPath = paths.firstOrNull()
            return duration
        }

        val merged = newVoiceRecordingPath("voice-merged")
        if (M4aSegmentMerger.merge(paths, merged) && isPlayableAudio(merged)) {
            outputPath = merged
            for (path in paths) {
                if (path != merged) deleteQuietly(File(path))
            }
            return duration
        }
        Log.w(RECORDER_TAG, "merge failed segments=${paths.size}")
        deleteQuietly(File(merged))
        val keep = M4aSegmentMerger.largestExistingPath(paths.filter { isPlayableAudio(it) })
            ?: M4aSegmentMerger.largestExistingPath(paths)
        outputPath = keep
        for (path in paths) {
            if (path != keep) deleteQuietly(File(path))
        }
        return duration
    }

    private fun releaseAudioRecordQuietly() {
        val record = audioRecord
        audioRecord = null
        if (record == null) return
        try {
            if (record.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
                record.stop()
            }
        } catch (_: IllegalStateException) {
        } finally {
            try {
                record.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun deleteQuietly(file: File?) {
        if (file == null) return
        try {
            if (file.exists()) file.delete()
        } catch (_: Exception) {
        }
    }

    private fun ensureWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(POWER_SERVICE) as? PowerManager ?: return
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "dunes:meeting-recorder").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {
        } finally {
            wakeLock = null
        }
    }

    private fun refreshRecordingNotification() {
        if (!isRecording || isPaused || !sessionTracking) return
        val totalMs = accumulatedDurationMs + currentSegmentDurationMs()
        val minutes = (totalMs / 60000L).toInt()
        val seconds = ((totalMs / 1000L) % 60L).toInt()
        MeetingRecordingService.update(
            this,
            title = "沙丘 · 会议录音进行中",
            text = String.format("已录 %d:%02d，结束后生成纪要", minutes, seconds)
        )
    }

    private fun emitRecorderEvent(kind: String, reason: String? = null) {
        val sink = recorderEventSink ?: return
        val payload = mutableMapOf<String, Any>("kind" to kind)
        if (!reason.isNullOrBlank()) {
            payload["reason"] = reason
        }
        mainHandler.post { sink.success(payload) }
    }

    override fun onResume() {
        super.onResume()
        TurtleBackgroundRuntime.get(applicationContext).setForeground(true)
        tryNativeResumeAfterSystemInterruption()
    }

    override fun onPause() {
        TurtleBackgroundRuntime.get(applicationContext).setForeground(false)
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        TurtleBackgroundRuntime.get(applicationContext).receiveConversation(intent)
        shareBridge?.handleIncomingIntent(intent)
        if (intent.action == MeetingRecordingService.OPEN_MEETING_ACTION) {
            emitRecorderEvent("openMeeting")
        }
    }

    private fun isCaptureSilenced(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        return try {
            audioRecord?.activeRecordingConfiguration?.isClientSilenced == true
        } catch (_: Exception) { false }
    }

    override fun onDestroy() {
        TurtleBackgroundRuntime.get(applicationContext).detachActivity(this)
        shareBridge?.detachActivity(this)
        shareBridge?.dispose()
        shareBridge = null
        turtleDeviceTools?.detachActivity(this)
        turtleDeviceTools?.dispose()
        turtleDeviceTools = null
        turtleWorkspace?.detachActivity(this)
        turtleWorkspace?.dispose()
        turtleWorkspace = null
        MeetingRecordingService.taskRemovedListener = null
        flushLiveSessionForDeath()
        super.onDestroy()
    }

    private val audioFocusChangeListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        mainHandler.post {
            when (focusChange) {
                AudioManager.AUDIOFOCUS_LOSS,
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                    if (isRecording && !isPaused && pauseRecordInternal(finalizeSegment = true)) {
                        pausedBySystemInterruption = true
                        pauseReason = "audioFocusLoss"
                        emitRecorderEvent("paused", "audioFocusLoss")
                        MeetingRecordingService.update(
                            this,
                            title = "沙丘 · 会议录音已暂停",
                            text = "音频被系统中断，返回应用后将尝试继续录音"
                        )
                    }
                }
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                    // 通知/导航压低音量，会议录音继续采。
                }
                AudioManager.AUDIOFOCUS_GAIN -> {
                    tryNativeResumeAfterSystemInterruption()
                }
            }
        }
    }

    private fun requestAudioFocusForRecording() {
        // 长会议只采集、不播声音。抢 VOICE_COMMUNICATION 焦点会被小米当成网络通话，约 3 分钟掐断。
        if (sessionTracking) return
        val am = getSystemService(AUDIO_SERVICE) as? AudioManager ?: return
        if (Build.VERSION.SDK_INT >= 26) {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setAudioAttributes(attrs)
                .setOnAudioFocusChangeListener(audioFocusChangeListener, mainHandler)
                .setAcceptsDelayedFocusGain(true)
                .build()
            audioFocusRequest = request
            am.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            am.requestAudioFocus(
                audioFocusChangeListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK,
            )
        }
    }

    private fun abandonAudioFocusForRecording() {
        val am = getSystemService(AUDIO_SERVICE) as? AudioManager ?: return
        if (Build.VERSION.SDK_INT >= 26) {
            audioFocusRequest?.let { am.abandonAudioFocusRequest(it) }
            audioFocusRequest = null
        } else {
            @Suppress("DEPRECATION")
            am.abandonAudioFocus(audioFocusChangeListener)
        }
    }
}
