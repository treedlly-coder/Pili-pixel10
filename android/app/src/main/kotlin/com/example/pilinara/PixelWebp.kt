package com.example.pilinara

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

/** Still frames only. One background export per engine; no second playback core. */
internal class PixelWebp(messenger: BinaryMessenger, private val cache: File) {
    private val channel = MethodChannel(messenger, "PiliPixel/webp")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    @Volatile private var active: Job? = null

    private class Job(val id: String, val answer: MethodChannel.Result) {
        @Volatile var cancelled = false
            private set

        fun cancel() {
            if (cancelled) return
            cancelled = true
            // Extraction may block in Android. Release the UI immediately.
            answer.success(null)
        }
    }

    init {
        channel.setMethodCallHandler { call, answer ->
            val id = call.argument<String>("id")
            when (call.method) {
                "cancel" -> {
                    active?.takeIf { it.id == id }?.let {
                        // A retry may queue behind an Android read in progress.
                        // The old completion is fenced by identity on the main looper.
                        active = null
                        it.cancel()
                    }
                    answer.success(null)
                }
                "export" -> {
                    val url = call.argument<String>("url").orEmpty()
                    val uri = Uri.parse(url)
                    val start = call.argument<Number>("start")?.toLong() ?: -1L
                    val end = call.argument<Number>("end")?.toLong() ?: -1L
                    val quality = call.argument<Int>("quality") ?: 80
                    val ua = call.argument<String>("userAgent").orEmpty()
                    if (active != null || id.isNullOrEmpty() || uri.scheme != "https" ||
                        uri.host.isNullOrEmpty() || uri.userInfo != null || uri.fragment != null ||
                        start < 0 || end <= start || end > Long.MAX_VALUE / 1000L ||
                        end - start > 12_000L || quality !in 1..100 ||
                        ua.any { it == '\r' || it == '\n' }) {
                        answer.success(null)
                        return@setMethodCallHandler
                    }
                    val job = Job(id, answer)
                    active = job
                    worker.execute {
                        val saved = render(job, url, ua, start, end, quality)
                        main.post {
                            if (active !== job || job.cancelled) saved?.delete()
                            if (active === job) {
                                active = null
                                if (!job.cancelled) answer.success(saved?.absolutePath)
                            }
                        }
                    }
                }
                else -> answer.notImplemented()
            }
        }
    }

    private fun render(job: Job, url: String, ua: String, start: Long, end: Long, quality: Int): File? {
        var target: File? = null
        var complete = false
        try {
            if (job.cancelled) return null
            val temp = File.createTempFile("pixel-clip-", ".webp", cache)
            target = temp
            MediaMetadataRetriever().use { source ->
                source.setDataSource(url, mapOf("Referer" to "https://www.bilibili.com/", "User-Agent" to ua))
                val width = source.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull()
                val height = source.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull()
                val edge = maxOf(width ?: 1920, height ?: 1920).coerceIn(1, 1920)
                WebpFrames(temp).use { frames ->
                    val encoded = ByteArrayOutputStream()
                    val count = ((end - start + 99) / 100).toInt()
                    for (index in 0 until count) {
                        if (job.cancelled) return null
                        val t = start + (end - start) * index / count
                        val next = start + (end - start) * (index + 1) / count
                        val image = source.getScaledFrameAtTime(
                            t * 1000L, MediaMetadataRetriever.OPTION_CLOSEST, edge, edge
                        ) ?: return null
                        try {
                            if (job.cancelled) return null
                            encoded.reset()
                            image.setHasAlpha(false)
                            if (!image.compress(Bitmap.CompressFormat.WEBP_LOSSY, quality, encoded)) return null
                            frames.append(encoded.toByteArray(), (next - t).toInt())
                        } finally {
                            image.recycle()
                        }
                        main.post {
                            if (active === job && !job.cancelled) {
                                channel.invokeMethod("progress", mapOf("id" to job.id,
                                    "value" to (index + 1).toDouble() / count))
                            }
                        }
                    }
                }
            }
            complete = !job.cancelled
            return if (complete) temp else null
        } catch (_: Exception) {
            // Do not leak signed URLs through platform errors.
            return null
        } finally {
            if (!complete) target?.delete()
        }
    }

    fun release() {
        channel.setMethodCallHandler(null)
        active?.cancel()
        active = null
        worker.shutdownNow()
    }
}
