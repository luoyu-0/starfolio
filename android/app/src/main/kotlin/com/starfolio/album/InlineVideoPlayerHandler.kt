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
import java.util.concurrent.atomic.AtomicBoolean

/**
 * 零第三方依赖的 Android 原生应用内视频播放器桥接。
 * 基于 Flutter [TextureRegistry] + [Surface] + [MediaPlayer]。
 */
class InlineVideoPlayerHandler(
    private val activity: Activity,
    private val textureRegistry: TextureRegistry,
) : MethodChannel.MethodCallHandler {

    private class PlayerEntry(
        val textureEntry: TextureRegistry.SurfaceTextureEntry,
        val surface: Surface,
        val mediaPlayer: MediaPlayer,
        var width: Int = 0,
        var height: Int = 0,
        var rotation: Int = 0,
        var durationMs: Int = 0,
        var muted: Boolean = false,
        var prepared: Boolean = false,
        var completed: Boolean = false,
        var disposed: Boolean = false,
    ) {
        val textureId: Long get() = textureEntry.id()
    }

    private val players = ConcurrentHashMap<Long, PlayerEntry>()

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

        val textureEntry = textureRegistry.createSurfaceTexture()
        val surface = Surface(textureEntry.surfaceTexture())
        val mediaPlayer = MediaPlayer()
        val entry = PlayerEntry(
            textureEntry = textureEntry,
            surface = surface,
            mediaPlayer = mediaPlayer,
        )
        players[entry.textureId] = entry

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

        try {
            mediaPlayer.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                    .build(),
            )
            mediaPlayer.setSurface(surface)

            val contentUri = mediaStoreId.toLongOrNull()?.let { id ->
                ContentUris.withAppendedId(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, id)
            }
            val sourceBound = bindDataSource(mediaPlayer, entry, contentUri, filePath)
            if (!sourceBound) {
                replyError("OPEN_FAILED", "无法打开视频文件，请确认原视频仍存在")
                return
            }

            mediaPlayer.setOnVideoSizeChangedListener { _, w, h ->
                if (w > 0 && h > 0 && !entry.disposed) {
                    applyDisplaySize(entry, w, h)
                }
            }

            mediaPlayer.setOnCompletionListener {
                if (!entry.disposed) {
                    entry.completed = true
                }
            }

            mediaPlayer.setOnErrorListener { _, what, extra ->
                if (!entry.prepared) {
                    replyError("DECODE_ERROR", "视频解码失败（$what/$extra），可尝试使用外部播放器打开")
                }
                true
            }

            mediaPlayer.setOnPreparedListener { mp ->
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
                try {
                    if (entry.width > 0 && entry.height > 0) {
                        textureEntry.surfaceTexture().setDefaultBufferSize(entry.width, entry.height)
                    }
                } catch (_: Exception) {
                }

                if (autoPlay) {
                    try {
                        mp.start()
                    } catch (_: Exception) {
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
        } catch (e: Exception) {
            replyError("CREATE_FAILED", e.message ?: "初始化视频播放器失败")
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
                readMetadata(entry, uri = contentUri, path = null)
                mediaPlayer.setDataSource(activity, contentUri)
                return true
            } catch (_: Exception) {
                try {
                    mediaPlayer.reset()
                    mediaPlayer.setSurface(entry.surface)
                } catch (_: Exception) {
                }
            }
        }

        if (filePath.isNotEmpty()) {
            val file = File(filePath)
            if (file.exists() && file.canRead()) {
                try {
                    readMetadata(entry, uri = null, path = file.absolutePath)
                    mediaPlayer.setDataSource(file.absolutePath)
                    return true
                } catch (_: Exception) {
                }
            }
        }
        return false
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
        val rotated = entry.rotation == 90 || entry.rotation == 270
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
        try {
            entry.surface.release()
        } catch (_: Exception) {
        }
        try {
            entry.textureEntry.release()
        } catch (_: Exception) {
        }
    }

    fun disposeAll() {
        val ids = players.keys.toList()
        for (id in ids) {
            disposeEntry(id)
        }
    }
}
