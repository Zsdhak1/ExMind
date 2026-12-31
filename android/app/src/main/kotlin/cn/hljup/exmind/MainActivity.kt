package cn.hljup.exmind

import android.app.Activity
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "exmind/android_platform"
        private const val REQ_PICK_FILES = 48101
        private const val REQ_SAVE_FILE = 48102
        private const val MAX_SHARED_FILE_BYTES = 25L * 1024L * 1024L
        private const val MAX_SHARED_FILES_PER_BATCH = 20
    }

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var platformChannel: MethodChannel? = null
    private var pendingOAuthCallbackUri: String? = null
    private val pendingSharedPayloads = mutableListOf<Map<String, Any>>()
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingPickSubdir: String = "attachments"
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSaveSourcePath: String? = null

    override fun onDestroy() {
        ioExecutor.shutdown()
        super.onDestroy()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        // 消费 exmind://auth 回调后清除 intent.data，避免 Flutter 默认深链路由向 MaterialApp 推入未知路由
        if (handleIncomingOAuthIntent(intent)) {
            intent?.data = null
        } else if (handleIncomingShareIntent(intent)) {
            intent?.action = Intent.ACTION_MAIN
        }
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        if (handleIncomingOAuthIntent(intent)) {
            setIntent(Intent(intent).apply { data = null })
            return
        }
        if (handleIncomingShareIntent(intent)) {
            setIntent(Intent(intent).apply { action = Intent.ACTION_MAIN })
            return
        }
        super.onNewIntent(intent)
        setIntent(intent)
    }

    private fun handleIncomingShareIntent(intent: Intent?): Boolean {
        val action = intent?.action ?: return false
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) {
            return false
        }
        val mimeType = intent.type.orEmpty()
        val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim().orEmpty()
        val sharedSubject = intent.getStringExtra(Intent.EXTRA_SUBJECT)?.trim().orEmpty()

        val uris = mutableListOf<Uri>()
        if (action == Intent.ACTION_SEND) {
            @Suppress("DEPRECATION")
            val singleUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (singleUri != null) {
                uris.add(singleUri)
            }
        } else {
            @Suppress("DEPRECATION")
            val multiUris = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
            }
            if (multiUris != null) {
                uris.addAll(multiUris.take(MAX_SHARED_FILES_PER_BATCH))
            }
        }

        if (sharedText.isEmpty() && sharedSubject.isEmpty() && uris.isEmpty()) {
            return false
        }

        if (uris.isEmpty()) {
            dispatchSharedPayload(
                mapOf(
                    "text" to sharedText,
                    "subject" to sharedSubject,
                    "mimeType" to mimeType,
                    "files" to emptyList<Map<String, Any>>(),
                ),
            )
            return true
        }

        if (ioExecutor.isShutdown) return true
        val targetDir = File(filesDir, "inbox_shares")
        ioExecutor.execute {
            targetDir.mkdirs()
            val copiedFiles = mutableListOf<Map<String, Any>>()
            for (uri in uris) {
                copyUriToPrivateFile(
                    uri,
                    targetDir,
                    maxBytes = MAX_SHARED_FILE_BYTES,
                )?.let { copiedFiles.add(it) }
            }
            if (sharedText.isEmpty() && sharedSubject.isEmpty() && copiedFiles.isEmpty()) {
                return@execute
            }
            val payload = mapOf<String, Any>(
                "text" to sharedText,
                "subject" to sharedSubject,
                "mimeType" to mimeType,
                "files" to copiedFiles,
            )
            runOnUiThread {
                if (!isDestroyed && !isFinishing) {
                    dispatchSharedPayload(payload)
                }
            }
        }
        return true
    }

    private fun dispatchSharedPayload(payload: Map<String, Any>) {
        val channel = platformChannel
        if (channel != null) {
            channel.invokeMethod("onSharedPayload", payload)
        } else {
            synchronized(pendingSharedPayloads) {
                pendingSharedPayloads.add(payload)
            }
        }
    }

    private fun handleIncomingOAuthIntent(intent: Intent?): Boolean {
        if (intent?.action != Intent.ACTION_VIEW) return false
        val uri = intent.data ?: return false
        if (uri.scheme != "exmind" || uri.host != "auth") return false
        val uriStr = uri.toString()
        pendingOAuthCallbackUri = uriStr
        platformChannel?.invokeMethod("onOAuthCallbackUri", uriStr)
        return true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        platformChannel = channel
        channel
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumePendingOAuthCallbackUri" -> {
                        val pending = pendingOAuthCallbackUri
                        pendingOAuthCallbackUri = null
                        result.success(pending)
                    }

                    "consumePendingSharedPayloads" -> {
                        val snapshot = synchronized(pendingSharedPayloads) {
                            val copy = pendingSharedPayloads.toList()
                            pendingSharedPayloads.clear()
                            copy
                        }
                        result.success(snapshot)
                    }

                    "openExternalUrl" -> {
                        val url = call.argument<String>("url")?.trim().orEmpty()
                        if (url.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val parsed = Uri.parse(url)
                        val scheme = parsed.scheme?.lowercase()
                        if ((scheme != "http" && scheme != "https") || parsed.host.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, parsed).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    "pickFiles" -> {
                        if (pendingPickResult != null) {
                            result.success(emptyList<Map<String, String>>())
                            return@setMethodCallHandler
                        }
                        val mimeTypes = call.argument<List<String>>("mimeTypes")
                            ?.filter { it.isNotBlank() }
                            .orEmpty()
                        val allowMultiple = call.argument<Boolean>("allowMultiple") ?: true
                        pendingPickSubdir = call.argument<String>("targetSubdir")
                            ?.replace(Regex("[^a-zA-Z0-9_-]"), "_")
                            ?.ifBlank { "attachments" }
                            ?: "attachments"
                        pendingPickResult = result

                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = if (mimeTypes.size == 1) mimeTypes.first() else "*/*"
                            if (mimeTypes.size > 1) {
                                putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
                            }
                            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, allowMultiple)
                        }
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, REQ_PICK_FILES)
                        } catch (_: Exception) {
                            pendingPickResult = null
                            result.success(emptyList<Map<String, String>>())
                        }
                    }

                    "saveFile" -> {
                        if (pendingSaveResult != null) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        val suggestedName = call.argument<String>("suggestedName") ?: "ExMind导出"
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val sourcePath = call.argument<String>("sourcePath").orEmpty()
                        if (sourcePath.isEmpty() || !File(sourcePath).exists()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        pendingSaveSourcePath = sourcePath
                        pendingSaveResult = result
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = mimeType
                            putExtra(Intent.EXTRA_TITLE, suggestedName)
                        }
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, REQ_SAVE_FILE)
                        } catch (_: Exception) {
                            pendingSaveResult = null
                            pendingSaveSourcePath = null
                            result.success(null)
                        }
                    }

                    "openLocalFile" -> {
                        val path = call.argument<String>("path")?.trim().orEmpty()
                        val mime = call.argument<String>("mimeType")?.ifBlank { "*/*" } ?: "*/*"
                        val file = File(path)
                        if (path.isEmpty() || !file.exists()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = FileProvider.getUriForFile(
                                this,
                                "${applicationContext.packageName}.fileprovider",
                                file,
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, mime)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(Intent.createChooser(intent, "打开文件"))
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    "getSupportedAbis" -> {
                        result.success(Build.SUPPORTED_ABIS.toList())
                    }

                    "readRichClipboard" -> {
                        try {
                            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                            val clip = cm?.primaryClip
                            if (clip == null || clip.itemCount == 0) {
                                result.success(emptyMap<String, String?>())
                                return@setMethodCallHandler
                            }
                            val item = clip.getItemAt(0)
                            val plain = item?.coerceToText(this)?.toString()
                            val html = item?.htmlText
                            val map = mutableMapOf<String, String?>()
                            if (!plain.isNullOrEmpty()) map["plainText"] = plain
                            if (!html.isNullOrEmpty()) map["html"] = html
                            result.success(map)
                        } catch (_: Exception) {
                            result.success(emptyMap<String, String?>())
                        }
                    }

                    "installApk" -> {
                        val path = call.argument<String>("path")?.trim().orEmpty()
                        val apk = File(path)
                        if (path.isEmpty() || !apk.exists()) {
                            result.success(
                                mapOf("launched" to false, "message" to "找不到已下载的 APK 安装包"),
                            )
                            return@setMethodCallHandler
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !packageManager.canRequestPackageInstalls()
                        ) {
                            try {
                                val settingsIntent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName"),
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(settingsIntent)
                            } catch (_: Exception) {}
                            result.success(
                                mapOf(
                                    "launched" to false,
                                    "message" to "请先在系统设置中允许 ExMind 安装未知来源应用，授权后再次点击安装",
                                ),
                            )
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = FileProvider.getUriForFile(
                                this,
                                "${applicationContext.packageName}.fileprovider",
                                apk,
                            )
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(installIntent)
                            result.success(
                                mapOf("launched" to true, "message" to "已调起系统安装器"),
                            )
                        } catch (e: Exception) {
                            result.success(
                                mapOf(
                                    "launched" to false,
                                    "message" to "调起系统安装器失败：${e.message}",
                                ),
                            )
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Handled via Activity result for lightweight zero-dependency SAF integration")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)

        if (requestCode == REQ_PICK_FILES) {
            val cb = pendingPickResult ?: return
            pendingPickResult = null
            if (resultCode != Activity.RESULT_OK || data == null) {
                cb.success(emptyList<Map<String, String>>())
                return
            }
            val uris = mutableListOf<Uri>()
            val clip = data.clipData
            if (clip != null) {
                for (i in 0 until clip.itemCount) {
                    clip.getItemAt(i)?.uri?.let { uris.add(it) }
                }
            } else {
                data.data?.let { uris.add(it) }
            }
            val subdir = pendingPickSubdir
            val targetDir = File(filesDir, subdir)
            if (ioExecutor.isShutdown) {
                if (!isDestroyed && !isFinishing) cb.success(emptyList<Map<String, String>>())
                return
            }
            ioExecutor.execute {
                targetDir.mkdirs()
                val out = mutableListOf<Map<String, Any>>()
                for (uri in uris) {
                    copyUriToPrivateFile(uri, targetDir)?.let { out.add(it) }
                }
                runOnUiThread {
                    if (!isDestroyed && !isFinishing) cb.success(out)
                }
            }
            return
        }

        if (requestCode == REQ_SAVE_FILE) {
            val cb = pendingSaveResult ?: return
            val srcPath = pendingSaveSourcePath
            pendingSaveResult = null
            pendingSaveSourcePath = null
            val targetUri = data?.data
            if (resultCode != Activity.RESULT_OK || targetUri == null || srcPath == null) {
                cb.success(null)
                return
            }
            if (ioExecutor.isShutdown) {
                if (!isDestroyed && !isFinishing) cb.success(null)
                return
            }
            ioExecutor.execute {
                try {
                    val os = contentResolver.openOutputStream(targetUri)
                    if (os == null) {
                        runOnUiThread {
                            if (!isDestroyed && !isFinishing) cb.success(null)
                        }
                        return@execute
                    }
                    os.use { outStream ->
                        File(srcPath).inputStream().use { it.copyTo(outStream) }
                    }
                    val displayName = queryDisplayName(targetUri) ?: targetUri.toString()
                    runOnUiThread {
                        if (!isDestroyed && !isFinishing) cb.success(displayName)
                    }
                } catch (_: Exception) {
                    runOnUiThread {
                        if (!isDestroyed && !isFinishing) cb.success(null)
                    }
                }
            }
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) cursor.getString(0) else null
                }
        } catch (_: Exception) {
            null
        }
    }

    private fun queryFileSize(uri: Uri): Long? {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst() && !cursor.isNull(0)) cursor.getLong(0) else null
                }
        } catch (_: Exception) {
            null
        }
    }

    private fun copyUriToPrivateFile(
        uri: Uri,
        targetDir: File,
        maxBytes: Long? = null,
    ): Map<String, Any>? {
        return try {
            if (maxBytes != null) {
                val reportedSize = queryFileSize(uri)
                if (reportedSize != null && reportedSize > maxBytes) {
                    return null
                }
            }
            val rawName = queryDisplayName(uri)?.takeIf { it.isNotBlank() }
                ?: "file_${UUID.randomUUID().toString().substring(0, 8)}"
            val safeName = rawName.replace(Regex("[\\\\/:*?\"<>|]"), "_")
            val uniquePrefix = UUID.randomUUID().toString().substring(0, 6)
            val destFile = File(targetDir, "${uniquePrefix}_$safeName")
            var totalWritten = 0L
            var exceeded = false
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(destFile).use { output ->
                    val buffer = ByteArray(16 * 1024)
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        totalWritten += read
                        if (maxBytes != null && totalWritten > maxBytes) {
                            exceeded = true
                            break
                        }
                        output.write(buffer, 0, read)
                    }
                }
            } ?: return null
            if (exceeded) {
                destFile.delete()
                return null
            }
            val mime = contentResolver.getType(uri).orEmpty()
            mapOf(
                "name" to rawName,
                "path" to destFile.absolutePath,
                "mimeType" to mime,
                "sizeBytes" to totalWritten,
            )
        } catch (_: Exception) {
            null
        }
    }
}
