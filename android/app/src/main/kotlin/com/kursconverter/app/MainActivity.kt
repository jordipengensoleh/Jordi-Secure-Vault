package com.kursconverter.app

import android.app.Activity
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.graphics.pdf.PdfRenderer
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedOutputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val MEDIA_EXPORT_CHANNEL = "com.kursconverter.app/media_export"
        private const val APP_HIDER_CHANNEL = "com.kursconverter.app/app_hider"
        private const val SCREEN_AWAKE_CHANNEL = "com.kursconverter.app/screen_awake"
        private const val FILE_VAULT_CHANNEL = "com.kursconverter.app/file_vault"
        private const val STREAM_BUFFER_SIZE = 64 * 1024
        private const val RESTORED_SUBDIR = "Restored"
        private const val APP_ICON_SIZE_PX = 96
        private const val REQ_PICK_DOCUMENTS = 4101
        private const val REQ_PICK_FOLDER = 4102
        private const val MAX_FOLDER_DEPTH = 16
    }

    private data class ExportSession(
        val outputStream: OutputStream,
        val uri: Uri?,
        val file: File?,
        val mimeType: String,
    )

    private val sessions = ConcurrentHashMap<String, ExportSession>()
    private val fileExportSessions = ConcurrentHashMap<String, ExportSession>()
    private val ioExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingDocumentPickResult: MethodChannel.Result? = null
    private var pendingFolderPickResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Block screenshots, screen recordings, and blank Recent Apps thumbnail.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MEDIA_EXPORT_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "beginExport" -> handleBeginExport(call, result)
                "writeExportChunk" -> handleWriteExportChunk(call, result)
                "finishExport" -> handleFinishExport(call, result)
                "abortExport" -> handleAbortExport(call, result)
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            APP_HIDER_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getHiderCapabilities" -> handleGetHiderCapabilities(result)
                "getInstalledApps" -> handleGetInstalledApps(call, result)
                "setAppHidden" -> handleSetAppHidden(call, result)
                "launchApp" -> handleLaunchApp(call, result)
                "openAppSettings" -> handleOpenAppSettings(call, result)
                "openOemHiddenAppsSettings" -> handleOpenOemHiddenAppsSettings(result)
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SCREEN_AWAKE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setKeepScreenOn" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    mainHandler.post {
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(enabled)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            FILE_VAULT_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickDocuments" -> handlePickDocuments(result)
                "pickFolder" -> handlePickFolder(result)
                "copyContentUriToTemp" -> handleCopyContentUriToTemp(call, result)
                "deleteDocumentUri" -> handleDeleteDocumentUri(call, result)
                "beginFileExport" -> handleBeginFileExport(call, result)
                "writeFileExportChunk" -> handleWriteFileExportChunk(call, result)
                "finishFileExport" -> handleFinishFileExport(call, result)
                "abortFileExport" -> handleAbortFileExport(call, result)
                "getPdfPageCount" -> handleGetPdfPageCount(call, result)
                "renderPdfPage" -> handleRenderPdfPage(call, result)
                else -> result.notImplemented()
            }
        }
    }

    // -------------------------------------------------------------------------
    // Documents & Private Folders SAF Channel + Native PdfRenderer
    // -------------------------------------------------------------------------

    @Suppress("DEPRECATION")
    private fun handlePickDocuments(result: MethodChannel.Result) {
        if (pendingDocumentPickResult != null) {
            result.error("PICKER_BUSY", "Document picker is already open.", null)
            return
        }
        pendingDocumentPickResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                )
            }
            startActivityForResult(intent, REQ_PICK_DOCUMENTS)
        } catch (e: Exception) {
            pendingDocumentPickResult = null
            result.error("OPEN_PICKER_FAILED", e.message ?: "Could not open document picker.", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun handlePickFolder(result: MethodChannel.Result) {
        if (pendingFolderPickResult != null) {
            result.error("PICKER_BUSY", "Folder picker is already open.", null)
            return
        }
        pendingFolderPickResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                )
            }
            startActivityForResult(intent, REQ_PICK_FOLDER)
        } catch (e: Exception) {
            pendingFolderPickResult = null
            result.error("OPEN_FOLDER_PICKER_FAILED", e.message ?: "Could not open folder picker.", null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_PICK_DOCUMENTS) {
            val callback = pendingDocumentPickResult
            pendingDocumentPickResult = null
            if (callback == null) return

            if (resultCode != Activity.RESULT_OK || data == null) {
                callback.success(emptyList<Map<String, Any?>>())
                return
            }

            val uris = ArrayList<Uri>()
            val clipData = data.clipData
            if (clipData != null) {
                for (i in 0 until clipData.itemCount) {
                    clipData.getItemAt(i)?.uri?.let { uris.add(it) }
                }
            } else {
                data.data?.let { uris.add(it) }
            }

            ioExecutor.execute {
                val results = ArrayList<Map<String, Any?>>()
                for (uri in uris) {
                    runCatching {
                        val meta = queryUriMetadata(uri)
                        val staged = copyUriToStageFile(uri)
                        results.add(
                            mapOf(
                                "uri" to uri.toString(),
                                "displayName" to meta.first,
                                "mimeType" to meta.second,
                                "sizeBytes" to (if (meta.third > 0) meta.third else staged.second),
                                "tempPath" to staged.first.absolutePath,
                            ),
                        )
                    }
                }
                postSuccess(callback, results)
            }
            return
        }

        if (requestCode == REQ_PICK_FOLDER) {
            val callback = pendingFolderPickResult
            pendingFolderPickResult = null
            if (callback == null) return

            val treeUri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (treeUri == null) {
                callback.success(null)
                return
            }

            ioExecutor.execute {
                try {
                    val rootDocId = DocumentsContract.getTreeDocumentId(treeUri)
                    val rootDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, rootDocId)
                    val rootMeta = queryUriMetadata(rootDocUri)
                    val folderName = rootMeta.first.ifBlank {
                        rootDocId.substringAfterLast('/').substringAfterLast(':').ifBlank { "Folder" }
                    }
                    val collected = ArrayList<Map<String, Any?>>()
                    val visited = HashSet<String>()
                    walkDocumentTree(treeUri, rootDocId, "", 0, visited, collected)

                    postSuccess(
                        callback,
                        mapOf(
                            "folderName" to folderName,
                            "treeUri" to rootDocUri.toString(),
                            "files" to collected,
                        ),
                    )
                } catch (e: Exception) {
                    postError(callback, "WALK_FOLDER_FAILED", e.message ?: "Failed to read selected folder.")
                }
            }
            return
        }

        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun walkDocumentTree(
        treeUri: Uri,
        parentDocId: String,
        prefixPath: String,
        depth: Int,
        visited: MutableSet<String>,
        out: MutableList<Map<String, Any?>>,
    ) {
        if (depth > MAX_FOLDER_DEPTH || !visited.add(parentDocId)) return

        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
        )

        contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            val idIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
            val nameIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
            val mimeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
            val sizeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)

            while (cursor.moveToNext()) {
                val docId = if (idIdx >= 0) cursor.getString(idIdx) else null
                if (docId.isNullOrEmpty()) continue
                val name = (if (nameIdx >= 0) cursor.getString(nameIdx) else null)
                    ?.trim()
                    ?.ifEmpty { "file" } ?: "file"
                val mime = (if (mimeIdx >= 0) cursor.getString(mimeIdx) else null)
                    ?: "application/octet-stream"
                val size = if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) cursor.getLong(sizeIdx) else 0L
                val relPath = if (prefixPath.isEmpty()) name else "$prefixPath/$name"

                if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                    walkDocumentTree(treeUri, docId, relPath, depth + 1, visited, out)
                } else {
                    val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                    out.add(
                        mapOf(
                            "uri" to docUri.toString(),
                            "displayName" to name,
                            "relativePath" to relPath,
                            "mimeType" to mime,
                            "sizeBytes" to size,
                        ),
                    )
                }
            }
        }
    }

    private fun queryUriMetadata(uri: Uri): Triple<String, String, Long> {
        var displayName = ""
        var sizeBytes = 0L
        runCatching {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                        displayName = cursor.getString(nameIdx) ?: ""
                    }
                    if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                        sizeBytes = cursor.getLong(sizeIdx)
                    }
                }
            }
        }
        val mime = runCatching { contentResolver.getType(uri) }.getOrNull()
            ?: "application/octet-stream"
        if (displayName.isBlank()) {
            displayName = uri.lastPathSegment?.substringAfterLast('/')?.substringAfterLast(':')
                ?.ifBlank { "file_${System.currentTimeMillis()}" }
                ?: "file_${System.currentTimeMillis()}"
        }
        return Triple(displayName, mime, sizeBytes)
    }

    private fun copyUriToStageFile(uri: Uri): Pair<File, Long> {
        val stageDir = File(cacheDir, "saf_stage")
        if (!stageDir.exists()) {
            stageDir.mkdirs()
        }
        val destFile = File(stageDir, "${UUID.randomUUID()}.bin")
        var total = 0L
        val input = contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("Cannot open input stream for $uri")
        input.use { inStream ->
            BufferedOutputStream(FileOutputStream(destFile), STREAM_BUFFER_SIZE).use { outStream ->
                val buf = ByteArray(STREAM_BUFFER_SIZE)
                while (true) {
                    val read = inStream.read(buf)
                    if (read <= 0) break
                    outStream.write(buf, 0, read)
                    total += read
                }
                outStream.flush()
            }
        }
        return Pair(destFile, total)
    }

    private fun handleCopyContentUriToTemp(call: MethodCall, result: MethodChannel.Result) {
        val uriStr = call.argument<String>("uri")?.trim()
        if (uriStr.isNullOrEmpty()) {
            result.error("INVALID_ARGS", "copyContentUriToTemp requires uri.", null)
            return
        }
        ioExecutor.execute {
            try {
                val pair = copyUriToStageFile(Uri.parse(uriStr))
                postSuccess(
                    result,
                    mapOf(
                        "tempPath" to pair.first.absolutePath,
                        "sizeBytes" to pair.second,
                    ),
                )
            } catch (e: Exception) {
                postError(result, "STAGE_FAILED", e.message ?: "Failed to read file URI.")
            }
        }
    }

    private fun handleDeleteDocumentUri(call: MethodCall, result: MethodChannel.Result) {
        val uriStr = call.argument<String>("uri")?.trim()
        if (uriStr.isNullOrEmpty()) {
            result.success(false)
            return
        }
        ioExecutor.execute {
            val deleted = runCatching {
                DocumentsContract.deleteDocument(contentResolver, Uri.parse(uriStr))
            }.getOrDefault(false)
            postSuccess(result, deleted)
        }
    }

    private fun handleBeginFileExport(call: MethodCall, result: MethodChannel.Result) {
        val rawDisplayName = call.argument<String>("displayName")?.trim()
        val mimeType = call.argument<String>("mimeType")?.trim() ?: "application/octet-stream"
        val rawSubFolder = call.argument<String>("subFolder")?.trim() ?: ""

        if (rawDisplayName.isNullOrEmpty()) {
            result.error("INVALID_ARGS", "beginFileExport requires displayName.", null)
            return
        }

        val safeName = sanitizeFileName(rawDisplayName)
        val safeSub = rawSubFolder
            .split('/', '\\')
            .map { sanitizeFileName(it) }
            .filter { it.isNotEmpty() && it != "." && it != ".." }
            .joinToString("/")

        ioExecutor.execute {
            try {
                val sessionId = UUID.randomUUID().toString()
                val session = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val relPath = if (safeSub.isEmpty()) {
                        "${Environment.DIRECTORY_DOCUMENTS}/$RESTORED_SUBDIR"
                    } else {
                        "${Environment.DIRECTORY_DOCUMENTS}/$RESTORED_SUBDIR/$safeSub"
                    }
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, safeName)
                        put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                        put(MediaStore.MediaColumns.RELATIVE_PATH, relPath)
                        put(MediaStore.MediaColumns.IS_PENDING, 1)
                    }
                    val collection = MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                    val uri = contentResolver.insert(collection, values)
                        ?: throw IllegalStateException("MediaStore.Files insert returned null")
                    val rawStream = contentResolver.openOutputStream(uri, "w")
                        ?: throw IllegalStateException("Unable to open OutputStream for $uri")
                    ExportSession(
                        outputStream = BufferedOutputStream(rawStream, STREAM_BUFFER_SIZE),
                        uri = uri,
                        file = null,
                        mimeType = mimeType,
                    )
                } else {
                    @Suppress("DEPRECATION")
                    val docsDir = Environment.getExternalStoragePublicDirectory(
                        Environment.DIRECTORY_DOCUMENTS,
                    )
                    val targetDir = if (safeSub.isEmpty()) {
                        File(docsDir, RESTORED_SUBDIR)
                    } else {
                        File(File(docsDir, RESTORED_SUBDIR), safeSub)
                    }
                    if (!targetDir.exists() && !targetDir.mkdirs()) {
                        throw IllegalStateException("Failed to create ${targetDir.absolutePath}")
                    }
                    val targetFile = uniqueTargetFile(targetDir, safeName)
                    ExportSession(
                        outputStream = BufferedOutputStream(FileOutputStream(targetFile), STREAM_BUFFER_SIZE),
                        uri = null,
                        file = targetFile,
                        mimeType = mimeType,
                    )
                }
                fileExportSessions[sessionId] = session
                postSuccess(result, sessionId)
            } catch (e: Exception) {
                postError(result, "BEGIN_FILE_EXPORT_FAILED", e.message ?: "Failed to begin file export.")
            }
        }
    }

    private fun handleWriteFileExportChunk(call: MethodCall, result: MethodChannel.Result) {
        val sessionId = call.argument<String>("sessionId")
        val bytes = call.argument<ByteArray>("bytes")
        if (sessionId.isNullOrEmpty() || bytes == null) {
            result.error("INVALID_ARGS", "writeFileExportChunk requires sessionId and bytes.", null)
            return
        }
        ioExecutor.execute {
            val session = fileExportSessions[sessionId]
            if (session == null) {
                postError(result, "INVALID_SESSION", "Unknown file export session: $sessionId")
                return@execute
            }
            try {
                if (bytes.isNotEmpty()) {
                    session.outputStream.write(bytes)
                }
                postSuccess(result, true)
            } catch (e: Exception) {
                postError(result, "WRITE_FILE_CHUNK_FAILED", e.message ?: "Failed to write chunk.")
            }
        }
    }

    private fun handleFinishFileExport(call: MethodCall, result: MethodChannel.Result) {
        val sessionId = call.argument<String>("sessionId")
        if (sessionId.isNullOrEmpty()) {
            result.error("INVALID_ARGS", "finishFileExport requires sessionId.", null)
            return
        }
        ioExecutor.execute {
            val session = fileExportSessions.remove(sessionId)
            if (session == null) {
                postError(result, "INVALID_SESSION", "Unknown file export session: $sessionId")
                return@execute
            }
            try {
                session.outputStream.flush()
                session.outputStream.close()
                val location = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && session.uri != null) {
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.IS_PENDING, 0)
                    }
                    contentResolver.update(session.uri, values, null, null)
                    session.uri.toString()
                } else if (session.file != null) {
                    MediaScannerConnection.scanFile(
                        applicationContext,
                        arrayOf(session.file.absolutePath),
                        arrayOf(session.mimeType),
                        null,
                    )
                    session.file.absolutePath
                } else {
                    "Documents/Restored"
                }
                postSuccess(result, location)
            } catch (e: Exception) {
                cleanupSessionResources(session)
                postError(result, "FINISH_FILE_EXPORT_FAILED", e.message ?: "Failed to finalize export.")
            }
        }
    }

    private fun handleAbortFileExport(call: MethodCall, result: MethodChannel.Result) {
        val sessionId = call.argument<String>("sessionId")
        if (sessionId.isNullOrEmpty()) {
            result.success(true)
            return
        }
        ioExecutor.execute {
            fileExportSessions.remove(sessionId)?.let { cleanupSessionResources(it) }
            postSuccess(result, true)
        }
    }

    private fun handleGetPdfPageCount(call: MethodCall, result: MethodChannel.Result) {
        val pdfPath = call.argument<String>("pdfPath")?.trim()
        if (pdfPath.isNullOrEmpty()) {
            result.success(0)
            return
        }
        ioExecutor.execute {
            try {
                val file = File(pdfPath)
                if (!file.exists()) {
                    postSuccess(result, 0)
                    return@execute
                }
                ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                    PdfRenderer(pfd).use { renderer ->
                        postSuccess(result, renderer.pageCount)
                    }
                }
            } catch (e: Exception) {
                postError(result, "PDF_OPEN_FAILED", e.message ?: "Unable to read PDF.")
            }
        }
    }

    private fun handleRenderPdfPage(call: MethodCall, result: MethodChannel.Result) {
        val pdfPath = call.argument<String>("pdfPath")?.trim()
        val pageIndex = call.argument<Int>("pageIndex") ?: 0
        val widthPx = (call.argument<Int>("widthPx") ?: 1200).coerceIn(320, 2000)

        if (pdfPath.isNullOrEmpty()) {
            result.success(null)
            return
        }

        ioExecutor.execute {
            try {
                val file = File(pdfPath)
                if (!file.exists()) {
                    postSuccess(result, null)
                    return@execute
                }
                ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                    PdfRenderer(pfd).use { renderer ->
                        if (pageIndex < 0 || pageIndex >= renderer.pageCount) {
                            postSuccess(result, null)
                            return@execute
                        }
                        renderer.openPage(pageIndex).use { page ->
                            val aspect = if (page.width > 0) page.height.toFloat() / page.width.toFloat() else 1.414f
                            val targetHeight = (widthPx * aspect).toInt().coerceIn(200, 3200)
                            val bitmap = Bitmap.createBitmap(widthPx, targetHeight, Bitmap.Config.ARGB_8888)
                            try {
                                bitmap.eraseColor(Color.WHITE)
                                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                val stream = ByteArrayOutputStream()
                                bitmap.compress(Bitmap.CompressFormat.PNG, 92, stream)
                                postSuccess(result, stream.toByteArray())
                            } finally {
                                bitmap.recycle()
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                postError(result, "PDF_RENDER_FAILED", e.message ?: "Unable to render PDF page.")
            }
        }
    }

    // -------------------------------------------------------------------------
    // Vault Hidden Apps Channel (DevicePolicyManager + PackageManager)
    // -------------------------------------------------------------------------

    private fun getDevicePolicyManager(): DevicePolicyManager? =
        getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager

    private fun getAdminComponent(): ComponentName =
        ComponentName(this, VaultDeviceAdminReceiver::class.java)

    private fun isDeviceOwnerActive(): Boolean {
        val dpm = getDevicePolicyManager() ?: return false
        return runCatching { dpm.isDeviceOwnerApp(packageName) }.getOrDefault(false)
    }

    private fun isAppHiddenAtSystem(pkg: String): Boolean {
        val dpm = getDevicePolicyManager() ?: return false
        if (!isDeviceOwnerActive()) return false
        return runCatching {
            dpm.isApplicationHidden(getAdminComponent(), pkg)
        }.getOrDefault(false)
    }

    private fun handleGetHiderCapabilities(result: MethodChannel.Result) {
        val capabilities = mapOf(
            "isDeviceOwner" to isDeviceOwnerActive(),
            "manufacturer" to (Build.MANUFACTURER ?: ""),
            "model" to (Build.MODEL ?: ""),
            "sdkInt" to Build.VERSION.SDK_INT,
            "adminComponent" to getAdminComponent().flattenToShortString(),
        )
        result.success(capabilities)
    }

    private fun handleGetInstalledApps(call: MethodCall, result: MethodChannel.Result) {
        val knownHiddenPackages = call.argument<List<String>>("knownHiddenPackages")
            ?.filter { it.isNotBlank() }
            ?.toSet()
            ?: emptySet()

        ioExecutor.execute {
            try {
                val pm = packageManager
                val selfPackage = packageName
                val deviceOwner = isDeviceOwnerActive()
                val collected = LinkedHashMap<String, Map<String, Any?>>()

                val launcherIntent = Intent(Intent.ACTION_MAIN, null).apply {
                    addCategory(Intent.CATEGORY_LAUNCHER)
                }
                val resolveInfos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    pm.queryIntentActivities(
                        launcherIntent,
                        PackageManager.ResolveInfoFlags.of(0),
                    )
                } else {
                    @Suppress("DEPRECATION")
                    pm.queryIntentActivities(launcherIntent, 0)
                }

                for (resolveInfo in resolveInfos) {
                    val activityInfo = resolveInfo.activityInfo ?: continue
                    val pkg = activityInfo.packageName ?: continue
                    if (pkg == selfPackage || collected.containsKey(pkg)) continue

                    val appInfo = activityInfo.applicationInfo
                    val label = runCatching { resolveInfo.loadLabel(pm)?.toString() }
                        .getOrNull()
                        ?.trim()
                        ?.ifEmpty { pkg }
                        ?: pkg
                    val iconBytes = runCatching {
                        drawableToPngBytes(resolveInfo.loadIcon(pm))
                    }.getOrNull()
                    val isSystemApp =
                        appInfo != null && (appInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0
                    val isSystemHidden = if (deviceOwner) isAppHiddenAtSystem(pkg) else false

                    collected[pkg] = mapOf(
                        "packageName" to pkg,
                        "appName" to label,
                        "iconBytes" to iconBytes,
                        "isSystemHidden" to isSystemHidden,
                        "isSystemApp" to isSystemApp,
                    )
                }

                // Also include known hidden packages that do not appear in LAUNCHER queries while hidden.
                for (pkg in knownHiddenPackages) {
                    if (pkg == selfPackage || collected.containsKey(pkg)) continue
                    val appInfo = runCatching {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            pm.getApplicationInfo(
                                pkg,
                                PackageManager.ApplicationInfoFlags.of(
                                    PackageManager.MATCH_UNINSTALLED_PACKAGES.toLong(),
                                ),
                            )
                        } else {
                            @Suppress("DEPRECATION")
                            pm.getApplicationInfo(pkg, PackageManager.MATCH_UNINSTALLED_PACKAGES)
                        }
                    }.getOrNull() ?: continue

                    val label = runCatching { pm.getApplicationLabel(appInfo).toString() }
                        .getOrNull()
                        ?.trim()
                        ?.ifEmpty { pkg }
                        ?: pkg
                    val iconBytes = runCatching {
                        drawableToPngBytes(pm.getApplicationIcon(appInfo))
                    }.getOrNull()
                    val isSystemApp = (appInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0
                    val isSystemHidden = if (deviceOwner) isAppHiddenAtSystem(pkg) else false

                    collected[pkg] = mapOf(
                        "packageName" to pkg,
                        "appName" to label,
                        "iconBytes" to iconBytes,
                        "isSystemHidden" to isSystemHidden,
                        "isSystemApp" to isSystemApp,
                    )
                }

                val sorted = collected.values.sortedBy {
                    (it["appName"] as? String ?: "").lowercase()
                }
                postSuccess(result, sorted)
            } catch (e: Exception) {
                postError(
                    result,
                    "LIST_APPS_FAILED",
                    e.message ?: "Failed to query installed applications.",
                )
            }
        }
    }

    private fun handleSetAppHidden(call: MethodCall, result: MethodChannel.Result) {
        val pkg = call.argument<String>("packageName")?.trim()
        val hidden = call.argument<Boolean>("hidden")

        if (pkg.isNullOrEmpty() || hidden == null) {
            result.error("INVALID_ARGS", "setAppHidden requires packageName and hidden.", null)
            return
        }
        if (pkg == packageName) {
            result.error("SELF_HIDE_FORBIDDEN", "Cannot hide the vault app itself.", null)
            return
        }

        ioExecutor.execute {
            val dpm = getDevicePolicyManager()
            if (dpm == null || !isDeviceOwnerActive()) {
                postSuccess(
                    result,
                    mapOf(
                        "success" to false,
                        "requiresDeviceOwner" to true,
                        "isSystemHidden" to false,
                    ),
                )
                return@execute
            }

            try {
                val changed = dpm.setApplicationHidden(getAdminComponent(), pkg, hidden)
                val actualHidden = isAppHiddenAtSystem(pkg)
                postSuccess(
                    result,
                    mapOf(
                        "success" to (changed || actualHidden == hidden),
                        "requiresDeviceOwner" to false,
                        "isSystemHidden" to actualHidden,
                    ),
                )
            } catch (e: Exception) {
                postError(
                    result,
                    "SET_HIDDEN_FAILED",
                    e.message ?: "Failed to change hidden state for $pkg.",
                )
            }
        }
    }

    private fun handleLaunchApp(call: MethodCall, result: MethodChannel.Result) {
        val pkg = call.argument<String>("packageName")?.trim()
        val autoUnhide = call.argument<Boolean>("autoUnhideIfNeeded") ?: true

        if (pkg.isNullOrEmpty()) {
            result.error("INVALID_ARGS", "launchApp requires packageName.", null)
            return
        }

        ioExecutor.execute {
            try {
                var wasUnhidden = false
                if (autoUnhide && isDeviceOwnerActive() && isAppHiddenAtSystem(pkg)) {
                    val dpm = getDevicePolicyManager()
                    if (dpm != null) {
                        dpm.setApplicationHidden(getAdminComponent(), pkg, false)
                        wasUnhidden = !isAppHiddenAtSystem(pkg)
                    }
                }

                val launchIntent = packageManager.getLaunchIntentForPackage(pkg)
                if (launchIntent == null) {
                    postSuccess(
                        result,
                        mapOf(
                            "launched" to false,
                            "wasUnhidden" to wasUnhidden,
                            "error" to "NO_LAUNCH_INTENT",
                        ),
                    )
                    return@execute
                }

                launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                mainHandler.post {
                    try {
                        startActivity(launchIntent)
                        result.success(
                            mapOf(
                                "launched" to true,
                                "wasUnhidden" to wasUnhidden,
                            ),
                        )
                    } catch (e: Exception) {
                        result.success(
                            mapOf(
                                "launched" to false,
                                "wasUnhidden" to wasUnhidden,
                                "error" to (e.message ?: "LAUNCH_FAILED"),
                            ),
                        )
                    }
                }
            } catch (e: Exception) {
                postError(result, "LAUNCH_APP_FAILED", e.message ?: "Failed to launch $pkg.")
            }
        }
    }

    private fun handleOpenAppSettings(call: MethodCall, result: MethodChannel.Result) {
        val pkg = call.argument<String>("packageName")?.trim()
        if (pkg.isNullOrEmpty()) {
            result.error("INVALID_ARGS", "openAppSettings requires packageName.", null)
            return
        }

        try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", pkg, null),
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun handleOpenOemHiddenAppsSettings(result: MethodChannel.Result) {
        val candidateIntents = listOf(
            // Xiaomi / Redmi / POCO (MIUI / HyperOS Security Center Hidden Apps)
            Intent().setClassName(
                "com.miui.securitycenter",
                "com.miui.applicationlock.HideAppSettingsActivity",
            ),
            Intent().setClassName(
                "com.miui.securitycenter",
                "com.miui.securityscan.MainActivity",
            ),
            // Samsung One UI Home Settings
            Intent().setClassName(
                "com.sec.android.app.launcher",
                "com.android.launcher3.settings.SettingsActivity",
            ),
            // OPPO / Realme / OnePlus (ColorOS / OxygenOS)
            Intent().setClassName(
                "com.oplus.safecenter",
                "com.oplus.safecenter.privacy.view.PrivacyMainActivity",
            ),
            Intent().setClassName(
                "com.coloros.safecenter",
                "com.coloros.safecenter.privacy.view.PrivacyMainActivity",
            ),
            // Vivo iManager
            Intent().setClassName(
                "com.iqoo.secure",
                "com.iqoo.secure.MainGuideActivity",
            ),
            // Standard Android Apps Settings fallback
            Intent(Settings.ACTION_MANAGE_ALL_APPLICATIONS_SETTINGS),
            Intent(Settings.ACTION_APPLICATION_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )

        for (candidate in candidateIntents) {
            candidate.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            val resolved = candidate.resolveActivity(packageManager)
            if (resolved != null) {
                val opened = runCatching {
                    startActivity(candidate)
                    true
                }.getOrDefault(false)
                if (opened) {
                    result.success(true)
                    return
                }
            }
        }
        result.success(false)
    }

    private fun drawableToPngBytes(drawable: Drawable): ByteArray {
        val bitmap = if (drawable is BitmapDrawable && drawable.bitmap != null) {
            Bitmap.createScaledBitmap(
                drawable.bitmap,
                APP_ICON_SIZE_PX,
                APP_ICON_SIZE_PX,
                true,
            )
        } else {
            Bitmap.createBitmap(
                APP_ICON_SIZE_PX,
                APP_ICON_SIZE_PX,
                Bitmap.Config.ARGB_8888,
            ).also { bmp ->
                val canvas = Canvas(bmp)
                drawable.setBounds(0, 0, canvas.width, canvas.height)
                drawable.draw(canvas)
            }
        }

        val stream = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 90, stream)
        return stream.toByteArray()
    }

    // -------------------------------------------------------------------------
    // Media Export Channel (Chunked Decrypted Stream -> MediaStore)
    // -------------------------------------------------------------------------

    private fun handleBeginExport(call: MethodCall, result: MethodChannel.Result) {
        val rawDisplayName = call.argument<String>("displayName")?.trim()
        val mimeType = call.argument<String>("mimeType")?.trim()
        val isVideo = call.argument<Boolean>("isVideo")

        if (rawDisplayName.isNullOrEmpty() || mimeType.isNullOrEmpty() || isVideo == null) {
            result.error(
                "INVALID_ARGS",
                "beginExport requires non-empty displayName, mimeType, and boolean isVideo.",
                null,
            )
            return
        }

        val safeDisplayName = sanitizeFileName(rawDisplayName)

        ioExecutor.execute {
            try {
                val sessionId = UUID.randomUUID().toString()
                val session = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    openMediaStoreSession(safeDisplayName, mimeType, isVideo)
                } else {
                    openLegacyFileSession(safeDisplayName, mimeType, isVideo)
                }
                sessions[sessionId] = session
                postSuccess(result, sessionId)
            } catch (e: Exception) {
                postError(result, "BEGIN_EXPORT_FAILED", e.message ?: "Failed to begin media export.")
            }
        }
    }

    private fun handleWriteExportChunk(call: MethodCall, result: MethodChannel.Result) {
        val sessionId = call.argument<String>("sessionId")
        val bytes = call.argument<ByteArray>("bytes")

        if (sessionId.isNullOrEmpty() || bytes == null) {
            result.error(
                "INVALID_ARGS",
                "writeExportChunk requires sessionId and bytes.",
                null,
            )
            return
        }

        ioExecutor.execute {
            val session = sessions[sessionId]
            if (session == null) {
                postError(result, "INVALID_SESSION", "Unknown or closed export session: $sessionId")
                return@execute
            }
            try {
                if (bytes.isNotEmpty()) {
                    session.outputStream.write(bytes)
                }
                postSuccess(result, true)
            } catch (e: Exception) {
                postError(result, "WRITE_CHUNK_FAILED", e.message ?: "Failed to write export chunk.")
            }
        }
    }

    private fun handleFinishExport(call: MethodCall, result: MethodChannel.Result) {
        val sessionId = call.argument<String>("sessionId")
        if (sessionId.isNullOrEmpty()) {
            result.error("INVALID_ARGS", "finishExport requires sessionId.", null)
            return
        }

        ioExecutor.execute {
            val session = sessions.remove(sessionId)
            if (session == null) {
                postError(result, "INVALID_SESSION", "Unknown or closed export session: $sessionId")
                return@execute
            }

            try {
                session.outputStream.flush()
                session.outputStream.close()

                val exportedLocation = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && session.uri != null) {
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.IS_PENDING, 0)
                    }
                    contentResolver.update(session.uri, values, null, null)
                    session.uri.toString()
                } else if (session.file != null) {
                    MediaScannerConnection.scanFile(
                        applicationContext,
                        arrayOf(session.file.absolutePath),
                        arrayOf(session.mimeType),
                        null,
                    )
                    session.file.absolutePath
                } else {
                    throw IllegalStateException("Export session has neither URI nor File target.")
                }

                postSuccess(result, exportedLocation)
            } catch (e: Exception) {
                cleanupSessionResources(session)
                postError(result, "FINISH_EXPORT_FAILED", e.message ?: "Failed to finalize media export.")
            }
        }
    }

    private fun handleAbortExport(call: MethodCall, result: MethodChannel.Result) {
        val sessionId = call.argument<String>("sessionId")
        if (sessionId.isNullOrEmpty()) {
            result.error("INVALID_ARGS", "abortExport requires sessionId.", null)
            return
        }

        ioExecutor.execute {
            val session = sessions.remove(sessionId)
            if (session != null) {
                cleanupSessionResources(session)
            }
            postSuccess(result, true)
        }
    }

    private fun openMediaStoreSession(
        displayName: String,
        mimeType: String,
        isVideo: Boolean,
    ): ExportSession {
        val collection = if (isVideo) {
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        } else {
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        }
        val relativePath = if (isVideo) {
            "${Environment.DIRECTORY_MOVIES}/$RESTORED_SUBDIR"
        } else {
            "${Environment.DIRECTORY_PICTURES}/$RESTORED_SUBDIR"
        }

        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
            put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }

        val uri = contentResolver.insert(collection, values)
            ?: throw IllegalStateException("MediaStore.insert returned null for $displayName")

        val rawStream = try {
            contentResolver.openOutputStream(uri, "w")
                ?: throw IllegalStateException("Unable to open OutputStream for $uri")
        } catch (e: Exception) {
            runCatching { contentResolver.delete(uri, null, null) }
            throw e
        }

        return ExportSession(
            outputStream = BufferedOutputStream(rawStream, STREAM_BUFFER_SIZE),
            uri = uri,
            file = null,
            mimeType = mimeType,
        )
    }

    @Suppress("DEPRECATION")
    private fun openLegacyFileSession(
        displayName: String,
        mimeType: String,
        isVideo: Boolean,
    ): ExportSession {
        val parentDir = Environment.getExternalStoragePublicDirectory(
            if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES,
        )
        val restoredDir = File(parentDir, RESTORED_SUBDIR)
        if (!restoredDir.exists() && !restoredDir.mkdirs()) {
            throw IllegalStateException("Failed to create export directory: ${restoredDir.absolutePath}")
        }

        val targetFile = uniqueTargetFile(restoredDir, displayName)
        val rawStream = FileOutputStream(targetFile)
        return ExportSession(
            outputStream = BufferedOutputStream(rawStream, STREAM_BUFFER_SIZE),
            uri = null,
            file = targetFile,
            mimeType = mimeType,
        )
    }

    private fun uniqueTargetFile(directory: File, displayName: String): File {
        var candidate = File(directory, displayName)
        if (!candidate.exists()) return candidate

        val dotIndex = displayName.lastIndexOf('.')
        val baseName = if (dotIndex > 0) displayName.substring(0, dotIndex) else displayName
        val extension = if (dotIndex > 0) displayName.substring(dotIndex) else ""

        var counter = 1
        while (candidate.exists()) {
            candidate = File(directory, "$baseName ($counter)$extension")
            counter++
        }
        return candidate
    }

    private fun sanitizeFileName(rawName: String): String {
        val leaf = rawName.substringAfterLast('/').substringAfterLast('\\')
        val cleaned = leaf.replace(Regex("[\\x00-\\x1F\\\\/:*?\"<>|]"), "_").trim('.')
        return if (cleaned.isEmpty()) "restored_${System.currentTimeMillis()}" else cleaned
    }

    private fun cleanupSessionResources(session: ExportSession) {
        runCatching { session.outputStream.close() }
        if (session.uri != null) {
            runCatching { contentResolver.delete(session.uri, null, null) }
        }
        if (session.file != null && session.file.exists()) {
            runCatching { session.file.delete() }
        }
    }

    private fun postSuccess(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun postError(result: MethodChannel.Result, code: String, message: String) {
        mainHandler.post { result.error(code, message, null) }
    }

    override fun onDestroy() {
        val danglingSessions = sessions.values.toList() + fileExportSessions.values.toList()
        sessions.clear()
        fileExportSessions.clear()
        ioExecutor.execute {
            danglingSessions.forEach { cleanupSessionResources(it) }
            runCatching { File(cacheDir, "saf_stage").deleteRecursively() }
        }
        ioExecutor.shutdown()
        super.onDestroy()
    }
}
