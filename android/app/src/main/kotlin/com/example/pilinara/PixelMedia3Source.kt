package com.example.pilinara

import android.content.Context
import android.net.Uri
import android.security.NetworkSecurityPolicy
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlaybackException
import androidx.media3.exoplayer.LoadControl
import androidx.media3.exoplayer.source.ConcatenatingMediaSource2
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.MergingMediaSource
import androidx.media3.exoplayer.upstream.DefaultAllocator
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy
import io.flutter.plugin.common.MethodCall
import java.io.File
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import javax.net.ssl.SSLException

internal fun MethodCall.number(key: String, fallback: Int = 0): Int =
    argument<Number>(key)?.toInt() ?: fallback

/** Per-source read-ahead limits may change on a reused, already warm player. */
@UnstableApi
internal class PixelMedia3Buffer(
    call: MethodCall,
    private val pool: DefaultAllocator = DefaultAllocator(true, C.DEFAULT_BUFFER_SEGMENT_SIZE)
) : DefaultLoadControl(
    // Inherit the PlayerId callbacks. Kotlin interface delegation can fall
    // through to the throwing legacy Java defaults even during construction.
    pool,
    1500, 1500, 600_000, 600_000,  // minimum / maximum, remote and local
    300, 300, 800, 800,            // initial / rebuffer, remote and local
    128 * 1024 * 1024, true, true,
    call.number("backMs").coerceIn(0, 30_000), false
) {
    private val initialBytes = call.number("bufferBytes", 4 * 1024 * 1024)
    private val initialMs = call.number("bufferMs", 16_000)
    @Volatile private var bytes = initialBytes
    @Volatile private var aheadUs = initialMs * 1000L

    fun configure(call: MethodCall) {
        bytes = call.number("bufferBytes", initialBytes).coerceIn(512 * 1024, 128 * 1024 * 1024)
        val ms = call.number("bufferMs", initialMs)
        aheadUs = if (ms <= 0) Long.MAX_VALUE else ms.coerceIn(1500, 600_000) * 1000L
    }

    override fun shouldContinueLoading(parameters: LoadControl.Parameters): Boolean {
        if (!super.shouldContinueLoading(parameters)) return false
        // Allow a minimum playable window even on a very high bitrate stream.
        // A byte cap must never prevent either half of a split stream starting.
        val us = parameters.bufferedDurationUs
        if (us < (1_500_000L * maxOf(1f, parameters.playbackSpeed)).toLong()) return true
        return us < aheadUs && pool.totalBytesAllocated < bytes
    }
}

@UnstableApi
internal class PixelMedia3Source(context: Context, call: MethodCall) {
    val seq = requireNotNull(call.argument<Number>("seq")).toLong()
    val live = call.argument<Boolean>("live") == true
    private val video = uri(requireNotNull(call.argument<String>("video")))
    private val videoUrls = mutableSetOf(video)
    private val audio = call.argument<String>("audio")?.takeIf { it.isNotBlank() }?.let { uri(it) }
    val source: MediaSource

    init {
        val headers = mutableMapOf<String, String>()
        for ((key, value) in call.argument<Map<*, *>>("headers").orEmpty()) {
            if (key is String && value is String &&
                key.lowercase() in setOf("user-agent", "referer", "origin", "accept") &&
                '\n' !in value && '\r' !in value) {
                headers[key] = value
            }
        }
        // DefaultHttpDataSource generates the correct Range for each seek.
        val http = DefaultHttpDataSource.Factory()
            .setConnectTimeoutMs(8000)
            .setReadTimeoutMs(8000)
            .setDefaultRequestProperties(headers)
        val factory = DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http))
            .setLoadErrorHandlingPolicy(object : DefaultLoadErrorHandlingPolicy() {
                override fun getRetryDelayMsFor(info: LoadErrorHandlingPolicy.LoadErrorInfo): Long {
                    // Let the application refresh expired addresses immediately.
                    val refusal = info.exception as? HttpDataSource.InvalidResponseCodeException
                    if (refusal != null && refusal.responseCode >= 400) return C.TIME_UNSET
                    if (info.exception is HttpDataSource.HttpDataSourceException && info.errorCount > 1) {
                        return C.TIME_UNSET
                    }
                    return super.getRetryDelayMsFor(info)
                }
            })
        fun track(url: Uri): MediaSource {
            val item = MediaItem.Builder().setMediaId(seq.toString()).setUri(url)
            if (url.path?.endsWith(".m3u8", ignoreCase = true) == true) {
                item.setMimeType(MimeTypes.APPLICATION_M3U8)
            }
            return factory.createMediaSource(item.build())
        }
        val segments = call.argument<List<Map<*, *>>>("segments").orEmpty()
        source = when {
            segments.size > 1 -> {
                // Legacy durl responses are sequential progressive files. Their
                // declared durations let a resume seek reach any segment.
                require(!live && audio == null)
                val concat = ConcatenatingMediaSource2.Builder()
                    .setMediaItem(MediaItem.Builder().setMediaId(seq.toString()).setUri(video).build())
                for (part in segments) {
                    val duration = (part["ms"] as Number).toLong()
                    require(duration > 0L)
                    val url = uri(part["url"] as String)
                    videoUrls.add(url)
                    concat.add(track(url), duration)
                }
                concat.build()
            }
            // The DASH API returns independently signed direct URLs, not an MPD.
            audio != null -> MergingMediaSource(track(video), track(audio))
            else -> track(video)
        }
    }

    private fun uri(address: String): Uri {
        require(address.isNotBlank())
        if (address.startsWith('/')) return Uri.fromFile(File(address))
        val parsed = Uri.parse(address).normalizeScheme()
        return when (parsed.scheme) {
            "http" -> {
                val host = parsed.host.orEmpty()
                // Only the isolated smoke manifest permits these cleartext fixtures.
                val fixture = (host == "127.0.0.1" || host == "10.0.2.2") &&
                    NetworkSecurityPolicy.getInstance().isCleartextTrafficPermitted(host)
                if (fixture) parsed else parsed.buildUpon().scheme("https").build()
            }
            "https", "file", "content" -> parsed
            else -> throw IllegalArgumentException("Unsupported media scheme")
        }
    }

    /** A URL may contain signed parameters. Send only fixed categories to Dart. */
    fun failure(error: PlaybackException): Pair<String, String?> {
        val causes = generateSequence<Throwable>(error) { it.cause }.take(10).toList()
        val network = causes.filterIsInstance<HttpDataSource.HttpDataSourceException>().firstOrNull()
        val code = (network as? HttpDataSource.InvalidResponseCodeException)?.responseCode
        val format = (error as? ExoPlaybackException)?.rendererFormat
        val mime = format?.sampleMimeType
        val url = network?.dataSpec?.uri
        val track = when {
            mime?.startsWith("audio/") == true -> "音频"
            mime?.startsWith("video/") == true -> "视频"
            url == null -> null
            url == audio && url !in videoUrls -> "音频"
            url != audio && url in videoUrls -> "视频"
            else -> null
        }
        val reason = when {
            code != null -> "HTTP $code"
            format != null && track == "视频" && format.pixelColor() != "sdr" -> "unsupported HDR"
            format != null && track == "视频" && format.exceedsPixelLimits() ->
                "unsupported size or frame rate"
            causes.any { it is SSLException } -> "TLS handshake failed"
            causes.any { it is SocketTimeoutException } ||
                error.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT ->
                "connection timeout"
            causes.any { it is UnknownHostException } -> "resolve failed"
            error.errorCode == PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND -> "failed to open file"
            error.errorCode == PlaybackException.ERROR_CODE_IO_NO_PERMISSION -> "failed to open protected file"
            error.errorCode == PlaybackException.ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE ->
                "failed to open media position"
            network != null || error.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED ->
                "network connection failed"
            error.errorCode in 3000..3999 -> "demux invalid data"
            error.errorCode in 4000..4999 -> "MediaCodec decoder failed"
            error.errorCode in 5000..5999 -> "AudioTrack output failed"
            else -> "failed to open"
        }
        return reason to track
    }
}
