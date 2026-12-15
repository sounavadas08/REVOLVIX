package com.revolvix.music

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private val CHANNEL = "revolvix/yt_dlp"
    private lateinit var ytDlpBridge: YtDlpBridge
    private lateinit var youtubeResolver: YouTubeResolverBridge

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        ytDlpBridge = YtDlpBridge(this).also { it.warmUp() }
        youtubeResolver = YouTubeResolverBridge(this)

        MethodChannel(messenger, "revolvix/yt_dlp").setMethodCallHandler { call, result ->
            ytDlpBridge.handleMethod(call, result)
        }
        MethodChannel(messenger, "revolvix/youtube_resolver").setMethodCallHandler { call, result ->
            youtubeResolver.handleMethod(call, result)
        }
    }
}
