package com.starfolio.album

import android.app.Activity
import android.content.ClipData
import android.content.ComponentName
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.BaseColumns
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

class FileOpsHandler(
    private val activity: Activity,
) : MethodChannel.MethodCallHandler {

    companion object {
        private const val SYSTEM_CHOOSER_ID = "__system_chooser__"
        private const val MT_PKG_STABLE = "bin.mt.plus"
        private const val MT_PKG_CANARY = "bin.mt.plus.canary"
        private const val MIME_DOC_DIRECTORY = "vnd.android.document/directory"
        private const val MIME_RESOURCE_FOLDER = "resource/folder"
        private const val MIME_DOC_ROOT = "vnd.android.document/root"
        private const val ROOT_DOC_URI =
            "content://com.android.externalstorage.documents/root/primary"

        private val VIDEO_EXTENSIONS = setOf(
            "mp4",
            "mov",
            "mkv",
            "webm",
            "avi",
            "3gp",
            "3gpp",
            "m4v",
            "flv",
            "wmv",
            "ts",
            "mts",
            "m2ts",
            "mpeg",
            "mpg",
        )
    }

    // 所有物理文件事务严格串行执行，杜绝并发 worker 同名目标文件竞态误删。
    private val ioExecutor = Executors.newSingleThreadExecutor()

    // 缓存已提取的应用图标 PNG 字节，避免每次弹窗重复解码与压缩。
    private val iconBytesCache = ConcurrentHashMap<String, ByteArray>()

    private data class ResolvedFolderUri(
        val uri: Uri,
        val isRoot: Boolean,
        val localFile: File?,
    )

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasAllFilesAccess" -> {
                result.success(hasAllFilesAccess())
            }
            "requestAllFilesAccess" -> {
                requestAllFilesAccess()
                result.success(true)
            }
            "getExternalStorageRoot" -> {
                result.success(Environment.getExternalStorageDirectory().absolutePath)
            }
            "executeBatchOperations" -> {
                val ops = call.argument<List<Map<String, Any?>>>("ops") ?: emptyList()
                ioExecutor.execute {
                    val outcomes = ops.map { executeSingleMoveOrRename(it) }
                    activity.runOnUiThread {
                        if (!activity.isFinishing && !activity.isDestroyed) {
                            result.success(outcomes)
                        }
                    }
                }
            }
            "renameSingleFile" -> {
                val photoId = call.argument<String>("photoId") ?: ""
                val srcPath = call.argument<String>("srcPath") ?: ""
                val dstFileName = call.argument<String>("dstFileName") ?: ""
                val requestedDir = call.argument<String>("dstDir")?.trim().orEmpty()
                val dstDir = requestedDir.ifEmpty { File(srcPath).parent.orEmpty() }
                val originalMtime = (call.argument<Any>("originalMtime") as? Number)?.toLong()
                val op = mapOf<String, Any?>(
                    "photoId" to photoId,
                    "srcPath" to srcPath,
                    "dstDir" to dstDir,
                    "dstFileName" to dstFileName,
                    "originalMtime" to originalMtime,
                )
                ioExecutor.execute {
                    val outcome = executeSingleMoveOrRename(op)
                    activity.runOnUiThread {
                        if (!activity.isFinishing && !activity.isDestroyed) {
                            result.success(outcome)
                        }
                    }
                }
            }
            "revertBatchOperations" -> {
                val ops = call.argument<List<Map<String, Any?>>>("ops") ?: emptyList()
                ioExecutor.execute {
                    val outcomes = ops.map { revertSingleOperation(it) }
                    activity.runOnUiThread {
                        if (!activity.isFinishing && !activity.isDestroyed) {
                            result.success(outcomes)
                        }
                    }
                }
            }
            "sharePhoto", "shareMedia" -> {
                val mediaStoreId = call.argument<String>("mediaStoreId") ?: ""
                val mimeType = call.argument<String>("mimeType") ?: ""
                val title = call.argument<String>("title") ?: ""
                val isVideo = call.argument<Boolean>("isVideo")
                result.success(shareMedia(mediaStoreId, mimeType, title, isVideo))
            }
            "shareMediaBatch" -> {
                val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                val title = call.argument<String>("title") ?: ""
                result.success(shareMediaBatch(items, title))
            }
            "openVideo" -> {
                val mediaStoreId = call.argument<String>("mediaStoreId") ?: ""
                val filePath = call.argument<String>("filePath") ?: ""
                val mimeType = call.argument<String>("mimeType") ?: "video/*"
                result.success(openVideo(mediaStoreId, filePath, mimeType))
            }
            "queryFolderOpeners" -> {
                val folderPath = call.argument<String>("folderPath") ?: ""
                val mediaStoreId = call.argument<String>("mediaStoreId") ?: ""
                val mimeType = call.argument<String>("mimeType") ?: ""
                val isVideo = call.argument<Boolean>("isVideo")
                ioExecutor.execute {
                    val openers = queryFolderOpeners(folderPath, mediaStoreId, mimeType, isVideo)
                    activity.runOnUiThread {
                        if (!activity.isFinishing && !activity.isDestroyed) {
                            result.success(openers)
                        }
                    }
                }
            }
            "openFolderWithTarget" -> {
                val folderPath = call.argument<String>("folderPath") ?: ""
                val mediaStoreId = call.argument<String>("mediaStoreId") ?: ""
                val mimeType = call.argument<String>("mimeType") ?: ""
                val isVideo = call.argument<Boolean>("isVideo")
                val packageName = call.argument<String>("packageName") ?: ""
                val activityName = call.argument<String>("activityName") ?: ""
                val isMtManager = call.argument<Boolean>("isMtManager") ?: false
                val targetId = call.argument<String>("id") ?: ""
                result.success(
                    openFolderWithTarget(
                        rawPath = folderPath,
                        mediaStoreId = mediaStoreId,
                        mimeType = mimeType,
                        isVideo = isVideo,
                        packageName = packageName,
                        activityName = activityName,
                        isMtManager = isMtManager,
                        targetId = targetId,
                    ),
                )
            }
            "openFolder" -> {
                val folderPath = call.argument<String>("folderPath") ?: ""
                result.success(openWithSystemChooser(folderPath))
            }
            "saveEditedImage" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val originalPath = call.argument<String>("originalPath")?.trim().orEmpty()
                val fileName = call.argument<String>("fileName")?.trim().orEmpty()
                val overwrite = call.argument<Boolean>("overwrite") ?: false
                if (bytes == null || bytes.isEmpty()) {
                    result.success(mapOf("ok" to false, "error" to "编辑后的图片数据为空"))
                    return
                }
                ioExecutor.execute {
                    val outcome = saveEditedImage(bytes, originalPath, fileName, overwrite)
                    activity.runOnUiThread {
                        if (!activity.isFinishing && !activity.isDestroyed) {
                            result.success(outcome)
                        }
                    }
                }
            }
            "deleteFilesSilently" -> {
                val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                ioExecutor.execute {
                    val deletedIds = deleteFilesSilently(items)
                    activity.runOnUiThread {
                        if (!activity.isFinishing && !activity.isDestroyed) {
                            result.success(deletedIds)
                        }
                    }
                }
            }
            "openExternalUrl" -> {
                val url = call.argument<String>("url")?.trim().orEmpty()
                result.success(openExternalUrl(url))
            }
            else -> result.notImplemented()
        }
    }

    private fun hasAllFilesAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            true
        }
    }

    private fun requestAllFilesAccess() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        try {
            val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION).apply {
                data = Uri.parse("package:${activity.packageName}")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
        } catch (_: Exception) {
            val fallback = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(fallback)
        }
    }

    private fun executeSingleMoveOrRename(op: Map<String, Any?>): Map<String, Any?> {
        val photoId = op["photoId"]?.toString() ?: ""
        val srcPath = op["srcPath"]?.toString() ?: ""
        val dstDirPath = op["dstDir"]?.toString() ?: ""
        val dstFileName = op["dstFileName"]?.toString() ?: ""
        val requestedMtime = (op["originalMtime"] as? Number)?.toLong()

        if (srcPath.isBlank() || dstDirPath.isBlank() || dstFileName.isBlank()) {
            return errorOutcome(photoId, srcPath, "参数不完整")
        }

        return try {
            val src = File(srcPath)
            if (!src.exists() || !src.isFile) {
                return errorOutcome(photoId, srcPath, "源文件不存在")
            }
            val originalMtime = requestedMtime?.takeIf { it > 0L } ?: src.lastModified()
            val storageCanonical = Environment.getExternalStorageDirectory().canonicalFile
            val dstDir = File(dstDirPath)
            val dstDirCanonical = dstDir.canonicalPath
            if (dstDirCanonical != storageCanonical.path &&
                !dstDirCanonical.startsWith("${storageCanonical.path}${File.separator}")
            ) {
                return errorOutcome(photoId, srcPath, "目标目录越界，已安全拦截：$dstDirPath")
            }
            if (!dstDir.exists() && !dstDir.mkdirs()) {
                return errorOutcome(photoId, srcPath, "无法创建目标目录：$dstDirPath")
            }

            val directTarget = File(dstDir, dstFileName)
            val sameDir = src.parentFile?.canonicalPath == dstDirCanonical
            if (sameDir && src.name == dstFileName) {
                val sameId = queryMediaStoreId(src.absolutePath)
                return mapOf(
                    "photoId" to photoId,
                    "ok" to true,
                    "srcPath" to srcPath,
                    "dstPath" to src.absolutePath,
                    "originalMtime" to originalMtime,
                    "newMediaStoreId" to sameId,
                    "error" to null,
                )
            }

            // 兼容 Android FUSE/sdcardfs 大小写不敏感目录的仅大小写重命名。
            if (sameDir && src.name.equals(dstFileName, ignoreCase = true)) {
                val tempFile = File(dstDir, ".starfolio_case_${System.nanoTime()}_${src.name}")
                if (!src.renameTo(tempFile)) {
                    return errorOutcome(photoId, srcPath, "大小写重命名失败，已保留原文件")
                }
                if (!tempFile.renameTo(directTarget)) {
                    tempFile.renameTo(src)
                    return errorOutcome(photoId, srcPath, "大小写重命名写入失败，已回滚原文件")
                }
                directTarget.setLastModified(originalMtime)
                val newMediaId = scanAndResolveMediaId(src.absolutePath, directTarget.absolutePath)
                return mapOf(
                    "photoId" to photoId,
                    "ok" to true,
                    "srcPath" to src.absolutePath,
                    "dstPath" to directTarget.absolutePath,
                    "originalMtime" to originalMtime,
                    "newMediaStoreId" to newMediaId,
                    "error" to null,
                )
            }

            // 步骤 1：冲突检测与原子占位，防止并发覆写
            val dst = reserveUniqueFile(dstDir, dstFileName)

            // 步骤 2：优先同卷 O(1) 原子 rename（大幅优化大视频移动/重命名），失败时回退安全复制+校验+删源
            val moveError = moveFileSafely(src, dst, isRevert = false)
            if (moveError != null) {
                return errorOutcome(photoId, srcPath, moveError)
            }

            // 步骤 3：回写原时间戳，避免系统相册时间线错乱
            dst.setLastModified(originalMtime)

            // 步骤 4：刷新新旧路径 MediaStore 并同步解析新 _ID（兼容图片与视频）
            val newMediaId = scanAndResolveMediaId(src.absolutePath, dst.absolutePath)

            mapOf(
                "photoId" to photoId,
                "ok" to true,
                "srcPath" to src.absolutePath,
                "dstPath" to dst.absolutePath,
                "originalMtime" to originalMtime,
                "newMediaStoreId" to newMediaId,
                "error" to null,
            )
        } catch (e: Exception) {
            errorOutcome(photoId, srcPath, e.message ?: "物理整理失败")
        }
    }

    private fun revertSingleOperation(op: Map<String, Any?>): Map<String, Any?> {
        val ledgerId = op["ledgerId"]?.toString() ?: ""
        val originalSrcPath = op["srcPath"]?.toString() ?: ""
        val currentDstPath = op["dstPath"]?.toString() ?: ""
        val originalMtime = (op["originalMtime"] as? Number)?.toLong() ?: 0L

        if (originalSrcPath.isBlank() || currentDstPath.isBlank()) {
            return mapOf("ledgerId" to ledgerId, "ok" to false, "error" to "账本路径不完整")
        }

        return try {
            val currentFile = File(currentDstPath)
            if (!currentFile.exists() || !currentFile.isFile) {
                return mapOf("ledgerId" to ledgerId, "ok" to false, "error" to "当前目标文件已不存在")
            }
            val origFile = File(originalSrcPath)
            val origDir = origFile.parentFile
                ?: return mapOf("ledgerId" to ledgerId, "ok" to false, "error" to "无法解析原目录")
            if (!origDir.exists() && !origDir.mkdirs()) {
                return mapOf("ledgerId" to ledgerId, "ok" to false, "error" to "无法重建原目录")
            }

            val sameDir = currentFile.parentFile?.canonicalPath == origDir.canonicalPath
            val restoredTarget = when {
                sameDir && currentFile.name == origFile.name -> origFile
                sameDir && currentFile.name.equals(origFile.name, ignoreCase = true) -> {
                    val tempFile = File(
                        origDir,
                        ".starfolio_revert_${System.nanoTime()}_${currentFile.name}",
                    )
                    if (!currentFile.renameTo(tempFile)) {
                        return mapOf("ledgerId" to ledgerId, "ok" to false, "error" to "撤销重命名失败")
                    }
                    if (!tempFile.renameTo(origFile)) {
                        tempFile.renameTo(currentFile)
                        return mapOf("ledgerId" to ledgerId, "ok" to false, "error" to "撤销重命名回写失败")
                    }
                    origFile
                }
                else -> {
                    val target = reserveUniqueFile(origDir, origFile.name)
                    val revertError = moveFileSafely(currentFile, target, isRevert = true)
                    if (revertError != null) {
                        return mapOf("ledgerId" to ledgerId, "ok" to false, "error" to revertError)
                    }
                    target
                }
            }

            if (originalMtime > 0L) {
                restoredTarget.setLastModified(originalMtime)
            }
            val newMediaId = scanAndResolveMediaId(
                currentFile.absolutePath,
                restoredTarget.absolutePath,
            )

            mapOf(
                "ledgerId" to ledgerId,
                "ok" to true,
                "restoredPath" to restoredTarget.absolutePath,
                "newMediaStoreId" to newMediaId,
                "error" to null,
            )
        } catch (e: Exception) {
            mapOf("ledgerId" to ledgerId, "ok" to false, "error" to (e.message ?: "撤销失败"))
        }
    }

    /**
     * 在已通过 [reserveUniqueFile] 占位的目标路径执行安全移动：
     * 1. 优先尝试同文件系统 O(1) `renameTo`（避免大视频整文件复制占用磁盘与耗时）；
     * 2. 若底层 FUSE 拒绝覆盖空占位文件，先释放 0 字节占位再试一次 `renameTo`；
     * 3. 仍失败时回退流式复制 + 字节数校验 + 删除源文件，任何异常均回滚目标文件。
     */
    private fun moveFileSafely(src: File, dst: File, isRevert: Boolean): String? {
        val srcLength = src.length()
        val fastMoved = try {
            var ok = src.renameTo(dst) && dst.exists() && dst.length() == srcLength && !src.exists()
            if (!ok && dst.exists() && dst.length() == 0L && src.exists()) {
                dst.delete()
                if (!dst.exists()) {
                    ok = src.renameTo(dst) &&
                        dst.exists() &&
                        dst.length() == srcLength &&
                        !src.exists()
                }
            }
            ok
        } catch (_: Exception) {
            false
        }
        if (fastMoved) return null

        if (!src.exists()) {
            return if (isRevert) "撤销移动异常，源文件状态不一致" else "移动异常，源文件状态不一致"
        }
        try {
            src.inputStream().use { input ->
                dst.outputStream().use { output -> input.copyTo(output) }
            }
        } catch (e: Exception) {
            if (dst.exists()) dst.delete()
            return if (isRevert) {
                "撤销复制失败：${e.message ?: "未知异常"}"
            } else {
                "复制失败，已保留原文件：${e.message ?: "未知异常"}"
            }
        }
        if (!dst.exists() || dst.length() != srcLength) {
            if (dst.exists()) dst.delete()
            return if (isRevert) "撤销复制校验失败" else "复制校验失败，已保留原文件"
        }
        if (!src.delete()) {
            dst.delete()
            return if (isRevert) "删除当前副本失败，已中止撤销" else "源文件删除失败，已回滚目标文件"
        }
        return null
    }

    private fun reserveUniqueFile(dir: File, fileName: String): File {
        val candidate = File(dir, fileName)
        if (candidate.createNewFile()) return candidate
        val dotIndex = fileName.lastIndexOf('.')
        val stem = if (dotIndex > 0) fileName.substring(0, dotIndex) else fileName
        val ext = if (dotIndex > 0) fileName.substring(dotIndex) else ""
        for (i in 1..999) {
            val numbered = File(dir, "${stem}_${i.toString().padStart(2, '0')}$ext")
            if (numbered.createNewFile()) return numbered
        }
        val fallback = File(dir, "${stem}_${System.currentTimeMillis()}$ext")
        fallback.createNewFile()
        return fallback
    }

    private fun scanAndResolveMediaId(
        oldPath: String,
        newPath: String,
        mimeType: String? = null,
    ): String? {
        val latch = CountDownLatch(1)
        val resolved = AtomicReference<String?>(null)
        MediaScannerConnection.scanFile(
            activity.applicationContext,
            arrayOf(oldPath, newPath),
            null,
        ) { path, uri ->
            if (path == newPath) {
                if (uri != null) {
                    try {
                        val id = ContentUris.parseId(uri)
                        if (id > 0L) {
                            resolved.set(id.toString())
                        }
                    } catch (_: Exception) {
                        // 回退到按路径查询 MediaStore 表
                    }
                }
                latch.countDown()
            }
        }
        try {
            latch.await(5, TimeUnit.SECONDS)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        return resolved.get() ?: queryMediaStoreId(newPath, mimeType)
    }

    private fun queryMediaStoreId(filePath: String, mimeType: String? = null): String? {
        if (filePath.isBlank()) return null
        val preferVideo = isVideoMedia(isVideo = null, mimeType = mimeType, filePath = filePath)
        val tables = if (preferVideo) {
            listOf(
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                MediaStore.Files.getContentUri("external"),
            )
        } else {
            listOf(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                MediaStore.Files.getContentUri("external"),
            )
        }
        for (tableUri in tables) {
            val id = queryMediaStoreIdInTable(tableUri, filePath)
            if (id != null) return id
        }
        return null
    }

    @Suppress("DEPRECATION")
    private fun queryMediaStoreIdInTable(tableUri: Uri, filePath: String): String? {
        return try {
            val projection = arrayOf(BaseColumns._ID)
            val selection = "${MediaStore.MediaColumns.DATA} = ?"
            activity.applicationContext.contentResolver.query(
                tableUri,
                projection,
                selection,
                arrayOf(filePath),
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val id = cursor.getLong(0)
                    if (id > 0L) id.toString() else null
                } else {
                    null
                }
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun isVideoMedia(
        isVideo: Boolean?,
        mimeType: String?,
        filePath: String? = null,
    ): Boolean {
        if (isVideo == true) return true
        val normalizedMime = mimeType?.trim()?.lowercase(Locale.ROOT).orEmpty()
        if (normalizedMime.startsWith("video/")) return true
        if (isVideo == false && normalizedMime.startsWith("image/")) return false
        if (!filePath.isNullOrBlank()) {
            val ext = File(filePath).extension.lowercase(Locale.ROOT)
            if (ext in VIDEO_EXTENSIONS) return true
        }
        return false
    }

    private fun resolveSafeMime(mimeType: String?, video: Boolean): String {
        val trimmed = mimeType?.trim().orEmpty()
        return if (video) {
            if (trimmed.startsWith("video/", ignoreCase = true)) trimmed else "video/*"
        } else {
            if (trimmed.startsWith("image/", ignoreCase = true)) trimmed else "image/*"
        }
    }

    private fun mediaBaseUri(video: Boolean): Uri {
        return if (video) {
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        } else {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }
    }

    private fun shareMedia(
        mediaStoreId: String,
        mimeType: String,
        title: String,
        isVideo: Boolean?,
    ): Boolean {
        val numericId = mediaStoreId.trim().toLongOrNull()?.takeIf { it > 0L } ?: return false
        return try {
            val video = isVideoMedia(isVideo = isVideo, mimeType = mimeType)
            val contentUri = ContentUris.withAppendedId(mediaBaseUri(video), numericId)
            val safeMime = resolveSafeMime(mimeType, video)
            val clipLabel = if (video) "video" else "photo"
            val chooserTitle = title.trim().ifBlank { if (video) "分享视频" else "分享图片" }
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = safeMime
                putExtra(Intent.EXTRA_STREAM, contentUri)
                clipData = ClipData.newRawUri(clipLabel, contentUri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(sendIntent, chooserTitle).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            activity.startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun shareMediaBatch(
        items: List<Map<String, Any?>>,
        title: String,
    ): Boolean {
        val uris = ArrayList<Uri>()
        var hasImage = false
        var hasVideo = false
        var singleMime = ""
        var singleId = ""
        var singleIsVideo = false

        for (item in items) {
            val idStr = item["mediaStoreId"]?.toString()?.trim().orEmpty()
            val numericId = idStr.toLongOrNull()?.takeIf { it > 0L } ?: continue
            val mime = item["mimeType"]?.toString()?.trim().orEmpty()
            val isVid = isVideoMedia(
                isVideo = item["isVideo"] as? Boolean,
                mimeType = mime,
            )
            uris.add(ContentUris.withAppendedId(mediaBaseUri(isVid), numericId))
            if (isVid) hasVideo = true else hasImage = true
            if (uris.size == 1) {
                singleId = idStr
                singleMime = mime
                singleIsVideo = isVid
            }
        }

        if (uris.isEmpty()) return false
        if (uris.size == 1) {
            return shareMedia(singleId, singleMime, title, singleIsVideo)
        }

        return try {
            val combinedMime = when {
                hasImage && hasVideo -> "*/*"
                hasVideo -> "video/*"
                else -> "image/*"
            }
            val chooserTitle = title.trim().ifBlank { "分享 ${uris.size} 项内容" }
            val clipData = ClipData.newRawUri("media", uris.first())
            for (i in 1 until uris.size) {
                clipData.addItem(ClipData.Item(uris[i]))
            }
            val sendIntent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                type = combinedMime
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                this.clipData = clipData
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(sendIntent, chooserTitle).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            activity.startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openVideo(
        mediaStoreId: String,
        filePath: String,
        mimeType: String,
    ): Boolean {
        val resolvedId = mediaStoreId.trim().toLongOrNull()?.takeIf { it > 0L }
            ?: queryMediaStoreId(filePath.trim(), mimeType.ifBlank { "video/*" })
                ?.toLongOrNull()
                ?.takeIf { it > 0L }
            ?: return false

        val contentUri = ContentUris.withAppendedId(
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
            resolvedId,
        )
        val primaryMime = resolveSafeMime(mimeType, video = true)
        val mimeCandidates = if (primaryMime == "video/*") {
            listOf("video/*")
        } else {
            listOf(primaryMime, "video/*")
        }

        for (candidateMime in mimeCandidates) {
            val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, candidateMime)
                clipData = ClipData.newRawUri("video", contentUri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            if (resolveActivityCompat(viewIntent) == null) continue
            try {
                val chooser = Intent.createChooser(viewIntent, "选择视频播放器").apply {
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                activity.startActivity(chooser)
                return true
            } catch (_: Exception) {
                try {
                    activity.startActivity(viewIntent)
                    return true
                } catch (_: Exception) {
                    // 继续尝试下一个 MIME
                }
            }
        }
        return false
    }

    private fun queryFolderOpeners(
        rawPath: String,
        mediaStoreId: String,
        mimeType: String,
        isVideo: Boolean?,
    ): List<Map<String, Any?>> {
        val results = mutableListOf<Map<String, Any?>>()
        val seenKeys = mutableSetOf<String>()
        val pm = activity.packageManager
        val resolvedFolder = resolveFolderUri(rawPath)
        val video = isVideoMedia(isVideo = isVideo, mimeType = mimeType, filePath = rawPath)
        val safeMime = resolveSafeMime(mimeType, video)
        val probeId = mediaStoreId.trim().toLongOrNull()?.takeIf { it > 0L } ?: 1L
        val probeMediaUri = ContentUris.withAppendedId(mediaBaseUri(video), probeId)

        // 1. 若已安装 MT 管理器（正式版 / Canary），作为官方内置定位补丁项前置展示。
        val mtSpecs = listOf(
            MT_PKG_STABLE to "MT 管理器",
            MT_PKG_CANARY to "MT 管理器 Canary",
        )
        for ((pkg, label) in mtSpecs) {
            val activityName = "$pkg.OpenFileActivity"
            val probeIntent = Intent(Intent.ACTION_VIEW).apply {
                component = ComponentName(pkg, activityName)
                setDataAndType(probeMediaUri, safeMime)
            }
            val resolved = try {
                resolveActivityCompat(probeIntent)
            } catch (_: Exception) {
                null
            }
            if (resolved != null) {
                val cacheKey = "$pkg/$activityName"
                seenKeys.add(cacheKey)
                val iconBytes = loadCachedIconBytes(cacheKey) {
                    try {
                        resolved.loadIcon(pm)
                    } catch (_: Exception) {
                        try {
                            pm.getApplicationIcon(pkg)
                        } catch (_: Exception) {
                            null
                        }
                    }
                }
                results.add(
                    mapOf(
                        "id" to "mt:$pkg",
                        "label" to label,
                        "packageName" to pkg,
                        "activityName" to activityName,
                        "isMtManager" to true,
                        "subtitle" to "官方适配 · 直达高亮定位",
                        "iconBytes" to iconBytes,
                    ),
                )
            }
        }

        // 2. 查询系统内支持目录浏览的文件管理器（按 packageName + activityName 去重）。
        val queryDocUri = if (resolvedFolder.isRoot) {
            Uri.parse("content://com.android.externalstorage.documents/document/primary%3A")
        } else {
            resolvedFolder.uri
        }
        val dirIntents = listOf(
            Intent(Intent.ACTION_VIEW).setDataAndType(queryDocUri, MIME_DOC_DIRECTORY),
            Intent(Intent.ACTION_VIEW).setDataAndType(queryDocUri, MIME_RESOURCE_FOLDER),
        )
        for (intent in dirIntents) {
            val matches = try {
                queryIntentActivitiesCompat(intent, PackageManager.MATCH_DEFAULT_ONLY)
            } catch (_: Exception) {
                emptyList()
            }
            for (info in matches) {
                val actInfo = info.activityInfo ?: continue
                if (!actInfo.exported) continue
                val pkg = actInfo.packageName.orEmpty()
                val act = actInfo.name.orEmpty()
                if (pkg.isBlank() || act.isBlank()) continue
                if (pkg == activity.packageName) continue
                if (pkg == "android" ||
                    act.endsWith("ResolverActivity") ||
                    act.endsWith("ChooserActivity")
                ) {
                    continue
                }
                val dedupKey = "$pkg/$act"
                if (!seenKeys.add(dedupKey)) continue

                val appLabel = try {
                    actInfo.applicationInfo.loadLabel(pm).toString().trim()
                } catch (_: Exception) {
                    ""
                }
                val actLabel = try {
                    info.loadLabel(pm).toString().trim()
                } catch (_: Exception) {
                    ""
                }
                val displayLabel = actLabel.ifBlank { appLabel }.ifBlank { pkg }
                val subtitle = if (appLabel.isNotBlank() && appLabel != displayLabel) {
                    "$appLabel · 打开文件夹"
                } else {
                    "打开所在文件夹"
                }

                val iconBytes = loadCachedIconBytes(dedupKey) {
                    try {
                        info.loadIcon(pm)
                    } catch (_: Exception) {
                        try {
                            actInfo.applicationInfo.loadIcon(pm)
                        } catch (_: Exception) {
                            null
                        }
                    }
                }

                results.add(
                    mapOf(
                        "id" to dedupKey,
                        "label" to displayLabel,
                        "packageName" to pkg,
                        "activityName" to act,
                        "isMtManager" to false,
                        "subtitle" to subtitle,
                        "iconBytes" to iconBytes,
                    ),
                )
            }
        }

        // 3. 始终在末尾保留系统默认选择器兜底项。
        results.add(
            mapOf(
                "id" to SYSTEM_CHOOSER_ID,
                "label" to "系统默认文件选择器",
                "packageName" to "",
                "activityName" to "",
                "isMtManager" to false,
                "subtitle" to "由系统弹出可用文件管理器",
                "iconBytes" to null,
            ),
        )
        return results
    }

    private fun loadCachedIconBytes(
        cacheKey: String,
        loader: () -> Drawable?,
    ): ByteArray? {
        iconBytesCache[cacheKey]?.let { return it }
        val drawable = try {
            loader()
        } catch (_: Exception) {
            null
        } ?: return null
        val bytes = drawableToPngBytes(drawable, sizePx = 96) ?: return null
        iconBytesCache[cacheKey] = bytes
        return bytes
    }

    private fun drawableToPngBytes(drawable: Drawable, sizePx: Int): ByteArray? {
        return try {
            val bitmap = if (drawable is BitmapDrawable && drawable.bitmap != null) {
                val src = drawable.bitmap
                if (src.width == sizePx && src.height == sizePx) {
                    src
                } else {
                    Bitmap.createScaledBitmap(src, sizePx, sizePx, true)
                }
            } else {
                val out = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(out)
                drawable.setBounds(0, 0, canvas.width, canvas.height)
                drawable.draw(canvas)
                out
            }
            val stream = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 90, stream)
            val bytes = stream.toByteArray()
            if (drawable !is BitmapDrawable || drawable.bitmap != bitmap) {
                bitmap.recycle()
            }
            bytes.takeIf { it.isNotEmpty() }
        } catch (_: Exception) {
            null
        }
    }

    private fun openFolderWithTarget(
        rawPath: String,
        mediaStoreId: String,
        mimeType: String,
        isVideo: Boolean?,
        packageName: String,
        activityName: String,
        isMtManager: Boolean,
        targetId: String = "",
    ): Boolean {
        val cleanId = targetId.trim()
        val cleanPkg = packageName.trim()
        val cleanAct = activityName.trim()

        if (cleanId == SYSTEM_CHOOSER_ID || (!isMtManager && cleanPkg.isBlank())) {
            return openWithSystemChooser(rawPath)
        }

        if (isMtManager) {
            return openWithMtManager(
                rawPath = rawPath,
                mediaStoreId = mediaStoreId,
                mimeType = mimeType,
                isVideo = isVideo,
                packageName = cleanPkg.ifBlank { MT_PKG_STABLE },
                activityName = cleanAct,
            )
        }

        val resolvedFolder = resolveFolderUri(rawPath)
        val preferredMimes = resolvePreferredDirectoryMimes(
            docUri = resolvedFolder.uri,
            isRoot = resolvedFolder.isRoot,
            packageName = cleanPkg,
            activityName = cleanAct,
        )

        // 严禁对非本应用持有的 externalstorage.documents URI 附加 FLAG_GRANT_READ_URI_PERMISSION，
        // 否则 Android 11+ 会抛出 SecurityException 导致跳转失败。
        for (mime in preferredMimes) {
            if (cleanAct.isNotBlank()) {
                val explicitIntent = Intent(Intent.ACTION_VIEW).apply {
                    component = ComponentName(cleanPkg, cleanAct)
                    setDataAndType(resolvedFolder.uri, mime)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                try {
                    activity.startActivity(explicitIntent)
                    return true
                } catch (_: Exception) {
                    // 回退到按包名匹配
                }
            }
            val pkgIntent = Intent(Intent.ACTION_VIEW).apply {
                setPackage(cleanPkg)
                setDataAndType(resolvedFolder.uri, mime)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            try {
                if (resolveActivityCompat(pkgIntent) != null) {
                    activity.startActivity(pkgIntent)
                    return true
                }
            } catch (_: Exception) {
                // 尝试下一个 MIME
            }
        }
        return false
    }

    private fun openWithMtManager(
        rawPath: String,
        mediaStoreId: String,
        mimeType: String,
        isVideo: Boolean?,
        packageName: String,
        activityName: String,
    ): Boolean {
        val targetAct = activityName.ifBlank { "$packageName.OpenFileActivity" }
        var effectiveVideo = isVideoMedia(isVideo = isVideo, mimeType = mimeType, filePath = rawPath)
        var numericId = mediaStoreId.trim().toLongOrNull()?.takeIf { it > 0L }

        if (numericId == null && rawPath.isNotBlank()) {
            val resolvedFolder = resolveFolderUri(rawPath)
            val localFile = resolvedFolder.localFile
            if (localFile != null && localFile.exists()) {
                val candidateFile = if (localFile.isFile) {
                    localFile
                } else {
                    localFile.listFiles()?.firstOrNull { it.isFile }
                }
                if (candidateFile != null) {
                    effectiveVideo = isVideoMedia(
                        isVideo = isVideo,
                        mimeType = mimeType,
                        filePath = candidateFile.absolutePath,
                    )
                    numericId = queryMediaStoreId(candidateFile.absolutePath, mimeType)
                        ?.toLongOrNull()
                        ?.takeIf { it > 0L }
                }
            }
        }

        if (numericId != null && numericId > 0L) {
            val mediaUri = ContentUris.withAppendedId(mediaBaseUri(effectiveVideo), numericId)
            val safeMime = resolveSafeMime(mimeType, effectiveVideo)
            val mtIntent = Intent(Intent.ACTION_VIEW).apply {
                component = ComponentName(packageName, targetAct)
                setDataAndType(mediaUri, safeMime)
                clipData = ClipData.newRawUri(if (effectiveVideo) "video" else "photo", mediaUri)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            try {
                if (resolveActivityCompat(mtIntent) != null) {
                    activity.startActivity(mtIntent)
                    return true
                }
            } catch (_: Exception) {
                // 继续回退
            }
        }

        // 若当前目录无具体媒体 ID，回退到不带 GRANT_READ_URI_PERMISSION 的目录 Intent 或直接启动应用。
        val resolvedFolder = resolveFolderUri(rawPath)
        for (mime in listOf(MIME_DOC_DIRECTORY, MIME_RESOURCE_FOLDER)) {
            val fallback = Intent(Intent.ACTION_VIEW).apply {
                setPackage(packageName)
                setDataAndType(resolvedFolder.uri, mime)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            try {
                if (resolveActivityCompat(fallback) != null) {
                    activity.startActivity(fallback)
                    return true
                }
            } catch (_: Exception) {
                // 尝试下一个
            }
        }
        return try {
            val launchIntent = activity.packageManager.getLaunchIntentForPackage(packageName)
                ?: return false
            launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            activity.startActivity(launchIntent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openWithSystemChooser(rawPath: String): Boolean {
        val resolvedFolder = resolveFolderUri(rawPath)
        val rootUri = Uri.parse(ROOT_DOC_URI)

        // 严禁对非本应用持有的 externalstorage.documents URI 附加 FLAG_GRANT_READ_URI_PERMISSION，
        // 否则 Android 11+ 会抛出 SecurityException 导致跳转失败。
        val primaryCandidates = if (resolvedFolder.isRoot) {
            listOf(
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(rootUri, MIME_DOC_ROOT)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                },
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(rootUri, MIME_DOC_DIRECTORY)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                },
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(rootUri, MIME_RESOURCE_FOLDER)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                },
            )
        } else {
            listOf(
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(resolvedFolder.uri, MIME_DOC_DIRECTORY)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                },
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(resolvedFolder.uri, MIME_RESOURCE_FOLDER)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                },
            )
        }

        val resolvingIntents = primaryCandidates.filter {
            try {
                resolveActivityCompat(it) != null
            } catch (_: Exception) {
                false
            }
        }

        if (resolvingIntents.isNotEmpty()) {
            val primary = resolvingIntents.first()
            try {
                val chooser = Intent.createChooser(primary, "选择文件管理器")
                if (resolvingIntents.size > 1) {
                    chooser.putExtra(
                        Intent.EXTRA_ALTERNATE_INTENTS,
                        resolvingIntents.drop(1).toTypedArray(),
                    )
                }
                activity.startActivity(chooser)
                return true
            } catch (_: Exception) {
                for (intent in resolvingIntents) {
                    try {
                        activity.startActivity(intent)
                        return true
                    } catch (_: Exception) {
                        // 尝试下一个兼容 Intent
                    }
                }
            }
        }

        // 兜底尝试打开内部存储根目录
        val rootFallback = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(rootUri, MIME_DOC_ROOT)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            if (resolveActivityCompat(rootFallback) != null) {
                activity.startActivity(Intent.createChooser(rootFallback, "选择文件管理器"))
                true
            } else {
                false
            }
        } catch (_: Exception) {
            try {
                activity.startActivity(rootFallback)
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun resolvePreferredDirectoryMimes(
        docUri: Uri,
        isRoot: Boolean,
        packageName: String,
        activityName: String,
    ): List<String> {
        if (isRoot) {
            return listOf(MIME_DOC_ROOT, MIME_DOC_DIRECTORY, MIME_RESOURCE_FOLDER)
        }
        val handlesDocDir = try {
            val probe = Intent(Intent.ACTION_VIEW).apply {
                setPackage(packageName)
                setDataAndType(docUri, MIME_DOC_DIRECTORY)
            }
            queryIntentActivitiesCompat(probe, PackageManager.MATCH_DEFAULT_ONLY).any { info ->
                activityName.isBlank() || info.activityInfo?.name == activityName
            }
        } catch (_: Exception) {
            false
        }
        return if (handlesDocDir) {
            listOf(MIME_DOC_DIRECTORY, MIME_RESOURCE_FOLDER)
        } else {
            listOf(MIME_RESOURCE_FOLDER, MIME_DOC_DIRECTORY)
        }
    }

    private fun resolveFolderUri(rawPath: String): ResolvedFolderUri {
        val root = Environment.getExternalStorageDirectory().absolutePath.trimEnd('/')
        var cleaned = rawPath.trim().replace('\\', '/')
        if (cleaned.startsWith(root)) {
            cleaned = cleaned.removePrefix(root)
        }
        cleaned = cleaned.removePrefix("/storage/emulated/0").trim('/')
        var localFile: File? = null
        if (cleaned.isNotEmpty()) {
            var target = File(root, cleaned)
            if (!target.exists() && !cleaned.contains('/')) {
                val prefixes = listOf("Pictures", "DCIM", "Movies", "Download", "Documents")
                for (prefix in prefixes) {
                    val candidate = File(root, "$prefix/$cleaned")
                    if (candidate.exists()) {
                        cleaned = "$prefix/$cleaned"
                        target = candidate
                        break
                    }
                }
            }
            localFile = target
            if (target.exists() && target.isFile) {
                cleaned = target.parentFile?.absolutePath
                    ?.removePrefix(root)
                    ?.trim('/') ?: ""
            }
        }
        val isRoot = cleaned.isEmpty()
        val uri = Uri.parse(
            if (!isRoot) {
                "content://com.android.externalstorage.documents/document/primary%3A${Uri.encode(cleaned)}"
            } else {
                ROOT_DOC_URI
            },
        )
        return ResolvedFolderUri(uri = uri, isRoot = isRoot, localFile = localFile)
    }

    @Suppress("DEPRECATION")
    private fun queryIntentActivitiesCompat(
        intent: Intent,
        flags: Int = PackageManager.MATCH_DEFAULT_ONLY,
    ): List<ResolveInfo> {
        val pm = activity.packageManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(intent, PackageManager.ResolveInfoFlags.of(flags.toLong()))
        } else {
            pm.queryIntentActivities(intent, flags)
        }
    }

    @Suppress("DEPRECATION")
    private fun resolveActivityCompat(intent: Intent, flags: Int = 0): ResolveInfo? {
        val pm = activity.packageManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.resolveActivity(intent, PackageManager.ResolveInfoFlags.of(flags.toLong()))
        } else {
            pm.resolveActivity(intent, flags)
        }
    }

    private fun saveEditedImage(
        bytes: ByteArray,
        originalPath: String,
        requestedFileName: String,
        overwrite: Boolean,
    ): Map<String, Any?> {
        val safeName = requestedFileName
            .replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_")
            .trim()
            .ifEmpty { "edited_${System.currentTimeMillis()}.jpg" }
        val finalName = if (safeName.endsWith(".jpg", ignoreCase = true) ||
            safeName.endsWith(".jpeg", ignoreCase = true)
        ) {
            safeName
        } else {
            "$safeName.jpg"
        }

        return try {
            if (overwrite && originalPath.isNotEmpty()) {
                val target = File(originalPath)
                if (!target.exists() || !target.isFile) {
                    return mapOf("ok" to false, "error" to "原文件不存在，无法覆盖")
                }
                val parent = target.parentFile
                    ?: return mapOf("ok" to false, "error" to "无法定位原图目录")
                val storageCanonical = Environment.getExternalStorageDirectory().canonicalFile
                val parentCanonical = parent.canonicalPath
                if (parentCanonical != storageCanonical.path &&
                    !parentCanonical.startsWith("${storageCanonical.path}${File.separator}")
                ) {
                    return mapOf("ok" to false, "error" to "目标目录越界，已安全拦截")
                }
                val temp = File(parent, ".starfolio_edit_${System.nanoTime()}_${target.name}")
                temp.outputStream().use { it.write(bytes) }
                if (!temp.exists() || temp.length() != bytes.size.toLong()) {
                    temp.delete()
                    return mapOf("ok" to false, "error" to "写入临时文件校验失败")
                }
                val origMtime = target.lastModified()
                if (!temp.renameTo(target)) {
                    try {
                        temp.inputStream().use { input ->
                            target.outputStream().use { output -> input.copyTo(output) }
                        }
                        temp.delete()
                    } catch (e: Exception) {
                        temp.delete()
                        return mapOf("ok" to false, "error" to "覆盖原图失败：${e.message}")
                    }
                }
                if (origMtime > 0L) target.setLastModified(origMtime)
                val newId = scanAndResolveMediaId(target.absolutePath, target.absolutePath, "image/jpeg")
                val relPath = parent.absolutePath
                    .removePrefix(storageCanonical.path)
                    .trim('/')
                return mapOf(
                    "ok" to true,
                    "mediaStoreId" to newId,
                    "savedPath" to target.absolutePath,
                    "relativePath" to relPath,
                    "displayName" to target.name,
                    "overwritten" to true,
                    "error" to null,
                )
            }

            // 默认另存新图：Android 10+ 优先走 MediaStore IS_PENDING，无需额外文件管理权限。
            val storageRoot = Environment.getExternalStorageDirectory().absolutePath
            var relativeDir = "Pictures/StarfolioEdited"
            if (originalPath.isNotEmpty()) {
                val origFile = File(originalPath)
                val parentPath = origFile.parentFile?.absolutePath.orEmpty()
                if (parentPath.startsWith(storageRoot)) {
                    val candidate = parentPath.removePrefix(storageRoot).trim('/')
                    if (candidate.startsWith("DCIM", ignoreCase = true) ||
                        candidate.startsWith("Pictures", ignoreCase = true) ||
                        candidate.startsWith("Download", ignoreCase = true)
                    ) {
                        relativeDir = candidate
                    }
                }
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val resolver = activity.applicationContext.contentResolver
                val normalizedRel = if (relativeDir.endsWith('/')) relativeDir else "$relativeDir/"
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, finalName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                    put(MediaStore.Images.Media.RELATIVE_PATH, normalizedRel)
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    ?: return mapOf("ok" to false, "error" to "创建相册条目失败")
                try {
                    resolver.openOutputStream(uri)?.use { it.write(bytes) }
                        ?: throw IllegalStateException("无法打开写入流")
                    values.clear()
                    values.put(MediaStore.Images.Media.IS_PENDING, 0)
                    resolver.update(uri, values, null, null)
                } catch (e: Exception) {
                    try {
                        resolver.delete(uri, null, null)
                    } catch (_: Exception) {
                    }
                    return mapOf("ok" to false, "error" to "写入相册失败：${e.message}")
                }
                val mediaId = try {
                    ContentUris.parseId(uri).takeIf { it > 0L }?.toString()
                } catch (_: Exception) {
                    null
                }
                val savedPath = queryPathByUri(uri) ?: "$storageRoot/$relativeDir/$finalName"
                return mapOf(
                    "ok" to true,
                    "mediaStoreId" to mediaId,
                    "savedPath" to savedPath,
                    "relativePath" to relativeDir,
                    "displayName" to finalName,
                    "overwritten" to false,
                    "error" to null,
                )
            }

            val outDir = File(storageRoot, relativeDir)
            if (!outDir.exists() && !outDir.mkdirs()) {
                return mapOf("ok" to false, "error" to "无法创建保存目录")
            }
            val dst = reserveUniqueFile(outDir, finalName)
            dst.outputStream().use { it.write(bytes) }
            val newId = scanAndResolveMediaId(dst.absolutePath, dst.absolutePath, "image/jpeg")
            mapOf(
                "ok" to true,
                "mediaStoreId" to newId,
                "savedPath" to dst.absolutePath,
                "relativePath" to relativeDir,
                "displayName" to dst.name,
                "overwritten" to false,
                "error" to null,
            )
        } catch (e: Exception) {
            mapOf("ok" to false, "error" to (e.message ?: "保存编辑图片失败"))
        }
    }

    @Suppress("DEPRECATION")
    private fun queryPathByUri(uri: Uri): String? {
        return try {
            activity.applicationContext.contentResolver.query(
                uri,
                arrayOf(MediaStore.MediaColumns.DATA),
                null,
                null,
                null,
            )?.use { c ->
                if (c.moveToFirst()) c.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun deleteFilesSilently(items: List<Map<String, Any?>>): List<String> {
        if (!hasAllFilesAccess() || items.isEmpty()) return emptyList()
        val resolver = activity.applicationContext.contentResolver
        val deletedIds = ArrayList<String>(items.size)
        for (item in items) {
            val photoId = item["photoId"]?.toString()?.trim().orEmpty()
            val mediaStoreId = item["mediaStoreId"]?.toString()?.trim().orEmpty()
            val contentUri = item["contentUri"]?.toString()?.trim().orEmpty()
            val isVideo = item["mediaType"]?.toString()?.trim() == "video"
            if (photoId.isEmpty()) continue

            var fileRemovedOrGone = false
            val targetFile = contentUri.takeIf { it.startsWith("/") }?.let { File(it) }
            if (targetFile != null) {
                if (!targetFile.exists()) {
                    fileRemovedOrGone = true
                } else {
                    fileRemovedOrGone = try {
                        targetFile.delete()
                    } catch (_: Exception) {
                        false
                    }
                }
            }

            val numericId = mediaStoreId.toLongOrNull()
            if (numericId != null && numericId > 0L) {
                val baseUri = if (isVideo) {
                    MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                } else {
                    MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                }
                val itemUri = ContentUris.withAppendedId(baseUri, numericId)
                try {
                    val rows = resolver.delete(itemUri, null, null)
                    if (rows > 0) {
                        fileRemovedOrGone = true
                    }
                } catch (_: Exception) {
                    // 无权限或条目已消失时保持原状态
                }
            }

            if (fileRemovedOrGone) {
                deletedIds.add(photoId)
                if (targetFile != null) {
                    MediaScannerConnection.scanFile(
                        activity.applicationContext,
                        arrayOf(targetFile.absolutePath),
                        null,
                        null,
                    )
                }
            }
        }
        return deletedIds
    }

    private fun openExternalUrl(rawUrl: String): Boolean {
        val uri = try {
            Uri.parse(rawUrl)
        } catch (_: Exception) {
            return false
        }
        val scheme = uri.scheme?.lowercase(Locale.US) ?: return false
        if (scheme != "http" && scheme != "https") return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                addCategory(Intent.CATEGORY_BROWSABLE)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun errorOutcome(photoId: String, srcPath: String, message: String): Map<String, Any?> {
        return mapOf(
            "photoId" to photoId,
            "ok" to false,
            "srcPath" to srcPath,
            "dstPath" to null,
            "originalMtime" to null,
            "error" to message,
        )
    }
}
