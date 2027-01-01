package com.starfolio.album

import android.app.Activity
import android.content.ClipData
import android.content.ContentUris
import android.content.Intent
import android.net.Uri
import android.provider.MediaStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 响应外部 App `ACTION_PICK` / `ACTION_GET_CONTENT` 选图与选视频请求的桥接处理器。
 */
class ExternalPickerHandler(
    private val activity: Activity,
) : MethodChannel.MethodCallHandler {

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPickerRequest" -> result.success(parseIntentRequest(activity.intent))
            "completePick" -> {
                val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                result.success(completePick(items))
            }
            "cancelPick" -> {
                activity.setResult(Activity.RESULT_CANCELED)
                activity.finish()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun parseIntentRequest(intent: Intent?): Map<String, Any> {
        if (intent == null) {
            return mapOf(
                "isPickerMode" to false,
                "allowMultiple" to false,
                "acceptImages" to true,
                "acceptVideos" to false,
            )
        }
        val action = intent.action
        val isPicker = action == Intent.ACTION_PICK || action == Intent.ACTION_GET_CONTENT
        if (!isPicker) {
            return mapOf(
                "isPickerMode" to false,
                "allowMultiple" to false,
                "acceptImages" to true,
                "acceptVideos" to false,
            )
        }

        val allowMultiple = intent.getBooleanExtra(Intent.EXTRA_ALLOW_MULTIPLE, false)
        val mimeTypes = ArrayList<String>()
        intent.type?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }?.let { mimeTypes.add(it) }
        intent.getStringArrayExtra(Intent.EXTRA_MIME_TYPES)?.forEach { raw ->
            raw?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }?.let { mimeTypes.add(it) }
        }

        val dataStr = intent.dataString?.lowercase().orEmpty()
        var acceptImages = false
        var acceptVideos = false
        if (mimeTypes.isEmpty()) {
            when {
                dataStr.contains("/video") -> acceptVideos = true
                dataStr.contains("/images") -> acceptImages = true
                else -> {
                    acceptImages = true
                    acceptVideos = true
                }
            }
        } else {
            for (mime in mimeTypes) {
                when {
                    mime == "*/*" -> {
                        acceptImages = true
                        acceptVideos = true
                    }
                    mime.startsWith("image/") -> acceptImages = true
                    mime.startsWith("video/") -> acceptVideos = true
                }
            }
            if (!acceptImages && !acceptVideos) {
                acceptImages = true
                acceptVideos = true
            }
        }

        return mapOf(
            "isPickerMode" to true,
            "allowMultiple" to allowMultiple,
            "acceptImages" to acceptImages,
            "acceptVideos" to acceptVideos,
        )
    }

    private fun completePick(items: List<Map<String, Any?>>): Boolean {
        val uris = ArrayList<Uri>()
        for (item in items) {
            val idStr = item["mediaStoreId"]?.toString()?.trim().orEmpty()
            val numericId = idStr.toLongOrNull()?.takeIf { it > 0L } ?: continue
            val mime = item["mimeType"]?.toString()?.trim()?.lowercase().orEmpty()
            val isVideo = (item["isVideo"] as? Boolean) == true || mime.startsWith("video/")
            val baseUri = if (isVideo) {
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            } else {
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            }
            uris.add(ContentUris.withAppendedId(baseUri, numericId))
        }

        if (uris.isEmpty()) {
            activity.setResult(Activity.RESULT_CANCELED)
            activity.finish()
            return false
        }

        val resultIntent = Intent().apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            if (uris.size == 1) {
                data = uris.first()
                clipData = ClipData.newRawUri("selected_media", uris.first())
            } else {
                data = uris.first()
                val clip = ClipData.newRawUri("selected_media", uris.first())
                for (i in 1 until uris.size) {
                    clip.addItem(ClipData.Item(uris[i]))
                }
                clipData = clip
            }
        }
        activity.setResult(Activity.RESULT_OK, resultIntent)
        activity.finish()
        return true
    }
}
