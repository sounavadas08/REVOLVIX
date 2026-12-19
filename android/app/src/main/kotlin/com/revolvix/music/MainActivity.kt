package com.revolvix.music

import android.content.Intent
import android.media.session.PlaybackState
import android.view.KeyEvent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private var musicInteraction: MusicInteractionBridge? = null
    private lateinit var ytDlpBridge: YtDlpBridge
    private lateinit var youtubeResolver: YouTubeResolverBridge

    // Some headsets send keys to the focused activity instead of MediaSession.
    // Use the controller installed by audio_service so there is one playback owner.
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        when (event.keyCode) {
            KeyEvent.KEYCODE_HEADSETHOOK,
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
            KeyEvent.KEYCODE_MEDIA_PLAY,
            KeyEvent.KEYCODE_MEDIA_PAUSE -> Unit
            else -> return super.dispatchKeyEvent(event)
        }
        val controller = mediaController ?: return super.dispatchKeyEvent(event)
        val state = controller.playbackState ?: return super.dispatchKeyEvent(event)
        if (controller.metadata == null || state.state == PlaybackState.STATE_NONE ||
            state.state == PlaybackState.STATE_ERROR) {
            return super.dispatchKeyEvent(event)
        }
        // Consume the matching release and long-press repeats without toggling again.
        if (event.action != KeyEvent.ACTION_DOWN || event.repeatCount != 0) return true
        when (event.keyCode) {
            KeyEvent.KEYCODE_MEDIA_PLAY -> controller.transportControls.play()
            KeyEvent.KEYCODE_MEDIA_PAUSE -> controller.transportControls.pause()
            else -> return controller.dispatchMediaButtonEvent(event) || super.dispatchKeyEvent(event)
        }
        return true
    }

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
        musicInteraction = MusicInteractionBridge(this, messenger)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        musicInteraction?.onActivityResult(requestCode, resultCode, data)
    }
}
