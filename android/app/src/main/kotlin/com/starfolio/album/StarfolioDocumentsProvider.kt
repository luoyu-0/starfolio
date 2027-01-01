package com.starfolio.album

import android.content.ContentUris
import android.content.res.AssetFileDescriptor
import android.database.Cursor
import android.database.MatrixCursor
import android.database.sqlite.SQLiteDatabase
import android.graphics.Bitmap
import android.graphics.Point
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract.Document
import android.provider.DocumentsContract.Root
import android.provider.DocumentsProvider
import android.provider.MediaStore
import android.util.Size
import java.io.File
import java.io.FileNotFoundException
import java.io.FileOutputStream
import java.util.concurrent.Executors

/**
 * 将星匣相册的虚拟分类（全部照片、自定义 AI 分类、待归类、视频）只读挂载到
 * Android SAF 系统文件选择器（`ACTION_OPEN_DOCUMENT`）。
 *
 * 隐私边界：严禁暴露 `excluded` 分类、敏感拦截项（`privacy_flag = 1` / `status IN ('sensitive','excluded','missing')`）
 * 以及回收站（`deleted_at IS NOT NULL`）中的文件。
 */
class StarfolioDocumentsProvider : DocumentsProvider() {

    companion object {
        const val AUTHORITY = "com.starfolio.album.documents"
        private const val ROOT_ID = "starfolio_root"
        private const val DOC_ROOT = "root"
        private const val CAT_PREFIX = "cat:"
        private const val MEDIA_PREFIX = "media:"
        private const val CAT_ALL = "__all__"
        private const val CAT_VIDEOS = "__videos__"
        private const val CAT_UNCATEGORIZED = "uncategorized"

        private val DEFAULT_ROOT_PROJECTION = arrayOf(
            Root.COLUMN_ROOT_ID,
            Root.COLUMN_MIME_TYPES,
            Root.COLUMN_FLAGS,
            Root.COLUMN_ICON,
            Root.COLUMN_TITLE,
            Root.COLUMN_SUMMARY,
            Root.COLUMN_DOCUMENT_ID,
        )

        private val DEFAULT_DOCUMENT_PROJECTION = arrayOf(
            Document.COLUMN_DOCUMENT_ID,
            Document.COLUMN_MIME_TYPE,
            Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_LAST_MODIFIED,
            Document.COLUMN_FLAGS,
            Document.COLUMN_SIZE,
            Document.COLUMN_SUMMARY,
        )

        private const val VISIBLE_MEDIA_WHERE =
            "p.deleted_at IS NULL AND p.privacy_flag = 0 AND p.status NOT IN ('sensitive', 'excluded', 'missing')"
    }

    private val thumbExecutor = Executors.newCachedThreadPool()

    override fun onCreate(): Boolean = true

    private fun openReadOnlyDb(): SQLiteDatabase? {
        val ctx = context ?: return null
        val dbFile = File(ctx.applicationInfo.dataDir, "app_flutter/starfolio_db.sqlite")
        if (!dbFile.exists() || !dbFile.canRead()) return null
        return try {
            SQLiteDatabase.openDatabase(
                dbFile.absolutePath,
                null,
                SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
            )
        } catch (_: Exception) {
            null
        }
    }

    override fun queryRoots(projection: Array<out String>?): Cursor {
        val result = MatrixCursor(projection ?: DEFAULT_ROOT_PROJECTION)
        result.newRow().apply {
            add(Root.COLUMN_ROOT_ID, ROOT_ID)
            add(Root.COLUMN_DOCUMENT_ID, DOC_ROOT)
            add(Root.COLUMN_TITLE, "星匣相册")
            add(Root.COLUMN_SUMMARY, "AI 分类与虚拟相册")
            add(Root.COLUMN_ICON, R.mipmap.ic_launcher)
            add(
                Root.COLUMN_FLAGS,
                Root.FLAG_LOCAL_ONLY or Root.FLAG_SUPPORTS_SEARCH or Root.FLAG_SUPPORTS_RECENTS,
            )
            add(Root.COLUMN_MIME_TYPES, "image/*\nvideo/*")
        }
        return result
    }

    override fun queryDocument(documentId: String, projection: Array<out String>?): Cursor {
        val result = MatrixCursor(projection ?: DEFAULT_DOCUMENT_PROJECTION)
        if (documentId == DOC_ROOT) {
            addDirectoryRow(result, DOC_ROOT, "星匣相册", "AI 分类与虚拟相册")
            return result
        }

        val db = openReadOnlyDb() ?: return result
        db.use {
            try {
                when {
                    documentId.startsWith(CAT_PREFIX) -> {
                        val catId = documentId.removePrefix(CAT_PREFIX)
                        when (catId) {
                            CAT_ALL -> addDirectoryRow(result, documentId, "全部照片", "所有已索引图片")
                            CAT_VIDEOS -> addDirectoryRow(result, documentId, "视频", "本地视频文件")
                            CAT_UNCATEGORIZED -> addDirectoryRow(result, documentId, "待归类", "等待 AI 分类")
                            else -> {
                                db.rawQuery(
                                    "SELECT id, name, description FROM categories WHERE id = ? AND enabled = 1 AND is_system = 0 LIMIT 1",
                                    arrayOf(catId),
                                ).use { c ->
                                    if (c.moveToFirst()) {
                                        addDirectoryRow(
                                            result,
                                            documentId,
                                            c.getString(1).orEmpty().ifBlank { "未命名分类" },
                                            c.getString(2).orEmpty(),
                                        )
                                    }
                                }
                            }
                        }
                    }
                    documentId.startsWith(MEDIA_PREFIX) -> {
                        val photoId = documentId.removePrefix(MEDIA_PREFIX)
                        val sql = """
                            SELECT p.id, p.display_name, p.mime_type, p.file_size,
                                   COALESCE(p.date_taken, p.date_modified) AS sort_time,
                                   p.media_type, COALESCE(c.suggested_name, '') AS suggested_name
                            FROM photos p
                            LEFT JOIN classifications c ON c.photo_id = p.id
                            WHERE p.id = ? AND $VISIBLE_MEDIA_WHERE
                            LIMIT 1
                        """.trimIndent()
                        db.rawQuery(sql, arrayOf(photoId)).use { c ->
                            if (c.moveToFirst()) {
                                addMediaRow(result, c)
                            }
                        }
                    }
                }
            } catch (_: Exception) {
            }
        }
        return result
    }

    override fun queryChildDocuments(
        parentDocumentId: String,
        projection: Array<out String>?,
        sortOrder: String?,
    ): Cursor {
        val result = MatrixCursor(projection ?: DEFAULT_DOCUMENT_PROJECTION)
        val db = openReadOnlyDb() ?: return result

        db.use {
            try {
                if (parentDocumentId == DOC_ROOT) {
                    val allCount = querySingleInt(
                        db,
                        "SELECT COUNT(*) FROM photos p WHERE p.media_type = 'image' AND $VISIBLE_MEDIA_WHERE",
                    )
                    addDirectoryRow(result, "$CAT_PREFIX$CAT_ALL", "全部照片", "$allCount 张")

                    val videoCount = querySingleInt(
                        db,
                        "SELECT COUNT(*) FROM photos p WHERE p.media_type = 'video' AND $VISIBLE_MEDIA_WHERE",
                    )
                    if (videoCount > 0) {
                        addDirectoryRow(result, "$CAT_PREFIX$CAT_VIDEOS", "视频", "$videoCount 个")
                    }

                    val catSql = """
                        SELECT cat.id, cat.name,
                               COUNT(p.id) AS photo_count
                        FROM categories cat
                        LEFT JOIN classifications c ON c.category_id = cat.id
                        LEFT JOIN photos p ON p.id = c.photo_id AND p.media_type = 'image' AND $VISIBLE_MEDIA_WHERE
                        WHERE cat.enabled = 1 AND cat.is_system = 0
                        GROUP BY cat.id
                        ORDER BY cat.pinned DESC, cat.sort_order ASC, cat.priority ASC
                    """.trimIndent()
                    db.rawQuery(catSql, null).use { c ->
                        while (c.moveToNext()) {
                            val id = c.getString(0).orEmpty()
                            val name = c.getString(1).orEmpty()
                            val count = c.getInt(2)
                            if (id.isNotEmpty() && count > 0) {
                                addDirectoryRow(result, "$CAT_PREFIX$id", name, "$count 张")
                            }
                        }
                    }

                    val pendingCount = querySingleInt(
                        db,
                        """
                        SELECT COUNT(*)
                        FROM photos p
                        INNER JOIN classifications c ON c.photo_id = p.id
                        WHERE c.category_id = ? AND p.media_type = 'image' AND $VISIBLE_MEDIA_WHERE
                        """.trimIndent(),
                        arrayOf(CAT_UNCATEGORIZED),
                    )
                    if (pendingCount > 0) {
                        addDirectoryRow(
                            result,
                            "$CAT_PREFIX$CAT_UNCATEGORIZED",
                            "待归类",
                            "$pendingCount 张",
                        )
                    }
                    return result
                }

                if (parentDocumentId.startsWith(CAT_PREFIX)) {
                    val catId = parentDocumentId.removePrefix(CAT_PREFIX)
                    val (sql, args) = when (catId) {
                        CAT_ALL -> Pair(
                            """
                            SELECT p.id, p.display_name, p.mime_type, p.file_size,
                                   COALESCE(p.date_taken, p.date_modified) AS sort_time,
                                   p.media_type, COALESCE(c.suggested_name, '') AS suggested_name
                            FROM photos p
                            LEFT JOIN classifications c ON c.photo_id = p.id
                            WHERE p.media_type = 'image' AND $VISIBLE_MEDIA_WHERE
                            ORDER BY sort_time DESC
                            LIMIT 500
                            """.trimIndent(),
                            emptyArray<String>(),
                        )
                        CAT_VIDEOS -> Pair(
                            """
                            SELECT p.id, p.display_name, p.mime_type, p.file_size,
                                   COALESCE(p.date_taken, p.date_modified) AS sort_time,
                                   p.media_type, '' AS suggested_name
                            FROM photos p
                            WHERE p.media_type = 'video' AND $VISIBLE_MEDIA_WHERE
                            ORDER BY sort_time DESC
                            LIMIT 300
                            """.trimIndent(),
                            emptyArray<String>(),
                        )
                        else -> Pair(
                            """
                            SELECT p.id, p.display_name, p.mime_type, p.file_size,
                                   COALESCE(p.date_taken, p.date_modified) AS sort_time,
                                   p.media_type, COALESCE(c.suggested_name, '') AS suggested_name
                            FROM photos p
                            INNER JOIN classifications c ON c.photo_id = p.id
                            WHERE c.category_id = ? AND p.media_type = 'image' AND $VISIBLE_MEDIA_WHERE
                            ORDER BY sort_time DESC
                            LIMIT 500
                            """.trimIndent(),
                            arrayOf(catId),
                        )
                    }
                    db.rawQuery(sql, args).use { c ->
                        while (c.moveToNext()) {
                            addMediaRow(result, c)
                        }
                    }
                }
            } catch (_: Exception) {
            }
        }
        return result
    }

    override fun queryRecentDocuments(rootId: String, projection: Array<out String>?): Cursor {
        val result = MatrixCursor(projection ?: DEFAULT_DOCUMENT_PROJECTION)
        if (rootId != ROOT_ID) return result
        val db = openReadOnlyDb() ?: return result
        db.use {
            try {
                val sql = """
                    SELECT p.id, p.display_name, p.mime_type, p.file_size,
                           COALESCE(p.date_taken, p.date_modified) AS sort_time,
                           p.media_type, COALESCE(c.suggested_name, '') AS suggested_name
                    FROM photos p
                    LEFT JOIN classifications c ON c.photo_id = p.id
                    WHERE $VISIBLE_MEDIA_WHERE
                    ORDER BY sort_time DESC
                    LIMIT 50
                """.trimIndent()
                db.rawQuery(sql, null).use { c ->
                    while (c.moveToNext()) {
                        addMediaRow(result, c)
                    }
                }
            } catch (_: Exception) {
            }
        }
        return result
    }

    override fun querySearchDocuments(
        rootId: String,
        query: String,
        projection: Array<out String>?,
    ): Cursor {
        val result = MatrixCursor(projection ?: DEFAULT_DOCUMENT_PROJECTION)
        val trimmed = query.trim()
        if (rootId != ROOT_ID || trimmed.isEmpty()) return result
        val db = openReadOnlyDb() ?: return result
        db.use {
            try {
                // 使用标准 LIKE 查询避开系统 SQLite 缺 FTS5 trigram tokenizer 的兼容风险。
                val escaped = trimmed
                    .replace("\\", "\\\\")
                    .replace("%", "\\%")
                    .replace("_", "\\_")
                val pattern = "%$escaped%"
                val sql = """
                    SELECT p.id, p.display_name, p.mime_type, p.file_size,
                           COALESCE(p.date_taken, p.date_modified) AS sort_time,
                           p.media_type, COALESCE(c.suggested_name, '') AS suggested_name
                    FROM photos p
                    LEFT JOIN classifications c ON c.photo_id = p.id
                    WHERE $VISIBLE_MEDIA_WHERE
                      AND (
                        p.display_name LIKE ? ESCAPE '\'
                        OR COALESCE(c.suggested_name, '') LIKE ? ESCAPE '\'
                        OR COALESCE(c.tags_json, '') LIKE ? ESCAPE '\'
                        OR COALESCE(p.ocr_text, '') LIKE ? ESCAPE '\'
                        OR COALESCE(c.reason, '') LIKE ? ESCAPE '\'
                      )
                    ORDER BY sort_time DESC
                    LIMIT 100
                """.trimIndent()
                db.rawQuery(sql, arrayOf(pattern, pattern, pattern, pattern, pattern)).use { c ->
                    while (c.moveToNext()) {
                        addMediaRow(result, c)
                    }
                }
            } catch (_: Exception) {
            }
        }
        return result
    }

    override fun openDocument(
        documentId: String,
        mode: String,
        signal: CancellationSignal?,
    ): ParcelFileDescriptor {
        if (mode.contains('w') || mode.contains('W')) {
            throw UnsupportedOperationException("星匣相册文档提供器为只读模式")
        }
        val target = resolveMediaTarget(documentId)
            ?: throw FileNotFoundException("未找到对应媒体文件：$documentId")
        val ctx = context ?: throw FileNotFoundException("上下文不可用")

        target.mediaStoreUri?.let { uri ->
            try {
                val pfd = ctx.contentResolver.openFileDescriptor(uri, "r", signal)
                if (pfd != null) return pfd
            } catch (_: Exception) {
            }
        }

        if (target.localPath.isNotEmpty()) {
            val file = File(target.localPath)
            if (file.exists() && file.canRead()) {
                return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            }
        }
        throw FileNotFoundException("媒体文件不可访问或已移除：$documentId")
    }

    override fun openDocumentThumbnail(
        documentId: String,
        sizeHint: Point,
        signal: CancellationSignal?,
    ): AssetFileDescriptor {
        val target = resolveMediaTarget(documentId)
            ?: throw FileNotFoundException("未找到对应媒体：$documentId")
        val ctx = context ?: throw FileNotFoundException("上下文不可用")
        val uri = target.mediaStoreUri ?: throw FileNotFoundException("无有效媒体 URI")

        val bitmap: Bitmap? = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val w = sizeHint.x.coerceIn(128, 512)
                val h = sizeHint.y.coerceIn(128, 512)
                ctx.contentResolver.loadThumbnail(uri, Size(w, h), signal)
            } else {
                @Suppress("DEPRECATION")
                val id = target.numericId ?: return super.openDocumentThumbnail(documentId, sizeHint, signal)
                @Suppress("DEPRECATION")
                if (target.isVideo) {
                    MediaStore.Video.Thumbnails.getThumbnail(
                        ctx.contentResolver,
                        id,
                        MediaStore.Video.Thumbnails.MINI_KIND,
                        null,
                    )
                } else {
                    MediaStore.Images.Thumbnails.getThumbnail(
                        ctx.contentResolver,
                        id,
                        MediaStore.Images.Thumbnails.MINI_KIND,
                        null,
                    )
                }
            }
        } catch (_: Exception) {
            null
        }

        if (bitmap == null) {
            throw FileNotFoundException("缩略图暂不可用：$documentId")
        }

        val pipe = ParcelFileDescriptor.createPipe()
        val readSide = pipe[0]
        val writeSide = pipe[1]
        thumbExecutor.execute {
            try {
                FileOutputStream(writeSide.fileDescriptor).use { out ->
                    bitmap.compress(Bitmap.CompressFormat.JPEG, 82, out)
                    out.flush()
                }
            } catch (_: Exception) {
            } finally {
                try {
                    writeSide.close()
                } catch (_: Exception) {
                }
                bitmap.recycle()
            }
        }
        return AssetFileDescriptor(readSide, 0, AssetFileDescriptor.UNKNOWN_LENGTH)
    }

    private data class MediaTarget(
        val numericId: Long?,
        val mediaStoreUri: Uri?,
        val localPath: String,
        val isVideo: Boolean,
    )

    private fun resolveMediaTarget(documentId: String): MediaTarget? {
        if (!documentId.startsWith(MEDIA_PREFIX)) return null
        val photoId = documentId.removePrefix(MEDIA_PREFIX)
        val db = openReadOnlyDb() ?: return null
        return db.use {
            try {
                val sql = """
                    SELECT p.media_store_id, p.content_uri, p.media_type, p.mime_type
                    FROM photos p
                    WHERE p.id = ? AND $VISIBLE_MEDIA_WHERE
                    LIMIT 1
                """.trimIndent()
                db.rawQuery(sql, arrayOf(photoId)).use { c ->
                    if (!c.moveToFirst()) return null
                    val msIdStr = c.getString(0).orEmpty().trim()
                    val contentUriStr = c.getString(1).orEmpty().trim()
                    val mediaType = c.getString(2).orEmpty().lowercase()
                    val mime = c.getString(3).orEmpty().lowercase()
                    val isVideo = mediaType == "video" || mime.startsWith("video/")
                    val numericId = msIdStr.toLongOrNull()?.takeIf { it > 0L }
                    val mediaStoreUri = numericId?.let { id ->
                        val base = if (isVideo) {
                            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                        } else {
                            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                        }
                        ContentUris.withAppendedId(base, id)
                    }
                    val localPath = if (contentUriStr.isNotEmpty() && !contentUriStr.startsWith("content://")) {
                        contentUriStr
                    } else {
                        ""
                    }
                    MediaTarget(
                        numericId = numericId,
                        mediaStoreUri = mediaStoreUri,
                        localPath = localPath,
                        isVideo = isVideo,
                    )
                }
            } catch (_: Exception) {
                null
            }
        }
    }

    private fun querySingleInt(
        db: SQLiteDatabase,
        sql: String,
        args: Array<String>? = null,
    ): Int {
        return db.rawQuery(sql, args).use { c ->
            if (c.moveToFirst()) c.getInt(0) else 0
        }
    }

    private fun addDirectoryRow(
        cursor: MatrixCursor,
        docId: String,
        name: String,
        summary: String,
    ) {
        cursor.newRow().apply {
            add(Document.COLUMN_DOCUMENT_ID, docId)
            add(Document.COLUMN_DISPLAY_NAME, name)
            add(Document.COLUMN_MIME_TYPE, Document.MIME_TYPE_DIR)
            add(Document.COLUMN_FLAGS, Document.FLAG_DIR_PREFERS_GRID)
            add(Document.COLUMN_SIZE, null)
            add(Document.COLUMN_LAST_MODIFIED, null)
            add(Document.COLUMN_SUMMARY, summary)
        }
    }

    private fun addMediaRow(cursor: MatrixCursor, c: Cursor) {
        val photoId = c.getString(0).orEmpty()
        val displayName = c.getString(1).orEmpty().ifBlank { "$photoId.jpg" }
        val rawMime = c.getString(2).orEmpty().trim()
        val fileSize = c.getLong(3)
        val sortTime = c.getLong(4)
        val mediaType = c.getString(5).orEmpty().lowercase()
        val suggestedName = c.getString(6).orEmpty().trim()
        val isVideo = mediaType == "video" || rawMime.lowercase().startsWith("video/")
        val safeMime = rawMime.ifBlank { if (isVideo) "video/*" else "image/*" }

        cursor.newRow().apply {
            add(Document.COLUMN_DOCUMENT_ID, "$MEDIA_PREFIX$photoId")
            add(Document.COLUMN_DISPLAY_NAME, displayName)
            add(Document.COLUMN_MIME_TYPE, safeMime)
            add(Document.COLUMN_SIZE, if (fileSize > 0L) fileSize else null)
            add(Document.COLUMN_LAST_MODIFIED, if (sortTime > 0L) sortTime else null)
            add(Document.COLUMN_FLAGS, Document.FLAG_SUPPORTS_THUMBNAIL)
            add(Document.COLUMN_SUMMARY, suggestedName)
        }
    }
}
