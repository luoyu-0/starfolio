package com.starfolio.album

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

open class MainActivity : FlutterActivity() {
    private var videoPlayerHandler: InlineVideoPlayerHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.starfolio.album/file_ops",
        ).setMethodCallHandler(FileOpsHandler(this))

        val videoChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.starfolio.album/video_player",
        )
        val handler = InlineVideoPlayerHandler(
            activity = this,
            textureRegistry = flutterEngine.renderer,
            channel = videoChannel,
        )
        videoPlayerHandler = handler
        videoChannel.setMethodCallHandler(handler)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.starfolio.album/external_picker",
        ).setMethodCallHandler(ExternalPickerHandler(this))
    }

    override fun onDestroy() {
        videoPlayerHandler?.disposeAll()
        videoPlayerHandler = null
        super.onDestroy()
    }
}
