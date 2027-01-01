package com.example.pilinara

import android.content.Context
import android.media.audiofx.LoudnessEnhancer
import android.os.Handler
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DecoderReuseEvaluation
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.FormatHolder
import androidx.media3.exoplayer.Renderer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.video.MediaCodecVideoRenderer
import androidx.media3.exoplayer.video.VideoRendererEventListener
import kotlin.math.log10
import kotlin.math.roundToInt

@UnstableApi
internal fun Format.pixelColor(): String = when {
    sampleMimeType == MimeTypes.VIDEO_DOLBY_VISION ||
        codecs?.lowercase()?.let { it.startsWith("dvh") || it.startsWith("dva") } == true ->
        "Dolby Vision"
    colorInfo?.colorTransfer == C.COLOR_TRANSFER_HLG -> "HLG"
    colorInfo?.colorTransfer == C.COLOR_TRANSFER_ST2084 -> "PQ"
    colorInfo?.hdrStaticInfo != null -> "HDR"
    else -> "sdr"
}

@UnstableApi
internal class PixelMedia3Renderers(context: Context) : DefaultRenderersFactory(context) {
    // Validate each actual format, including adaptive switches, before the
    // renderer configures a codec. Server metadata alone is insufficient.
    override fun buildVideoRenderers(
        context: Context,
        extensionRendererMode: Int,
        mediaCodecSelector: MediaCodecSelector,
        enableDecoderFallback: Boolean,
        eventHandler: Handler,
        eventListener: VideoRendererEventListener,
        allowedVideoJoiningTimeMs: Long,
        out: ArrayList<Renderer>
    ) {
        val builder = MediaCodecVideoRenderer.Builder(context)
            .setCodecAdapterFactory(getCodecAdapterFactory())
            .setMediaCodecSelector(mediaCodecSelector)
            .setAllowedJoiningTimeMs(allowedVideoJoiningTimeMs)
            .setEnableDecoderFallback(enableDecoderFallback)
            .setEventHandler(eventHandler)
            .setEventListener(eventListener)
        out.add(object : MediaCodecVideoRenderer(builder) {
            override fun onInputFormatChanged(formatHolder: FormatHolder): DecoderReuseEvaluation? {
                val f = requireNotNull(formatHolder.format)
                if (f.pixelColor() != "sdr" || maxOf(f.width, f.height) > 1920 ||
                    minOf(f.width, f.height) > 1080 || f.frameRate > 60.5f) {
                    throw createRendererException(
                        IllegalArgumentException("Unsupported video format"),
                        f,
                        PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED
                    )
                }
                return super.onInputFormatChanged(formatHolder)
            }
        })
    }

    /**
     * The video renderer follows the audio clock. Offset only its reported time,
     * never the samples, output device or global volume. A positive delay means
     * the video leads the sound. Use the real clock while draining the last frame.
     */
    @Volatile var delayUs = 0L
    private var gain = 1f
    private var session = 0
    private var effect: LoudnessEnhancer? = null

    override fun buildAudioSink(
        context: Context,
        enableFloatOutput: Boolean,
        enableAudioOutputPlaybackParams: Boolean
    ): AudioSink? {
        val output = super.buildAudioSink(context, enableFloatOutput, enableAudioOutputPlaybackParams)
            ?: return null
        return object : ForwardingAudioSink(output) {
            override fun getCurrentPositionUs(sourceEnded: Boolean): Long {
                val clock = super.getCurrentPositionUs(sourceEnded)
                if (sourceEnded || clock == AudioSink.CURRENT_POSITION_NOT_SET) return clock
                return clock + delayUs
            }
        }
    }

    fun volume(value: Float, sessionId: Int) {
        gain = value
        bind(sessionId)
    }

    fun bind(sessionId: Int) {
        if (session != sessionId || gain <= 1f) release()
        session = sessionId
        if (gain <= 1f || session <= 0) return
        // Only boost this player's session. Some routes cannot attach an
        // effect; in that case leave unity gain and never raise system volume.
        try {
            val current = effect ?: LoudnessEnhancer(session).also { effect = it }
            current.setTargetGain((2000 * log10(gain.toDouble())).roundToInt())
            current.setEnabled(true)
        } catch (_: RuntimeException) {
            release()
        }
    }

    fun release() {
        runCatching { effect?.release() }
        effect = null
        session = 0
    }
}
