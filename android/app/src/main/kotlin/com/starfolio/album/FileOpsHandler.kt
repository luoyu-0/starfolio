package com.starfolio.album

import android.app.Activity
import android.content.ClipData
import android.content.ContentUris
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class FileOpsHandler(
    private val activity: Activity,
) : MethodChannel.MethodCallHandler {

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
                Thread {
                    val outcomes = ops.map { executeSingleMoveOrRename(it) }
                    activity.runOnUiThread { result.success(outcomes) }
                }.start()
            }
            "revertBatchOperations" -> {
                val ops = call.argument<List<Map<String, Any?>>>("ops") ?: emptyList()
                Thread {
                    val outcomes = ops.map { revertSingleOperation(it) }
                    activity.runOnUiThread { result.success(outcomes) }
                }.start()
            }
            "sharePhoto" -> {
                val mediaStoreId = call.argument<String>("mediaStoreId") ?: ""
                val mimeType = call.argument<String>("mimeType") ?: "image/*"
                val title = call.argument<String>("title") ?: "分享图片"
                result.success(sharePhoto(mediaStoreId, mimeType, title))
            }
            "openFolder" -> {
                val folderPath = call.argument<String>("folderPath") ?: ""
                result.success(openFolder(folderPath))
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
            val dstDir = File(dstDirPath)
            if (!dstDir.exists() && !dstDir.mkdirs()) {
                return errorOutcome(photoId, srcPath, "无法创建目标目录：$dstDirPath")
            }

            // 步骤 1：冲突检测与自动重名后缀处理
            val directTarget = File(dstDir, dstFileName)
            if (src.canonicalPath == directTarget.canonicalPath) {
                return mapOf(
                    "photoId" to photoId,
                    "ok" to true,
                    "srcPath" to srcPath,
                    "dstPath" to src.absolutePath,
                    "originalMtime" to originalMtime,
                    "error" to null,
                )
            }
            val dst = resolveConflictFile(dstDir, dstFileName)

            // 步骤 2：复制并校验字节数一致后删除源文件
            val srcLength = src.length()
            src.copyTo(dst, overwrite = false)
            if (!dst.exists() || dst.length() != srcLength) {
                if (dst.exists()) dst.delete()
                return errorOutcome(photoId, srcPath, "复制校验失败，已保留原文件")
            }
            if (!src.delete()) {
                dst.delete()
                return errorOutcome(photoId, srcPath, "源文件删除失败，已回滚目标文件")
            }

            // 步骤 3：回写原时间戳，避免系统相册时间线错乱
            dst.setLastModified(originalMtime)

            // 步骤 4：刷新新旧路径 MediaStore
            MediaScannerConnection.scanFile(
                activity.applicationContext,
                arrayOf(src.absolutePath, dst.absolutePath),
                null,
                null,
            )

            mapOf(
                "photoId" to photoId,
                "ok" to true,
                "srcPath" to src.absolutePath,
                "dstPath" to dst.absolutePath,
                "originalMtime" to originalMtime,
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

            val restoredTarget = if (currentFile.canonicalPath == origFile.canonicalPath) {
                origFile
            } else {
                resolveConflictFile(origDir, origFile.name)
            }

            if (currentFile.canonicalPath != restoredTarget.canonicalPath) {
                val len = currentFile.length()
                currentFile.copyTo(restoredTarget, overwrite = false)
                if (!restoredTarget.exists() || restoredTarget.length() != len) {
                    if (restoredTarget.exists()) restoredTarget.delete()
                    return mapOf("ledgerId" to ledgerId, "ok" to false, "error" to "撤销复制校验失败")
                }
                if (!currentFile.delete()) {
                    restoredTarget.delete()
                    return mapOf("ledgerId" to ledgerId, "ok" to false, "error" to "删除当前副本失败，已中止撤销")
                }
            }

            if (originalMtime > 0L) {
                restoredTarget.setLastModified(originalMtime)
            }
            MediaScannerConnection.scanFile(
                activity.applicationContext,
                arrayOf(currentFile.absolutePath, restoredTarget.absolutePath),
                null,
                null,
            )

            mapOf(
                "ledgerId" to ledgerId,
                "ok" to true,
                "restoredPath" to restoredTarget.absolutePath,
                "error" to null,
            )
        } catch (e: Exception) {
            mapOf("ledgerId" to ledgerId, "ok" to false, "error" to (e.message ?: "撤销失败"))
        }
    }

    private fun resolveConflictFile(dir: File, fileName: String): File {
        val candidate = File(dir, fileName)
        if (!candidate.exists()) return candidate
        val dotIndex = fileName.lastIndexOf('.')
        val stem = if (dotIndex > 0) fileName.substring(0, dotIndex) else fileName
        val ext = if (dotIndex > 0) fileName.substring(dotIndex) else ""
        for (i in 1..999) {
            val numbered = File(dir, "${stem}_${i.toString().padStart(2, '0')}$ext")
            if (!numbered.exists()) return numbered
        }
        return File(dir, "${stem}_${System.currentTimeMillis()}$ext")
    }

    private fun sharePhoto(mediaStoreId: String, mimeType: String, title: String): Boolean {
        val numericId = mediaStoreId.trim().toLongOrNull() ?: return false
        return try {
            val contentUri = ContentUris.withAppendedId(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                numericId,
            )
            val safeMime = mimeType.trim().takeIf { it.startsWith("image/") } ?: "image/*"
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = safeMime
                putExtra(Intent.EXTRA_STREAM, contentUri)
                clipData = ClipData.newRawUri("photo", contentUri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(sendIntent, title.ifBlank { "分享图片" }).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            activity.startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openFolder(rawPath: String): Boolean {
        val root = Environment.getExternalStorageDirectory().absolutePath.trimEnd('/')
        var cleaned = rawPath.trim().replace('\\', '/')
        if (cleaned.startsWith(root)) {
            cleaned = cleaned.removePrefix(root)
        }
        cleaned = cleaned.removePrefix("/storage/emulated/0").trim('/')
        if (cleaned.isNotEmpty()) {
            val maybeFile = File(root, cleaned)
            if (maybeFile.exists() && maybeFile.isFile) {
                cleaned = maybeFile.parentFile?.absolutePath
                    ?.removePrefix(root)
                    ?.trim('/') ?: ""
            }
        }
        val encodedRel = Uri.encode(cleaned, "/")
        val docUri = Uri.parse(
            if (encodedRel.isNotEmpty()) {
                "content://com.android.externalstorage.documents/document/primary%3A${Uri.encode(cleaned)}"
            } else {
                "content://com.android.externalstorage.documents/root/primary"
            }
        )
        val candidates = listOf(
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(docUri, "vnd.android.document/directory")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            },
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(Uri.fromFile(File(root, cleaned)), "resource/folder")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            },
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(
                    Uri.parse("content://com.android.externalstorage.documents/root/primary"),
                    "vnd.android.document/root",
                )
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            },
        )
        for (intent in candidates) {
            try {
                if (intent.resolveActivity(activity.packageManager) != null) {
                    activity.startActivity(intent)
                    return true
                }
            } catch (_: Exception) {
                // 尝试下一个兼容 Intent
            }
        }
        return false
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
