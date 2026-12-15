package com.revolvix.music

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

/**
 * Platform-boundary adapter resolving YouTube stream URLs via a direct InnerTube
 * POST using the VISIONOS client identity (X-YouTube-Client-Name: 101), which
 * returns direct googlevideo.com URLs without a PO token.
 *
 * Mirrors Obsidian Music's YouTubeInnertubeResolver: a cached visitor token is
 * fetched from youtubei/v1/visitor_id (30-minute TTL) and replayed as
 * context.client.visitorData on each player request. The player response is
 * accepted only when playabilityStatus.status == "OK"; audio candidates come
 * from streamingData.adaptiveFormats with the stub contentLength filter applied,
 * ranked by bitrate (opus preferred on ties). Playback must send the VISIONOS
 * User-Agent, returned to Dart alongside the URL.
 *
 * Implemented on java.net.HttpURLConnection so the platform layer adds no new
 * dependency beyond the vendored yt-dlp engine.
 */
class YouTubeResolverBridge(@Suppress("unused") private val context: Context) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val scope = CoroutineScope(Dispatchers.IO)

    companion object {
        private const val CLIENT_NAME = "VISIONOS"
        private const val CLIENT_ID = "101"
        private const val CLIENT_VERSION = "0.1"
        private const val BASE_URL = "https://www.youtube.com/youtubei/v1/"
        private const val CONSENT_COOKIE = "SOCS=CAI"
        private const val VISITOR_TTL_MS = 30L * 60L * 1000L
        private const val CONNECT_TIMEOUT_MS = 12_000
        private const val READ_TIMEOUT_MS = 20_000

        private val VISIONOS_USER_AGENT =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 " +
                "(KHTML, like Gecko) Version/18.0 Safari/605.1.15"

        private val VIDEO_ID_REGEX = Regex("^[A-Za-z0-9_-]{11}$")

        @Volatile private var cachedVisitorData: String? = null
        @Volatile private var visitorFetchedAtMs = 0L
        private val visitorLock = ReentrantLock()
    }

    fun handleMethod(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "resolve") {
            replyError(AtomicBoolean(false), result, "NOT_IMPLEMENTED", null)
            return
        }
        val videoId = call.argument<String>("videoId")?.trim()
        if (videoId == null || !VIDEO_ID_REGEX.matches(videoId)) {
            replyError(AtomicBoolean(false), result, "INVALID_ARGS", "videoId missing or malformed")
            return
        }
        scope.launch {
            val replied = AtomicBoolean(false)
            try {
                val streamUrl = resolve(videoId)
                if (streamUrl != null) {
                    replyOnce(
                        replied,
                        result,
                        mapOf("url" to streamUrl, "userAgent" to VISIONOS_USER_AGENT),
                    )
                } else {
                    replyError(replied, result, "RESOLVE_FAILED", "Could not resolve stream")
                }
            } catch (e: Exception) {
                replyError(replied, result, "RESOLVE_ERROR", e.message ?: "resolve failed")
            }
        }
    }

    /** Returns the best direct audio stream URL, or null when unresolvable. */
    private fun resolve(videoId: String): String? {
        val visitorData = fetchOrReuseVisitorData()
        val payload = buildPlayerPayload(videoId, visitorData)
        val body = postJson("${BASE_URL}player?prettyPrint=false", payload) ?: return null
        return parsePlayerResponse(body)
    }

    /**
     * Fetches a visitor token from youtubei/v1/visitor_id and caches it for
     * [VISITOR_TTL_MS]; failures leave the cache untouched and resolve() proceeds
     * without a token, exactly like the reference implementation.
     */
    private fun fetchOrReuseVisitorData(): String? {
        val now = System.currentTimeMillis()
        cachedVisitorData?.takeIf { it.isNotBlank() && now - visitorFetchedAtMs < VISITOR_TTL_MS }
            ?.let { return it }
        visitorLock.withLock {
            val lockedNow = System.currentTimeMillis()
            cachedVisitorData?.takeIf { it.isNotBlank() && lockedNow - visitorFetchedAtMs < VISITOR_TTL_MS }
                ?.let { return it }
            try {
                val payload = JSONObject()
                    .put(
                        "context",
                        JSONObject().put(
                            "client",
                            JSONObject()
                                .put("clientName", CLIENT_NAME)
                                .put("clientVersion", CLIENT_VERSION)
                                .put("hl", "en")
                                .put("gl", "US"),
                        ),
                    )
                    .toString()
                val body = postJson("${BASE_URL}visitor_id?prettyPrint=false", payload) ?: return null
                val visitorData = JSONObject(body)
                    .optJSONObject("responseContext")
                    ?.optString("visitorData")
                    ?.takeIf { it.isNotBlank() }
                if (visitorData != null) {
                    cachedVisitorData = visitorData
                    visitorFetchedAtMs = lockedNow
                }
                return visitorData
            } catch (_: Exception) {
                return null
            }
        }
    }

    private fun buildPlayerPayload(videoId: String, visitorData: String?): String {
        val client = JSONObject()
            .put("clientName", CLIENT_NAME)
            .put("clientVersion", CLIENT_VERSION)
            .put("hl", "en")
            .put("gl", "US")
            .put("deviceMake", "Apple")
            .put("deviceModel", "RealityDevice14,1")
            .put("osName", "visionOS")
            .put("osVersion", "2.0")
        if (!visitorData.isNullOrBlank()) {
            client.put("visitorData", visitorData)
        }
        return JSONObject()
            .put("context", JSONObject().put("client", client))
            .put("videoId", videoId)
            .put("contentCheckOk", true)
            .put("racyCheckOk", true)
            .toString()
    }

    /**
     * Extracts the highest-bitrate audio candidate from streamingData.adaptiveFormats.
     * Requires playabilityStatus "OK"; skips entries without a URL and stub
     * contentLength bodies; prefers opus (webm) on bitrate ties.
     */
    private fun parsePlayerResponse(body: String): String? {
        val json = try {
            JSONObject(body)
        } catch (_: Exception) {
            return null
        }
        val playability = json.optJSONObject("playabilityStatus")?.optString("status")
        if (playability != "OK") return null

        val durationSec = json.optJSONObject("videoDetails")
            ?.optString("lengthSeconds")?.toIntOrNull()?.takeIf { it > 0 }

        val formats = json.optJSONObject("streamingData")
            ?.optJSONArray("adaptiveFormats")
            ?: return null

        var bestUrl: String? = null
        var bestBitrate = -1
        var bestOpus = false
        for (i in 0 until formats.length()) {
            val format = formats.optJSONObject(i) ?: continue
            val url = format.optString("url").takeIf { it.isNotBlank() } ?: continue
            val mime = format.optString("mimeType")
            if (!mime.startsWith("audio/", ignoreCase = true)) continue
            val contentLength = format.optLong("contentLength", -1L)
            if (isStubContentLength(durationSec, contentLength)) continue
            var bitrate = format.optInt("averageBitrate", 0)
            if (bitrate <= 0) bitrate = format.optInt("bitrate", 0)
            if (bitrate <= 0) bitrate = 128_000
            val opus = mime.contains("opus", ignoreCase = true) ||
                mime.contains("webm", ignoreCase = true)
            if (bitrate > bestBitrate || (bitrate == bestBitrate && opus && !bestOpus)) {
                bestUrl = url
                bestBitrate = bitrate
                bestOpus = opus
            }
        }
        return bestUrl
    }

    /**
     * The reference implementation's stub filter: for a track of at least 30
     * seconds, a contentLength between 1 byte and 1.5 kB per second is a
     * placeholder, not real audio.
     */
    private fun isStubContentLength(durationSec: Int?, contentLength: Long): Boolean {
        val duration = durationSec ?: return false
        if (contentLength < 1) return false
        return contentLength < duration * 1500L
    }

    private fun postJson(url: String, payload: String): String? {
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(url).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = CONNECT_TIMEOUT_MS
                readTimeout = READ_TIMEOUT_MS
                useCaches = false
                instanceFollowRedirects = true
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty("User-Agent", VISIONOS_USER_AGENT)
                setRequestProperty("Cookie", CONSENT_COOKIE)
                setRequestProperty("X-YouTube-Client-Name", CLIENT_ID)
                setRequestProperty("X-YouTube-Client-Version", CLIENT_VERSION)
            }
            connection.outputStream.use { out ->
                out.write(payload.toByteArray(Charsets.UTF_8))
                out.flush()
            }
            val code = connection.responseCode
            if (code < 200 || code >= 300) return null
            connection.inputStream.bufferedReader(Charsets.UTF_8)?.use { it.readText() }
        } catch (_: IOException) {
            null
        } finally {
            connection?.disconnect()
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
}
