package com.starfolio.album

import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.graphics.Bitmap
import android.media.AudioAttributes
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.BaseColumns
import android.provider.MediaStore
import android.view.Surface
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.ByteArrayOutputStream
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/**
 * 零第三方依赖的 Android 原生应用内视频播放器桥接。
 * - 使用单线程后台准备 MediaMetadataRetriever 与 setDataSource，消除起播主线程 I/O 卡顿；
 * - 优先使用 SurfaceProducer（Impeller HardwareBuffer 零拷贝），不支持时回退 SurfaceTextureEntry；
 * - 通过 MethodChannel 主动回调 onCompleted 事件，降低 Dart 轮询开销。
 */
class InlineVideoPlayerHandler(
    private val activity: Activity,
    private val textureRegistry: TextureRegistry,
    private val channel: MethodChannel? = null,
) : MethodChannel.MethodCallHandler {

    private class PlayerEntry(
        val surfaceProducer: TextureRegistry.SurfaceProducer?,
        val textureEntry: TextureRegistry.SurfaceTextureEntry?,
        var surface: Surface?,
        val mediaPlayer: MediaPlayer,
        val mediaStoreId: String = "",
        val filePath: String = "",
        var rawWidth: Int = 0,
        var rawHeight: Int = 0,
        var width: Int = 0,
        var height: Int = 0,
        var rotation: Int = 0,
        var durationMs: Int = 0,
        var muted: Boolean = false,
        var prepared: Boolean = false,
        var completed: Boolean = false,
        @Volatile var disposed: Boolean = false,
    ) {
        val lock = Any()
        val textureId: Long
            get() = surfaceProducer?.id() ?: textureEntry!!.id()
    }

    private val players = ConcurrentHashMap<Long, PlayerEntry>()
    private val prepExecutor = Executors.newSingleThreadExecutor()
    private val captureExecutor = Executors.newSingleThreadExecutor()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "create" -> {
                val mediaStoreId = call.argument<String>("mediaStoreId")?.trim().orEmpty()
                val filePath = call.argument<String>("filePath")?.trim().orEmpty()
                val autoPlay = call.argument<Boolean>("autoPlay") ?: true
                createPlayer(mediaStoreId, filePath, autoPlay, result)
            }
            "play" -> {
                val entry = findEntry(call)
                if (entry == null) {
                    result.error("NOT_FOUND", "视频播放器实例不存在", null)
                    return
                }
                if (entry.prepared && !entry.disposed) {
                    try {
                        if (entry.completed) {
                            entry.mediaPlayer.seekTo(0)
                            entry.completed = false
                        }
                        if (!entry.mediaPlayer.isPlaying) {
                            entry.mediaPlayer.start()
                        }
                    } catch (e: Exception) {
                        result.error("PLAY_ERROR", e.message ?: "播放失败", null)
                        return
                    }
                }
                result.success(buildStateMap(entry))
            }
            "pause" -> {
                val entry = findEntry(call)
                if (entry == null) {
                    result.success(null)
                    return
                }
                if (entry.prepared && !entry.disposed) {
                    try {
                        if (entry.mediaPlayer.isPlaying) {
                            entry.mediaPlayer.pause()
                        }
                    } catch (_: Exception) {
                    }
                }
                result.success(buildStateMap(entry))
            }
            "seekTo" -> {
                val entry = findEntry(call)
                val positionMs = (call.argument<Any>("positionMs") as? Number)?.toInt() ?: 0
                if (entry == null) {
                    result.success(null)
                    return
                }
                if (entry.prepared && !entry.disposed) {
                    try {
                        val safePos = positionMs.coerceIn(0, entry.durationMs.coerceAtLeast(0))
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            entry.mediaPlayer.seekTo(safePos.toLong(), MediaPlayer.SEEK_CLOSEST_SYNC)
                        } else {
                            entry.mediaPlayer.seekTo(safePos)
                        }
                        if (entry.durationMs > 0 && safePos < entry.durationMs - 200) {
                            entry.completed = false
                        }
                    } catch (_: Exception) {
                    }
                }
                result.success(buildStateMap(entry))
            }
            "setMuted" -> {
                val entry = findEntry(call)
                val muted = call.argument<Boolean>("muted") ?: false
                if (entry == null) {
                    result.success(null)
                    return
                }
                entry.muted = muted
                if (!entry.disposed) {
                    try {
                        val vol = if (muted) 0f else 1f
                        entry.mediaPlayer.setVolume(vol, vol)
                    } catch (_: Exception) {
                    }
                }
                result.success(buildStateMap(entry))
            }
            "getState" -> {
                val entry = findEntry(call)
                if (entry == null) {
                    result.success(null)
                    return
                }
                result.success(buildStateMap(entry))
            }
            "captureCurrentFrame" -> {
                val playerId = (call.argument<Any>("playerId") as? Number)?.toLong()
                    ?: (call.argument<Any>("textureId") as? Number)?.toLong()
                val positionMsArg = (call.argument<Any>("positionMs") as? Number)?.toLong()
                val fallbackMediaId = call.argument<String>("mediaStoreId")?.trim().orEmpty()
                val fallbackFilePath = call.argument<String>("filePath")?.trim().orEmpty()
                captureCurrentFrame(
                    playerId = playerId,
                    requestedPositionMs = positionMsArg,
                    fallbackMediaStoreId = fallbackMediaId,
                    fallbackFilePath = fallbackFilePath,
                    result = result,
                )
            }
            "dispose" -> {
                val textureId = (call.argument<Any>("textureId") as? Number)?.toLong()
                if (textureId != null) {
                    disposeEntry(textureId)
                }
                result.success(true)
            }
            "disposeAll" -> {
                disposeAll()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun findEntry(call: MethodCall): PlayerEntry? {
        val textureId = (call.argument<Any>("textureId") as? Number)?.toLong() ?: return null
        return players[textureId]
    }

    private fun createPlayer(
        mediaStoreId: String,
        filePath: String,
        autoPlay: Boolean,
        result: MethodChannel.Result,
    ) {
        if (mediaStoreId.isEmpty() && filePath.isEmpty()) {
            result.error("INVALID_SOURCE", "缺少视频来源信息", null)
            return
        }

        val producer = try {
            textureRegistry.createSurfaceProducer()
        } catch (_: Throwable) {
            null
        }
        val legacyTextureEntry = if (producer == null) {
            textureRegistry.createSurfaceTexture()
        } else {
            null
        }
        val initialSurface = if (producer != null) {
            producer.surface
        } else {
            Surface(legacyTextureEntry!!.surfaceTexture())
        }
        val mediaPlayer = MediaPlayer()
        val entry = PlayerEntry(
            surfaceProducer = producer,
            textureEntry = legacyTextureEntry,
            surface = initialSurface,
            mediaPlayer = mediaPlayer,
            mediaStoreId = mediaStoreId,
            filePath = filePath,
        )
        players[entry.textureId] = entry

        if (producer != null) {
            try {
                producer.setCallback(
                    object : TextureRegistry.SurfaceProducer.Callback {
                        override fun onSurfaceAvailable() {
                            synchronized(entry.lock) {
                                if (entry.disposed) return
                                try {
                                    val newSurface = producer.surface
                                    entry.surface = newSurface
                                    entry.mediaPlayer.setSurface(newSurface)
                                } catch (_: Exception) {
                                }
                            }
                        }

                        override fun onSurfaceCleanup() {
                            synchronized(entry.lock) {
                                if (entry.disposed) return
                                try {
                                    entry.mediaPlayer.setSurface(null)
                                } catch (_: Exception) {
                                }
                            }
                        }
                    },
                )
            } catch (_: Throwable) {
            }
        }

        val replied = AtomicBoolean(false)
        fun replyError(code: String, message: String) {
            disposeEntry(entry.textureId)
            if (replied.compareAndSet(false, true)) {
                activity.runOnUiThread {
                    if (!activity.isFinishing && !activity.isDestroyed) {
                        result.error(code, message, null)
                    }
                }
            }
        }

        prepExecutor.execute {
            if (entry.disposed) {
                replyError("DISPOSED", "视频已关闭")
                return@execute
            }
            try {
                val contentUri = mediaStoreId.toLongOrNull()?.let { id ->
                    ContentUris.withAppendedId(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, id)
                }

                // 在后台线程提前读取旋转角与宽高，避免 UI 线程阻塞。
                if (contentUri != null) {
                    readMetadata(entry, uri = contentUri, path = null)
                } else if (filePath.isNotEmpty()) {
                    val file = File(filePath)
                    if (file.exists() && file.canRead()) {
                        readMetadata(entry, uri = null, path = file.absolutePath)
                    }
                }

                synchronized(entry.lock) {
                    if (entry.disposed) {
                        replyError("DISPOSED", "视频已关闭")
                        return@execute
                    }
                    mediaPlayer.setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                            .build(),
                    )
                    entry.surface?.let { mediaPlayer.setSurface(it) }

                    val sourceBound = bindDataSource(mediaPlayer, entry, contentUri, filePath)
                    if (!sourceBound) {
                        replyError("OPEN_FAILED", "无法打开视频文件，请确认原视频仍存在")
                        return@execute
                    }

                    mediaPlayer.setOnVideoSizeChangedListener { _, w, h ->
                        if (w > 0 && h > 0 && !entry.disposed) {
                            applyDisplaySize(entry, w, h)
                            applyBufferSize(entry)
                        }
                    }

                    mediaPlayer.setOnCompletionListener {
                        if (!entry.disposed) {
                            entry.completed = true
                            activity.runOnUiThread {
                                if (!entry.disposed && !activity.isFinishing && !activity.isDestroyed) {
                                    try {
                                        channel?.invokeMethod(
                                            "onCompleted",
                                            mapOf(
                                                "textureId" to entry.textureId,
                                                "durationMs" to entry.durationMs,
                                            ),
                                        )
                                    } catch (_: Exception) {
                                    }
                                }
                            }
                        }
                    }

                    mediaPlayer.setOnErrorListener { _, what, extra ->
                        if (!entry.prepared) {
                            replyError("DECODE_ERROR", "视频解码失败（$what/$extra），可尝试使用外部播放器打开")
                        }
                        true
                    }

                    mediaPlayer.setOnPreparedListener { mp ->
                        synchronized(entry.lock) {
                            if (entry.disposed) return@setOnPreparedListener
                            entry.prepared = true
                            val rawDur = try {
                                mp.duration
                            } catch (_: Exception) {
                                0
                            }
                            if (rawDur > 0) entry.durationMs = rawDur

                            val mpW = try {
                                mp.videoWidth
                            } catch (_: Exception) {
                                0
                            }
                            val mpH = try {
                                mp.videoHeight
                            } catch (_: Exception) {
                                0
                            }
                            if (entry.width <= 0 || entry.height <= 0) {
                                if (mpW > 0 && mpH > 0) {
                                    applyDisplaySize(entry, mpW, mpH)
                                }
                            }
                            applyBufferSize(entry)

                            if (autoPlay) {
                                try {
                                    mp.start()
                                } catch (_: Exception) {
                                }
                            }
                        }

                        if (replied.compareAndSet(false, true)) {
                            activity.runOnUiThread {
                                if (!activity.isFinishing && !activity.isDestroyed) {
                                    result.success(
                                        mapOf(
                                            "textureId" to entry.textureId,
                                            "width" to entry.width,
                                            "height" to entry.height,
                                            "rotationDegrees" to computeDartRotationDegrees(entry),
                                            "durationMs" to entry.durationMs,
                                            "isPlaying" to safeIsPlaying(mp),
                                            "isMuted" to entry.muted,
                                        ),
                                    )
                                }
                            }
                        }
                    }

                    mediaPlayer.prepareAsync()
                }
            } catch (e: Exception) {
                replyError("CREATE_FAILED", e.message ?: "初始化视频播放器失败")
            }
        }
    }

    private fun bindDataSource(
        mediaPlayer: MediaPlayer,
        entry: PlayerEntry,
        contentUri: Uri?,
        filePath: String,
    ): Boolean {
        if (contentUri != null) {
            try {
                mediaPlayer.setDataSource(activity, contentUri)
                return true
            } catch (_: Exception) {
                try {
                    mediaPlayer.reset()
                    entry.surface?.let { mediaPlayer.setSurface(it) }
                } catch (_: Exception) {
                }
            }
        }

        if (filePath.isNotEmpty()) {
            val file = File(filePath)
            if (file.exists() && file.canRead()) {
                try {
                    mediaPlayer.setDataSource(file.absolutePath)
                    return true
                } catch (_: Exception) {
                }
            }
        }
        return false
    }

    private fun applyBufferSize(entry: PlayerEntry) {
        val bufW = if (entry.rawWidth > 0) entry.rawWidth else entry.width
        val bufH = if (entry.rawHeight > 0) entry.rawHeight else entry.height
        if (bufW <= 0 || bufH <= 0) return
        try {
            if (entry.surfaceProducer != null) {
                entry.surfaceProducer.setSize(bufW, bufH)
            } else {
                entry.textureEntry?.surfaceTexture()?.setDefaultBufferSize(bufW, bufH)
            }
        } catch (_: Exception) {
        }
    }

    private fun normalizeRotation(degrees: Int): Int {
        val normalized = ((degrees % 360) + 360) % 360
        return when (normalized) {
            90, 180, 270 -> normalized
            else -> 0
        }
    }

    /**
     * 判断当前渲染后端是否需要由 Flutter 侧执行 RotatedBox 旋转校正：
     * - Impeller HardwareBuffer/ImageReader 的 SurfaceProducer 中 `handlesCropAndRotation()` 通常返回 false，
     *   此时硬件解码帧按未旋转原始方向输出，必须把 MP4 元数据旋转角交给 Flutter 侧校正；
     * - 传统 SurfaceTexture 或 `handlesCropAndRotation() == true` 时，引擎已自动应用纹理变换矩阵，返回 0 防重复旋转。
     */
    private fun computeDartRotationDegrees(entry: PlayerEntry): Int {
        val rot = normalizeRotation(entry.rotation)
        if (rot == 0) return 0
        val engineHandlesRotation = try {
            if (entry.surfaceProducer != null) {
                entry.surfaceProducer.handlesCropAndRotation()
            } else {
                true
            }
        } catch (_: Throwable) {
            false
        }
        return if (engineHandlesRotation) 0 else rot
    }

    private fun readMetadata(entry: PlayerEntry, uri: Uri?, path: String?) {
        val retriever = MediaMetadataRetriever()
        try {
            if (uri != null) {
                retriever.setDataSource(activity, uri)
            } else if (path != null) {
                retriever.setDataSource(path)
            } else {
                return
            }
            val w = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                ?.toIntOrNull() ?: 0
            val h = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                ?.toIntOrNull() ?: 0
            val rot = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                ?.toIntOrNull() ?: 0
            val dur = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toIntOrNull() ?: 0
            entry.rotation = rot
            if (dur > 0) entry.durationMs = dur
            if (w > 0 && h > 0) {
                applyDisplaySize(entry, w, h)
            }
        } catch (_: Exception) {
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun applyDisplaySize(entry: PlayerEntry, rawWidth: Int, rawHeight: Int) {
        if (rawWidth > 0 && rawHeight > 0) {
            entry.rawWidth = rawWidth
            entry.rawHeight = rawHeight
        }
        val rot = normalizeRotation(entry.rotation)
        val rotated = rot == 90 || rot == 270
        // 部分设备 MediaPlayer 返回的宽高已旋转、部分未旋转；以元数据旋转角为准校准展示比例。
        if (rotated && rawWidth > rawHeight) {
            entry.width = rawHeight
            entry.height = rawWidth
        } else {
            entry.width = rawWidth
            entry.height = rawHeight
        }
    }

    private fun safeIsPlaying(mp: MediaPlayer): Boolean {
        return try {
            mp.isPlaying
        } catch (_: Exception) {
            false
        }
    }

    private fun buildStateMap(entry: PlayerEntry): Map<String, Any> {
        val pos = if (entry.prepared && !entry.disposed) {
            try {
                if (entry.completed) entry.durationMs else entry.mediaPlayer.currentPosition
            } catch (_: Exception) {
                0
            }
        } else {
            0
        }
        val playing = if (entry.prepared && !entry.disposed) {
            safeIsPlaying(entry.mediaPlayer)
        } else {
            false
        }
        return mapOf(
            "textureId" to entry.textureId,
            "positionMs" to pos.coerceAtLeast(0),
            "durationMs" to entry.durationMs.coerceAtLeast(0),
            "isPlaying" to playing,
            "isCompleted" to entry.completed,
            "isMuted" to entry.muted,
        )
    }

    private fun disposeEntry(textureId: Long) {
        val entry = players.remove(textureId) ?: return
        synchronized(entry.lock) {
            entry.disposed = true
            try {
                if (entry.prepared && entry.mediaPlayer.isPlaying) {
                    entry.mediaPlayer.stop()
                }
            } catch (_: Exception) {
            }
            try {
                entry.mediaPlayer.setSurface(null)
                entry.mediaPlayer.release()
            } catch (_: Exception) {
            }
            if (entry.surfaceProducer != null) {
                try {
                    entry.surfaceProducer.setCallback(null)
                } catch (_: Exception) {
                }
                try {
                    entry.surfaceProducer.release()
                } catch (_: Exception) {
                }
            } else {
                try {
                    entry.surface?.release()
                } catch (_: Exception) {
                }
                try {
                    entry.textureEntry?.release()
                } catch (_: Exception) {
                }
            }
            entry.surface = null
        }
    }

    private fun captureCurrentFrame(
        playerId: Long?,
        requestedPositionMs: Long?,
        fallbackMediaStoreId: String,
        fallbackFilePath: String,
        result: MethodChannel.Result,
    ) {
        val entry = playerId?.let { players[it] }
        val effectiveMediaId = entry?.mediaStoreId?.takeIf { it.isNotEmpty() } ?: fallbackMediaStoreId
        val effectiveFilePath = entry?.filePath?.takeIf { it.isNotEmpty() } ?: fallbackFilePath
        if (effectiveMediaId.isEmpty() && effectiveFilePath.isEmpty()) {
            result.success(
                mapOf(
                    "ok" to false,
                    "error" to "未找到视频来源，无法截取当前帧",
                ),
            )
            return
        }

        val livePosMs = if (requestedPositionMs != null && requestedPositionMs >= 0L) {
            requestedPositionMs
        } else if (entry != null && entry.prepared && !entry.disposed) {
            try {
                entry.mediaPlayer.currentPosition.toLong().coerceAtLeast(0L)
            } catch (_: Exception) {
                0L
            }
        } else {
            0L
        }

        captureExecutor.execute {
            val outcome = extractAndSaveVideoFrame(
                mediaStoreId = effectiveMediaId,
                filePath = effectiveFilePath,
                positionMs = livePosMs,
            )
            activity.runOnUiThread {
                if (!activity.isFinishing && !activity.isDestroyed) {
                    result.success(outcome)
                }
            }
        }
    }

    private fun extractAndSaveVideoFrame(
        mediaStoreId: String,
        filePath: String,
        positionMs: Long,
    ): Map<String, Any?> {
        val retriever = MediaMetadataRetriever()
        var bitmap: Bitmap? = null
        try {
            val contentUri = mediaStoreId.toLongOrNull()?.let { id ->
                ContentUris.withAppendedId(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, id)
            }
            var bound = false
            if (contentUri != null) {
                try {
                    retriever.setDataSource(activity, contentUri)
                    bound = true
                } catch (_: Exception) {
                }
            }
            if (!bound && filePath.isNotEmpty()) {
                val file = File(filePath)
                if (file.exists() && file.canRead()) {
                    retriever.setDataSource(file.absolutePath)
                    bound = true
                }
            }
            if (!bound) {
                return mapOf("ok" to false, "error" to "无法读取视频文件")
            }

            val timeUs = positionMs.coerceAtLeast(0L) * 1000L
            bitmap = try {
                retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST)
            } catch (_: Exception) {
                null
            } ?: try {
                retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            } catch (_: Exception) {
                null
            }

            val frame = bitmap
                ?: return mapOf("ok" to false, "error" to "未能提取当前时刻的视频画面")

            val frameWidth = frame.width
            val frameHeight = frame.height
            val jpegBuffer = ByteArrayOutputStream()
            val compressed = frame.compress(Bitmap.CompressFormat.JPEG, 92, jpegBuffer)
            if (!compressed || jpegBuffer.size() == 0) {
                return mapOf("ok" to false, "error" to "视频帧编码为 JPEG 失败")
            }
            val jpegBytes = jpegBuffer.toByteArray()
            return saveFrameToMediaStore(
                jpegBytes = jpegBytes,
                positionMs = positionMs,
                width = frameWidth,
                height = frameHeight,
            )
        } catch (e: Exception) {
            return mapOf("ok" to false, "error" to (e.message ?: "截取当前帧失败"))
        } finally {
            try {
                bitmap?.let {
                    if (!it.isRecycled) {
                        it.recycle()
                    }
                }
            } catch (_: Exception) {
            }
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun saveFrameToMediaStore(
        jpegBytes: ByteArray,
        positionMs: Long,
        width: Int,
        height: Int,
    ): Map<String, Any?> {
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.US).format(Date())
        val posSec = (positionMs.coerceAtLeast(0L) / 1000L)
        val fileName = "Starfolio_Frame_${stamp}_${posSec}s.jpg"
        val relativeDir = "Pictures/Starfolio/Frames"

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val resolver = activity.applicationContext.contentResolver
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                    put(MediaStore.Images.Media.RELATIVE_PATH, "$relativeDir/")
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    ?: return mapOf("ok" to false, "error" to "创建相册图片条目失败")
                try {
                    resolver.openOutputStream(uri)?.use { it.write(jpegBytes) }
                        ?: throw IllegalStateException("无法打开相册写入流")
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
                val storageRoot = Environment.getExternalStorageDirectory().absolutePath
                val savedPath = queryPathByUri(uri) ?: "$storageRoot/$relativeDir/$fileName"
                mapOf(
                    "ok" to true,
                    "savedPath" to savedPath,
                    "mediaStoreId" to mediaId,
                    "displayName" to fileName,
                    "positionMs" to positionMs,
                    "width" to width,
                    "height" to height,
                    "error" to null,
                )
            } else {
                val storageRoot = Environment.getExternalStorageDirectory().absolutePath
                val outDir = File(storageRoot, relativeDir)
                if (!outDir.exists() && !outDir.mkdirs()) {
                    return mapOf("ok" to false, "error" to "无法创建截帧保存目录")
                }
                val dst = File(outDir, fileName)
                dst.outputStream().use { it.write(jpegBytes) }
                val scannedId = scanFrameFileAndResolveId(dst.absolutePath)
                mapOf(
                    "ok" to true,
                    "savedPath" to dst.absolutePath,
                    "mediaStoreId" to scannedId,
                    "displayName" to dst.name,
                    "positionMs" to positionMs,
                    "width" to width,
                    "height" to height,
                    "error" to null,
                )
            }
        } catch (e: Exception) {
            mapOf("ok" to false, "error" to (e.message ?: "保存截帧图片失败"))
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
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    @Suppress("DEPRECATION")
    private fun scanFrameFileAndResolveId(path: String): String? {
        val latch = CountDownLatch(1)
        val uriRef = AtomicReference<Uri?>(null)
        try {
            MediaScannerConnection.scanFile(
                activity.applicationContext,
                arrayOf(path),
                arrayOf("image/jpeg"),
            ) { _, uri ->
                uriRef.set(uri)
                latch.countDown()
            }
            latch.await(3, TimeUnit.SECONDS)
        } catch (_: Exception) {
        }
        uriRef.get()?.let { uri ->
            try {
                val id = ContentUris.parseId(uri)
                if (id > 0L) return id.toString()
            } catch (_: Exception) {
            }
        }
        return try {
            activity.applicationContext.contentResolver.query(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                arrayOf(BaseColumns._ID),
                "${MediaStore.MediaColumns.DATA} = ?",
                arrayOf(path),
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getLong(0).toString() else null
            }
        } catch (_: Exception) {
            null
        }
    }

    fun disposeAll() {
        val ids = players.keys.toList()
        for (id in ids) {
            disposeEntry(id)
        }
    }
}
