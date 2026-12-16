package com.revolvix.music

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import android.webkit.MimeTypeMap
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

internal class MusicInteractionBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private var voiceResult: MethodChannel.Result? = null
    private var pendingExport: Pair<File, MethodChannel.Result>? = null

    init {
        MethodChannel(messenger, "revolvix/voice").setMethodCallHandler { call, result ->
            if (call.method == "recognize") requestVoice(result) else result.notImplemented()
        }
        MethodChannel(messenger, "revolvix/local_export").setMethodCallHandler { call, result ->
            if (call.method == "save") {
                requestExport(call.argument<String>("path"), call.argument<String>("name"), result)
            } else {
                result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun requestVoice(result: MethodChannel.Result) {
        if (voiceResult != null) {
            result.error("busy", "Voice recognition is already active.", null)
            return
        }
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        voiceResult = result
        try {
            activity.startActivityForResult(intent, VOICE_REQUEST)
        } catch (_: ActivityNotFoundException) {
            voiceResult = null
            result.error("unavailable", "No installed voice recognition service.", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun requestExport(path: String?, name: String?, result: MethodChannel.Result) {
        if (pendingExport != null) {
            result.error("busy", "A track export is already active.", null)
            return
        }
        val source = path?.let(::File)
        if (source == null || !source.isFile || name.isNullOrBlank()) {
            result.error("missing", "The selected track is unavailable.", null)
            return
        }
        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(source.extension)
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(mime ?: "application/octet-stream")
            .putExtra(Intent.EXTRA_TITLE, name)
        pendingExport = source to result
        try {
            activity.startActivityForResult(intent, EXPORT_REQUEST)
        } catch (_: ActivityNotFoundException) {
            pendingExport = null
            result.error("unavailable", "No installed document picker.", null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == VOICE_REQUEST) {
            val words = if (resultCode == Activity.RESULT_OK) {
                data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
            } else null
            voiceResult?.success(words)
            voiceResult = null
        } else if (requestCode == EXPORT_REQUEST) {
            val (source, result) = pendingExport ?: return
            val destination = data?.data
            if (resultCode != Activity.RESULT_OK || destination == null) {
                pendingExport = null
                result.success(false)
                return
            }
            Thread {
                val failure = runCatching {
                    val output = activity.contentResolver.openOutputStream(destination)
                        ?: throw IOException("The selected destination could not be opened.")
                    output.use { stream -> source.inputStream().use { it.copyTo(stream) } }
                }.exceptionOrNull()
                activity.runOnUiThread {
                    pendingExport = null
                    if (failure == null) result.success(true)
                    else result.error("write_failed", failure.localizedMessage, null)
                }
            }.start()
        }
    }

    private companion object {
        const val VOICE_REQUEST = 407
        const val EXPORT_REQUEST = 408
    }
}
