package nova.dunes.dunes_app

import android.app.Activity
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Parcelable
import android.provider.OpenableColumns
import android.util.Log
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

private const val SHARE_TAG = "DunesShareBridge"

/**
 * 原生分享桥接（dunes/share）：
 * - 外发分享：调起系统分享面板（支持微信好友/群等外部应用），支持文本与单/多文件。
 * - 外部接收：接收来自微信等外部应用的 ACTION_SEND / ACTION_SEND_MULTIPLE / ACTION_VIEW 文件与文本。
 */
class ShareBridge(private val appContext: Context) : MethodChannel.MethodCallHandler {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var activity: Activity? = null
    private var channel: MethodChannel? = null

    @Volatile
    private var pendingIncoming: Map<String, Any?>? = null

    @Volatile
    private var flutterReady: Boolean = false

    fun attachActivity(act: Activity) {
        activity = act
    }

    fun detachActivity(act: Activity) {
        if (activity === act) {
            activity = null
        }
    }

    fun configure(messenger: BinaryMessenger) {
        channel?.setMethodCallHandler(null)
        channel = MethodChannel(messenger, "dunes/share").also {
            it.setMethodCallHandler(this)
        }
    }

    fun dispose() {
        channel?.setMethodCallHandler(null)
        channel = null
        activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "shareText" -> {
                val text = call.argument<String>("text")?.trim().orEmpty()
                val subject = call.argument<String>("subject")?.trim()
                if (text.isEmpty()) {
                    result.error("EMPTY_TEXT", "分享内容为空", null)
                    return
                }
                shareTextInternal(text, subject, result)
            }
            "shareFiles" -> {
                val paths = call.argument<List<String>>("paths").orEmpty()
                    .map { it.trim() }
                    .filter { it.isNotEmpty() }
                val mimeType = call.argument<String>("mimeType")?.trim()
                val text = call.argument<String>("text")?.trim()
                val subject = call.argument<String>("subject")?.trim()
                if (paths.isEmpty()) {
                    result.error("EMPTY_FILES", "未提供分享文件", null)
                    return
                }
                shareFilesInternal(paths, mimeType, text, subject, result)
            }
            "consumePendingShared" -> {
                flutterReady = true
                val payload = pendingIncoming
                pendingIncoming = null
                result.success(payload)
            }
            else -> result.notImplemented()
        }
    }

    private fun shareTextInternal(text: String, subject: String?, result: MethodChannel.Result) {
        val act = activity ?: run {
            result.error("NO_ACTIVITY", "当前界面不可用", null)
            return
        }
        try {
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, text)
                if (!subject.isNullOrEmpty()) {
                    putExtra(Intent.EXTRA_SUBJECT, subject)
                }
            }
            val chooser = Intent.createChooser(intent, "转发到微信或外部应用")
            act.startActivity(chooser)
            result.success(true)
        } catch (e: Exception) {
            Log.e(SHARE_TAG, "shareText failed", e)
            result.error("SHARE_FAILED", e.message ?: "调起系统分享失败", null)
        }
    }

    private fun shareFilesInternal(
        paths: List<String>,
        mimeType: String?,
        text: String?,
        subject: String?,
        result: MethodChannel.Result,
    ) {
        val act = activity ?: run {
            result.error("NO_ACTIVITY", "当前界面不可用", null)
            return
        }
        ioExecutor.execute {
            try {
                val authority = "${appContext.packageName}.dunes_share_provider"
                val uris = ArrayList<Uri>(paths.size)
                val resolvedMimes = mutableSetOf<String>()

                for (rawPath in paths) {
                    val src = File(rawPath)
                    if (!src.exists() || !src.isFile) continue
                    val shareable = ensureInShareableDir(src)
                    val uri = FileProvider.getUriForFile(appContext, authority, shareable)
                    uris.add(uri)
                    val ext = shareable.extension.lowercase()
                    val guessed = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                    if (!guessed.isNullOrBlank()) resolvedMimes.add(guessed)
                }

                if (uris.isEmpty()) {
                    mainHandler.post { result.error("FILE_NOT_FOUND", "分享文件不存在", null) }
                    return@execute
                }

                val effectiveMime = when {
                    !mimeType.isNullOrBlank() -> mimeType
                    resolvedMimes.size == 1 -> resolvedMimes.first()
                    resolvedMimes.isNotEmpty() && resolvedMimes.all { it.startsWith("image/") } -> "image/*"
                    else -> "*/*"
                }

                val intent = if (uris.size == 1) {
                    Intent(Intent.ACTION_SEND).apply {
                        type = effectiveMime
                        putExtra(Intent.EXTRA_STREAM, uris.first())
                        clipData = ClipData.newUri(appContext.contentResolver, "share", uris.first())
                    }
                } else {
                    Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                        type = effectiveMime
                        putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                        val clip = ClipData.newUri(appContext.contentResolver, "share", uris.first())
                        for (i in 1 until uris.size) {
                            clip.addItem(ClipData.Item(uris[i]))
                        }
                        clipData = clip
                    }
                }

                if (!text.isNullOrEmpty()) {
                    intent.putExtra(Intent.EXTRA_TEXT, text)
                }
                if (!subject.isNullOrEmpty()) {
                    intent.putExtra(Intent.EXTRA_SUBJECT, subject)
                }
                intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)

                val chooser = Intent.createChooser(intent, "转发到微信或外部应用").apply {
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }

                mainHandler.post {
                    try {
                        act.startActivity(chooser)
                        result.success(true)
                    } catch (e: Exception) {
                        Log.e(SHARE_TAG, "startActivity chooser failed", e)
                        result.error("SHARE_FAILED", e.message ?: "调起系统分享失败", null)
                    }
                }
            } catch (e: Exception) {
                Log.e(SHARE_TAG, "shareFiles failed", e)
                mainHandler.post {
                    result.error("SHARE_FAILED", e.message ?: "准备分享文件失败", null)
                }
            }
        }
    }

    private fun ensureInShareableDir(file: File): File {
        val canonical = file.canonicalPath
        val allowedRoots = listOfNotNull(
            appContext.cacheDir?.canonicalPath,
            appContext.filesDir?.canonicalPath,
            appContext.externalCacheDir?.canonicalPath,
            appContext.getExternalFilesDir(null)?.canonicalPath,
        )
        if (allowedRoots.any { canonical.startsWith(it) }) {
            return file
        }
        val outDir = File(appContext.cacheDir, "outgoing_share").apply { mkdirs() }
        val target = File(outDir, file.name)
        file.inputStream().use { input ->
            FileOutputStream(target).use { output -> input.copyTo(output) }
        }
        return target
    }

    /** 解析外部应用（如微信）传入的 Intent。 */
    fun handleIncomingIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action ?: return
        val isSend = action == Intent.ACTION_SEND || action == Intent.ACTION_SEND_MULTIPLE
        val isViewFile = action == Intent.ACTION_VIEW &&
            (intent.data?.scheme == "content" || intent.data?.scheme == "file")
        if (!isSend && !isViewFile) return

        val uris = mutableListOf<Uri>()
        when (action) {
            Intent.ACTION_SEND -> {
                val streamUri = getParcelableExtraCompat<Uri>(intent, Intent.EXTRA_STREAM)
                if (streamUri != null) uris.add(streamUri)
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val list = getParcelableArrayListExtraCompat<Uri>(intent, Intent.EXTRA_STREAM)
                if (list != null) uris.addAll(list)
            }
            Intent.ACTION_VIEW -> {
                intent.data?.let { uris.add(it) }
            }
        }

        val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim().orEmpty()
        val sharedSubject = intent.getStringExtra(Intent.EXTRA_SUBJECT)?.trim().orEmpty()
        if (uris.isEmpty() && sharedText.isEmpty()) return

        ioExecutor.execute {
            cleanupOldIncomingCache()
            val batchDir = File(
                File(appContext.cacheDir, "incoming_share"),
                System.currentTimeMillis().toString(),
            ).apply { mkdirs() }

            val copiedFiles = mutableListOf<Map<String, Any>>()
            for ((idx, uri) in uris.withIndex()) {
                val entry = copyIncomingUri(uri, batchDir, idx)
                if (entry != null) {
                    copiedFiles.add(entry)
                }
            }

            if (copiedFiles.isEmpty() && sharedText.isEmpty()) return@execute

            val payload = hashMapOf<String, Any?>(
                "files" to copiedFiles,
                "text" to sharedText,
                "subject" to sharedSubject,
            )
            deliverIncoming(payload)
        }
    }

    private fun deliverIncoming(payload: Map<String, Any?>) {
        mainHandler.post {
            val ch = channel
            if (flutterReady && ch != null) {
                ch.invokeMethod("onSharedIncoming", payload)
            } else {
                pendingIncoming = payload
            }
        }
    }

    private fun copyIncomingUri(uri: Uri, targetDir: File, index: Int): Map<String, Any>? {
        return try {
            var displayName = queryDisplayName(uri)
            val contentMime = appContext.contentResolver.getType(uri)
            var mimeType = guessMimeFromName(displayName)
                ?: contentMime
                ?: "application/octet-stream"

            if (displayName.isBlank()) {
                val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mimeType) ?: "bin"
                displayName = "shared_${index + 1}.$ext"
            }
            var safeName = sanitizeFileName(displayName)
            var outFile = File(targetDir, safeName)
            if (outFile.exists()) {
                outFile = File(targetDir, "${index + 1}_$safeName")
            }

            val input = appContext.contentResolver.openInputStream(uri) ?: return null
            input.use { src ->
                FileOutputStream(outFile).use { dst ->
                    src.copyTo(dst)
                }
            }

            // 微信在 Android 上也可能将 Office 文档（docx/xlsx/pptx）或无后缀文件识别成 .zip/.bin；
            // 按文件头魔数与 ZIP 中央目录（ZipFile）自动还原真实扩展名与 MIME。
            val lowerExt = outFile.extension.lowercase()
            if (lowerExt.isEmpty() || lowerExt == "zip" || lowerExt == "bin" || lowerExt == "dat") {
                val detected = detectFileFormat(outFile)
                if (detected != null && detected.first != lowerExt) {
                    val stem = safeName.substringBeforeLast('.', safeName).ifBlank { "shared_${index + 1}" }
                    val fixedName = if (stem.lowercase().endsWith(".${detected.first}")) {
                        stem
                    } else {
                        "$stem.${detected.first}"
                    }
                    var fixedFile = File(targetDir, fixedName)
                    if (fixedFile.exists()) {
                        fixedFile = File(targetDir, "${index + 1}_$fixedName")
                    }
                    if (outFile.renameTo(fixedFile)) {
                        outFile = fixedFile
                        safeName = fixedName
                        mimeType = detected.second
                    }
                }
            } else {
                guessMimeFromName(safeName)?.let { mimeType = it }
            }

            mapOf(
                "path" to outFile.absolutePath,
                "name" to safeName,
                "mimeType" to mimeType,
                "size" to outFile.length(),
            )
        } catch (e: Exception) {
            Log.e(SHARE_TAG, "copyIncomingUri failed: $uri", e)
            null
        }
    }

    private fun detectFileFormat(file: File): Pair<String, String>? {
        return try {
            val buf = ByteArray(minOf(file.length(), 65536L).toInt())
            if (buf.size < 4) return null
            file.inputStream().use { input ->
                var offset = 0
                while (offset < buf.size) {
                    val n = input.read(buf, offset, buf.size - offset)
                    if (n <= 0) break
                    offset += n
                }
            }
            val b0 = buf[0].toInt() and 0xFF
            val b1 = buf[1].toInt() and 0xFF
            val b2 = buf[2].toInt() and 0xFF
            val b3 = buf[3].toInt() and 0xFF
            when {
                b0 == 0x25 && b1 == 0x50 && b2 == 0x44 && b3 == 0x46 ->
                    "pdf" to "application/pdf"
                b0 == 0x89 && b1 == 0x50 && b2 == 0x4E && b3 == 0x47 ->
                    "png" to "image/png"
                b0 == 0xFF && b1 == 0xD8 && b2 == 0xFF ->
                    "jpg" to "image/jpeg"
                b0 == 0x47 && b1 == 0x49 && b2 == 0x46 && b3 == 0x38 ->
                    "gif" to "image/gif"
                buf.size >= 12 &&
                    b0 == 0x52 && b1 == 0x49 && b2 == 0x46 && b3 == 0x46 &&
                    (buf[8].toInt() and 0xFF) == 0x57 && (buf[9].toInt() and 0xFF) == 0x45 &&
                    (buf[10].toInt() and 0xFF) == 0x42 && (buf[11].toInt() and 0xFF) == 0x50 ->
                    "webp" to "image/webp"
                b0 == 0x50 && b1 == 0x4B && b2 == 0x03 && b3 == 0x04 -> {
                    try {
                        java.util.zip.ZipFile(file).use { zf ->
                            var hasWord = false
                            var hasExcel = false
                            var hasPpt = false
                            val entries = zf.entries()
                            while (entries.hasMoreElements()) {
                                val name = entries.nextElement().name
                                when {
                                    name.startsWith("word/") -> hasWord = true
                                    name.startsWith("xl/") -> hasExcel = true
                                    name.startsWith("ppt/") -> hasPpt = true
                                }
                                if (hasWord || hasExcel || hasPpt) break
                            }
                            when {
                                hasWord -> "docx" to "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                                hasExcel -> "xlsx" to "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                                hasPpt -> "pptx" to "application/vnd.openxmlformats-officedocument.presentationml.presentation"
                                else -> "zip" to "application/zip"
                            }
                        }
                    } catch (_: Exception) {
                        "zip" to "application/zip"
                    }
                }
                else -> null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun queryDisplayName(uri: Uri): String {
        if (uri.scheme == "file") {
            return File(uri.path ?: "").name
        }
        try {
            appContext.contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val col = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (col >= 0) {
                        val name = cursor.getString(col)?.trim().orEmpty()
                        if (name.isNotEmpty()) return name
                    }
                }
            }
        } catch (_: Exception) {
        }
        return uri.lastPathSegment?.substringAfterLast('/')?.trim().orEmpty()
    }

    private fun guessMimeFromName(name: String): String? {
        val ext = name.substringAfterLast('.', "").lowercase()
        if (ext.isEmpty()) return null
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
    }

    private fun sanitizeFileName(raw: String): String {
        val cleaned = raw.replace(Regex("[\\\\/:*?\"<>|\\r\\n]"), "_").trim()
        return if (cleaned.isEmpty()) "shared_file" else cleaned
    }

    private fun cleanupOldIncomingCache() {
        try {
            val root = File(appContext.cacheDir, "incoming_share")
            if (!root.exists()) return
            val cutoff = System.currentTimeMillis() - 24L * 60 * 60 * 1000
            root.listFiles()?.forEach { child ->
                if (child.lastModified() < cutoff) {
                    child.deleteRecursively()
                }
            }
        } catch (_: Exception) {
        }
    }

    @Suppress("DEPRECATION")
    private inline fun <reified T : Parcelable> getParcelableExtraCompat(intent: Intent, key: String): T? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(key, T::class.java)
        } else {
            intent.getParcelableExtra(key) as? T
        }
    }

    @Suppress("DEPRECATION")
    private inline fun <reified T : Parcelable> getParcelableArrayListExtraCompat(
        intent: Intent,
        key: String,
    ): ArrayList<T>? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableArrayListExtra(key, T::class.java)
        } else {
            intent.getParcelableArrayListExtra(key)
        }
    }
}
