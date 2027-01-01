package com.starfolio.album

import android.app.Activity
import android.content.ContentUris
import android.media.AudioAttributes
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.view.Surface
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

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

    fun disposeAll() {
        val ids = players.keys.toList()
        for (id in ids) {
            disposeEntry(id)
        }
    }
}
