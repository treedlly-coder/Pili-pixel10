package com.example.pilinara

import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.PixelCopy
import android.view.Surface
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DecoderReuseEvaluation
import androidx.media3.exoplayer.ExoPlaybackException
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread

/** One bridge per Flutter engine. All player calls and replies run on the main looper. */
@androidx.annotation.OptIn(UnstableApi::class)
internal class PixelMedia3(binding: FlutterPlugin.FlutterPluginBinding) {
    private val context = binding.applicationContext
    private val channel = MethodChannel(binding.binaryMessenger, "PiliPixel/media3")
    private val textures = binding.textureRegistry
    private val sessions = mutableMapOf<Long, Session>()
    private val main = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                val id = requireNotNull(call.argument<Number>("id")).toLong()
                when (call.method) {
                    "create" -> {
                        check(id !in sessions)
                        val session = Session(id, call)
                        sessions[id] = session
                        result.success(session.textureId)
                    }
                    "dispose" -> {
                        sessions.remove(id)?.release()
                        result.success(null)
                    }
                    else -> sessions.getValue(id).command(call, result)
                }
            } catch (error: Exception) {
                // Only symbols, never native error messages or media URLs.
                val cause = error.cause ?: error
                val site = cause.stackTrace.firstOrNull()
                result.error("media3", "Media3 ${call.method} failed",
                    "${cause.javaClass.simpleName} ${site?.className}.${site?.methodName}")
            }
        }
    }

    fun close() {
        runCatching { channel.setMethodCallHandler(null) }
        sessions.values.forEach { it.release() }
        sessions.clear()
    }

    private inner class Session(private val id: Long, create: MethodCall) :
        Player.Listener, TextureRegistry.SurfaceProducer.Callback, Runnable {
        private val renderers = PixelMedia3Renderers(context).apply { setEnableDecoderFallback(true) }
        private val buffer = PixelMedia3Buffer(create)
        private val producer = textures.createSurfaceProducer()
        private lateinit var player: ExoPlayer
        val textureId: Long
        private var active: PixelMedia3Source? = null
        private var openedAt = 0L
        private var width = 0
        private var height = 0
        private var decoder: String? = null
        private var firstFrame = false
        private var copying = false
        private var surface: Surface? = null
        private var released = false

        init {
            // A failed constructor never enters sessions, so it must clean up here.
            try {
                textureId = producer.id()
                producer.setSize(320, 180)
                player = ExoPlayer.Builder(context, renderers).setLoadControl(buffer).build()
                producer.setCallback(this)
                listen()
            } catch (failure: Throwable) {
                release()
                throw failure
            }
        }

        private fun listen() {
            player.addListener(this)
            player.addAnalyticsListener(object : AnalyticsListener {
                override fun onVideoInputFormatChanged(
                    eventTime: AnalyticsListener.EventTime,
                    format: Format,
                    decoderReuseEvaluation: DecoderReuseEvaluation?
                ) {
                    val source = active ?: return
                    if (width != 0 || format.width <= 0 || format.height <= 0) return
                    val timeline = eventTime.timeline
                    if (eventTime.windowIndex !in 0 until timeline.windowCount) return
                    val item = timeline.getWindow(eventTime.windowIndex, Timeline.Window()).mediaItem
                    if (item.mediaId != source.seq.toString()) return
                    // Size the texture before a paused preview submits its only frame.
                    // The actual output-size callback can still refine these dimensions.
                    if (format.rotationDegrees == 90 || format.rotationDegrees == 270) {
                        resize(format.height, format.width)
                    } else {
                        resize(format.width, format.height)
                    }
                }

                override fun onVideoDecoderInitialized(
                    eventTime: AnalyticsListener.EventTime,
                    decoderName: String,
                    initializedTimestampMs: Long,
                    initializationDurationMs: Long
                ) {
                    if (active != null && initializedTimestampMs >= openedAt) {
                        decoder = decoderName
                        push()
                    }
                }

                override fun onRenderedFirstFrame(
                    eventTime: AnalyticsListener.EventTime,
                    output: Any,
                    renderTimeMs: Long
                ) {
                    if (firstFrame || active == null || renderTimeMs < openedAt ||
                        output !== surface) return
                    firstFrame = true
                    push(mapOf("firstFrame" to true))
                }
            })
        }

        fun command(call: MethodCall, result: MethodChannel.Result) {
            when (call.method) {
                "open" -> {
                    stop()
                    val next = PixelMedia3Source(context, call)
                    buffer.configure(call)
                    openedAt = SystemClock.elapsedRealtime()
                    active = next
                    onSurfaceAvailable()
                    val start = if (next.live) C.TIME_UNSET else
                        call.argument<Number>("startMs")?.toLong()?.coerceAtLeast(0L) ?: 0L
                    player.setMediaSource(next.source, start)
                    player.playWhenReady = call.argument<Boolean>("play") == true
                    player.prepare()
                }
                "play" -> {
                    if (player.playbackState == Player.STATE_ENDED) player.seekToDefaultPosition()
                    player.play()
                }
                "pause" -> player.pause()
                "seek" -> player.seekTo(requireNotNull(call.argument<Number>("ms")).toLong().coerceAtLeast(0))
                "rate" -> player.setPlaybackSpeed(
                    requireNotNull(call.argument<Number>("value")).toFloat().coerceIn(0.25f, 4f)
                )
                "volume" -> {
                    val gain = requireNotNull(call.argument<Number>("value")).toFloat().coerceIn(0f, 3f)
                    player.volume = gain.coerceAtMost(1f)
                    renderers.volume(gain, player.audioSessionId)
                }
                "delay" -> renderers.delayUs = call.number("ms").coerceIn(-1000, 1000) * 1000L
                "screenshot" -> return screenshot(result)
                else -> return result.notImplemented()
            }
            result.success(null)
        }

        private fun invalidateFrame() {
            if (!firstFrame) return
            firstFrame = false
            push(mapOf("firstFrame" to false))
        }

        override fun onSurfaceAvailable() {
            if (released || active == null) return
            val next = producer.surface
            if (next === surface) return
            invalidateFrame()
            // Changing the actual output resets Media3's first-frame release
            // state even while paused. A seek here would discard buffered data.
            player.setVideoSurface(next)
            surface = next
        }

        override fun onSurfaceCleanup() {
            if (surface == null) return
            surface = null
            invalidateFrame()
            if (!released) player.clearVideoSurface()
        }

        override fun onVideoSizeChanged(videoSize: VideoSize) {
            if (active == null || videoSize.width <= 0 || videoSize.height <= 0) return
            // Media3 has already applied rotation on supported Android versions.
            resize(videoSize.width, videoSize.height)
        }

        private fun resize(w: Int, h: Int) {
            if (width == w && height == h) return
            width = w
            height = h
            producer.setSize(width, height)
            // SurfaceProducer can replace the surface when the dimensions change.
            if (surface != null) onSurfaceAvailable()
        }

        override fun onAudioSessionIdChanged(audioSessionId: Int) {
            if (!released) renderers.bind(audioSessionId)
        }

        override fun onEvents(player: Player, events: Player.Events) = push()

        override fun onPlayerError(error: PlaybackException) {
            val current = active ?: return
            val (reason, track) = current.failure(error)
            val fields = mutableMapOf<String, Any>("error" to reason)
            if (track != null) fields["failedTrack"] = track
            (error as? ExoPlaybackException)?.rendererFormat
                ?.takeIf { it.sampleMimeType?.startsWith("video/") == true }
                ?.let { fields.putFormat(it) }
            push(fields)
            active = null
            main.removeCallbacks(this)
        }

        private fun MutableMap<String, Any>.putFormat(format: Format) {
            format.sampleMimeType?.let { this["codec"] = codec(it) }
            this["color"] = format.pixelColor()
            if (format.frameRate > 0) this["fps"] = format.frameRate.toDouble()
            if (format.width > 0 && format.height > 0) {
                this["width"] = format.width
                this["height"] = format.height
            }
        }

        private fun codec(mime: String): String = when (mime) {
            "video/avc" -> "AVC"
            "video/hevc" -> "HEVC"
            "video/av01" -> "AV1"
            "audio/mp4a-latm" -> "AAC"
            else -> mime.substringAfter('/').uppercase()
        }

        override fun run() = push()

        private fun push(extra: Map<String, Any> = emptyMap()) {
            val current = active ?: return
            main.removeCallbacks(this)
            val state = player.playbackState
            // setMediaSource and stop can expose old formats while still idle.
            if (state == Player.STATE_IDLE && "error" !in extra) return
            val ended = state == Player.STATE_ENDED
            val playing = player.playWhenReady && !ended && player.playerError == null
            val buffering = state == Player.STATE_BUFFERING
            val fields = mutableMapOf<String, Any>(
                "id" to id,
                "seq" to current.seq,
                "positionMs" to player.currentPosition.coerceAtLeast(0L),
                "bufferMs" to player.bufferedPosition.coerceAtLeast(0L),
                "playing" to playing,
                "buffering" to buffering,
                "completed" to ended,
                "ready" to (state == Player.STATE_READY)
            )
            if (player.duration >= 0) fields["durationMs"] = player.duration
            // Renderer formats may still refer to the preceding source until
            // the new tracks are selected on the playback thread.
            val tracks = player.currentTracks
            if (tracks.isTypeSelected(C.TRACK_TYPE_VIDEO)) {
                player.videoFormat?.let { fields.putFormat(it) }
            }
            if (width > 0 && height > 0) {
                fields["width"] = width
                fields["height"] = height
            }
            if (tracks.isTypeSelected(C.TRACK_TYPE_AUDIO)) player.audioFormat?.let { audio ->
                audio.sampleMimeType?.let { fields["audioCodec"] = codec(it) }
                if (audio.sampleRate > 0) fields["sampleRate"] = audio.sampleRate
            }
            decoder?.let { fields["decoder"] = it }
            player.videoDecoderCounters?.let {
                it.ensureUpdated()
                fields["dropped"] = it.droppedBufferCount
            }
            fields.putAll(extra)
            channel.invokeMethod("event", fields)
            if (playing || buffering) main.postDelayed(this, 150)
        }

        private fun screenshot(result: MethodChannel.Result) {
            val source = active
            val target = surface
            if (source == null || target == null || !firstFrame || copying || width <= 0 || height <= 0) {
                return result.success(null)
            }
            val image = runCatching {
                Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            }.getOrNull() ?: return result.success(null)
            copying = true
            fun finish(bytes: ByteArray?) {
                copying = false
                image.recycle()
                result.success(if (source === active && surface === target) bytes else null)
            }
            runCatching {
                PixelCopy.request(target, image, { status ->
                    if (status != PixelCopy.SUCCESS || source !== active || surface !== target) {
                        finish(null)
                    } else {
                        // PixelCopy completion and worker startup can fail independently.
                        runCatching {
                            thread(name = "Media3-PNG") {
                                val bytes = runCatching {
                                    ByteArrayOutputStream().use {
                                        if (image.compress(Bitmap.CompressFormat.PNG, 100, it))
                                            it.toByteArray() else null
                                    }
                                }.getOrNull()
                                main.post { finish(bytes) }
                            }
                        }.onFailure { finish(null) }
                    }
                }, main)
            }.onFailure { finish(null) }
        }

        private fun stop() {
            active = null
            main.removeCallbacks(this)
            player.stop()
            player.clearMediaItems()
            onSurfaceCleanup()
            decoder = null
            firstFrame = false
            width = 0
            height = 0
        }

        fun release() {
            if (released) return
            released = true
            active = null
            main.removeCallbacks(this)
            surface = null
            // A detached texture must not prevent the other resources closing.
            runCatching { producer.setCallback(null) }
            if (::player.isInitialized) {
                runCatching { player.removeListener(this) }
                runCatching { player.release() }
            }
            renderers.release()
            runCatching { producer.release() }
        }
    }
}
