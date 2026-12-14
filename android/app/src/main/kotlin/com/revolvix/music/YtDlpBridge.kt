package com.revolvix.music

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Platform-boundary adapter exposing the bundled yt-dlp engine (youtubedl-android,
 * in-process Python + yt-dlp + ffmpeg) to the Dart [YtDlpRunner] via a MethodChannel.
 *
 * The Dart side sends a flat yt-dlp argument list; commands are passed through
 * verbatim. `--dump-json` and `--ignore-errors` are additionally registered as
 * request options so the library preserves partial stdout on non-zero exits
 * (yt-dlp exits 101 when some entries of a flat search fail mid-list).
 */
class YtDlpBridge(context: Context) {
    private val appContext: Context = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val scope = CoroutineScope(Dispatchers.IO)

    /** Idempotent engine warm-up; safe to call eagerly and before every execute. */
    fun warmUp() {
        scope.launch {
            try {
                YoutubeDL.getInstance().init(appContext)
                FFmpeg.getInstance().init(appContext)
            } catch (_: Exception) {
                // Initialization is retried lazily before the next execute call.
            }
        }
    }

    fun handleMethod(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "init" -> {
                scope.launch {
                    try {
                        YoutubeDL.getInstance().init(appContext)
                        FFmpeg.getInstance().init(appContext)
                        replyOnce(AtomicBoolean(false), result, mapOf("ok" to true))
                    } catch (e: Exception) {
                        replyError(AtomicBoolean(false), result, "INIT_FAILED", e.message)
                    }
                }
            }
            "version" -> {
                val version = YoutubeDL.getInstance().version(appContext) ?: "unknown"
                replyOnce(AtomicBoolean(false), result, mapOf("version" to version))
            }
            "execute" -> {
                val args = call.argument<List<String>>("args") ?: emptyList()
                val timeoutMs = (call.argument<Number>("timeoutMs")?.toLong() ?: 45_000L)
                    .coerceAtLeast(1_000L)
                scope.launch {
                    executeWithTimeout(args, timeoutMs, result)
                }
            }
            else -> replyError(AtomicBoolean(false), result, "NOT_IMPLEMENTED", null)
        }
    }

    private suspend fun executeWithTimeout(
        args: List<String>,
        timeoutMs: Long,
        result: MethodChannel.Result,
    ) {
        val engine = YoutubeDL.getInstance()
        val processId = "revolvix-${System.nanoTime()}"
        val replied = AtomicBoolean(false)
        val watchdog = CoroutineScope(Dispatchers.Default).launch {
            delay(timeoutMs)
            engine.destroyProcessById(processId)
        }
        try {
            val request = YoutubeDLRequest(emptyList<String>())
            for (arg in args) {
                if (arg == "--dump-json" || arg == "--ignore-errors") {
                    request.addOption(arg)
                }
            }
            request.addCommands(args)
            val response = engine.execute(request, processId, null)
            watchdog.cancel()
            replyOnce(replied, result, mapOf(
                "exitCode" to response.exitCode,
                "stdout" to response.out,
                "stderr" to response.err,
            ))
        } catch (e: YoutubeDL.CanceledException) {
            // Watchdog destroyed the process after the timeout elapsed.
            replyOnce(replied, result, mapOf(
                "exitCode" to -2,
                "stdout" to "",
                "stderr" to "yt-dlp command timed out.",
            ))
        } catch (e: Exception) {
            watchdog.cancel()
            replyOnce(replied, result, mapOf(
                "exitCode" to -3,
                "stdout" to "",
                "stderr" to (e.message ?: "yt-dlp execution failed."),
            ))
        }
    }

    private fun replyOnce(
        replied: AtomicBoolean,
        result: MethodChannel.Result,
        payload: Map<String, Any?>,
    ) {
        if (replied.compareAndSet(false, true)) {
            mainHandler.post { result.success(payload) }
        }
    }

    private fun replyError(
        replied: AtomicBoolean,
        result: MethodChannel.Result,
        code: String,
        message: String?,
    ) {
        if (replied.compareAndSet(false, true)) {
            mainHandler.post { result.error(code, message, null) }
        }
    }

    fun dispose() {
        scope.coroutineContext.cancelChildren()
    }
}
