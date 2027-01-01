package com.example.pilinara

import android.content.Context
import android.media.MediaFormat
import android.media.audiofx.LoudnessEnhancer
import android.os.Handler
import androidx.media3.common.C
import androidx.media3.common.ColorInfo
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.MediaFormatUtil
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DecoderReuseEvaluation
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.FormatHolder
import androidx.media3.exoplayer.Renderer
import androidx.media3.exoplayer.mediacodec.MediaCodecAdapter
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.video.MediaCodecVideoRenderer
import androidx.media3.exoplayer.video.VideoRendererEventListener
import java.nio.ByteBuffer
import kotlin.math.log10
import kotlin.math.roundToInt

@UnstableApi
internal fun Format.pixelColor(): String = when {
    sampleMimeType == MimeTypes.VIDEO_DOLBY_VISION ||
        codecs?.lowercase()?.let { it.startsWith("dvh") || it.startsWith("dva") } == true ->
        "Dolby Vision"
    colorInfo?.colorTransfer == C.COLOR_TRANSFER_HLG -> "HLG"
    colorInfo?.colorTransfer == C.COLOR_TRANSFER_ST2084 -> "PQ"
    colorInfo?.hdrStaticInfo?.any { it.toInt() != 0 } == true -> "HDR"
    else -> "sdr"
}

internal fun Format.exceedsPixelLimits(): Boolean =
    maxOf(width, height) > 1920 || minOf(width, height) > 1080 || frameRate > 60.5f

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
            // Compare the original frame timestamp against a local scheduling
            // position only. Never change the audio clock, media PTS or seeks.
            override fun processOutputBuffer(
                positionUs: Long,
                elapsedRealtimeUs: Long,
                codec: MediaCodecAdapter?,
                buffer: ByteBuffer?,
                bufferIndex: Int,
                bufferFlags: Int,
                sampleCount: Int,
                bufferPresentationTimeUs: Long,
                isDecodeOnlyBuffer: Boolean,
                isLastBuffer: Boolean,
                format: Format
            ): Boolean = super.processOutputBuffer(
                framePositionUs(positionUs, isLastBuffer),
                elapsedRealtimeUs, codec, buffer, bufferIndex, bufferFlags, sampleCount,
                bufferPresentationTimeUs, isDecodeOnlyBuffer, isLastBuffer, format
            )

            private fun framePositionUs(positionUs: Long, last: Boolean): Long {
                val offset = delayUs
                if (offset == 0L || getState() != Renderer.STATE_STARTED) return positionUs
                val start = maxOf(getOutputStreamStartPositionUs(), getLastResetPositionUs())
                if (positionUs <= start) return positionUs
                // A positive audio delay presents the video earlier.
                if (offset > 0L) return positionUs + offset

                // A late picture must be able to drain before the audio clock
                // stops. Use the last queued PTS, or the period end converted
                // to renderer time. Do not hold the last frame of a live feed.
                val lastPts = getLastBufferInStreamPresentationTimeUs()
                val duration = getStreamEndPositionUs()
                val origin = getOutputStreamOffsetUs()
                val remaining = when {
                    last -> 0L
                    lastPts != C.TIME_UNSET -> lastPts - positionUs
                    duration >= 0L && origin != C.TIME_UNSET && origin == getStreamOffsetUs() ->
                        duration - (positionUs - origin)
                    hasReadStreamToEnd() -> 0L
                    else -> Long.MAX_VALUE
                }
                val lag = minOf(-offset, remaining.coerceAtLeast(0L))
                return maxOf(start, positionUs - lag)
            }

            override fun onInputFormatChanged(formatHolder: FormatHolder): DecoderReuseEvaluation? {
                checkVideo(requireNotNull(formatHolder.format))
                return super.onInputFormatChanged(formatHolder)
            }

            override fun onOutputFormatChanged(format: Format, mediaFormat: MediaFormat?) {
                // Some streams only identify their transfer function after
                // decoding. Inspect it before the first output buffer is released.
                if (mediaFormat != null) {
                    val color = ColorInfo.Builder()
                    val transfer = MediaFormatUtil.getInteger(
                        mediaFormat, MediaFormat.KEY_COLOR_TRANSFER, Format.NO_VALUE
                    )
                    if (transfer == C.COLOR_TRANSFER_HLG || transfer == C.COLOR_TRANSFER_ST2084) {
                        color.setColorTransfer(transfer)
                    }
                    // Read a duplicate so the codec keeps its original position.
                    mediaFormat.getByteBuffer(MediaFormat.KEY_HDR_STATIC_INFO)?.duplicate()?.let {
                        val data = ByteArray(it.remaining())
                        it.get(data)
                        color.setHdrStaticInfo(data)
                    }
                    // Match Media3's inclusive visible crop. For example a
                    // 1920 x 1088 decode buffer may contain only 1080 visible rows.
                    fun dimension(key: String) = MediaFormatUtil.getInteger(
                        mediaFormat, key, Format.NO_VALUE
                    )
                    val left = dimension("crop-left")
                    val top = dimension("crop-top")
                    val right = dimension("crop-right")
                    val bottom = dimension("crop-bottom")
                    val cropped = left >= 0 && top >= 0 && right >= left && bottom >= top
                    val width = if (cropped) right - left + 1 else dimension(MediaFormat.KEY_WIDTH)
                    val height = if (cropped) bottom - top + 1 else dimension(MediaFormat.KEY_HEIGHT)
                    val fps = MediaFormatUtil.getFloatFromIntOrFloat(
                        mediaFormat, MediaFormat.KEY_FRAME_RATE, format.frameRate
                    )
                    checkVideo(format.buildUpon()
                        .setColorInfo(color.build())
                        .setWidth(if (width > 0) width else format.width)
                        .setHeight(if (height > 0) height else format.height)
                        .setFrameRate(if (fps > 0) fps else format.frameRate)
                        .build())
                }
                super.onOutputFormatChanged(format, mediaFormat)
            }

            private fun checkVideo(f: Format) {
                if (f.pixelColor() != "sdr" || f.exceedsPixelLimits()) {
                    throw createRendererException(
                        IllegalArgumentException("Unsupported video format"),
                        f,
                        PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED
                    )
                }
            }
        })
    }

    @Volatile var delayUs = 0L
    private var gain = 1f
    private var session = 0
    private var effect: LoudnessEnhancer? = null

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
