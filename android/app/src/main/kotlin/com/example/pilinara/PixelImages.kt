package com.example.pilinara

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileNotFoundException
import java.io.OutputStream
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/** Only the random-named export copies can be granted to another app. */
class PixelImageProvider : FileProvider() {
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw SecurityException("Read only")
        return super.openFile(uri, mode) ?: throw FileNotFoundException("Image unavailable")
    }

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
}

internal object PixelImages {
    private const val MAX_BYTES = 64L * 1024 * 1024
    private const val CACHE = "cached_network_image_ce"
    private val worker = ThreadPoolExecutor(
        1, 1, 30, TimeUnit.SECONDS, ArrayBlockingQueue(4)
    ).apply { allowCoreThreadTimeOut(true) }

    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result, resumed: () -> Boolean) {
        val args = call.arguments as? Map<*, *>
        val path = args?.get("path") as? String
        val action = args?.get("action") as? String
        val save = action == "save"
        val copy = action == "copy"
        val valid = save || ((copy || action == "share") && resumed())
        if (!valid || Build.VERSION.SDK_INT < 29 || path.isNullOrEmpty()) {
            result.success(false)
            return
        }
        val context = activity.applicationContext
        try {
            worker.execute {
                val export = try {
                    prepare(context, path, save)
                } catch (_: Exception) {
                    activity.runOnUiThread { result.success(false) }
                    return@execute
                }
                activity.runOnUiThread {
                    // MediaStore writes are already committed. Never post a clipboard or
                    // chooser action from a detached or no-longer-foreground Activity.
                    val delivered = export == null || (resumed() && !activity.isFinishing &&
                        !activity.isDestroyed && runCatching { export.deliver(activity, copy) }.isSuccess)
                    if (!delivered && export != null) {
                        // A saturated queue falls back to the bounded cleanup below.
                        runCatching { worker.execute { export.file.delete() } }
                    }
                    result.success(delivered)
                }
            }
        } catch (_: RejectedExecutionException) {
            result.success(false)
        }
    }

    private class Export(val file: File, val uri: Uri, val mime: String) {
        fun deliver(activity: Activity, copy: Boolean) {
            val clip = ClipData("PiliPixel", arrayOf(mime), ClipData.Item(uri))
            if (copy) {
                requireNotNull(activity.getSystemService(ClipboardManager::class.java)).setPrimaryClip(clip)
            } else {
                val share = Intent(Intent.ACTION_SEND).apply {
                    type = mime
                    clipData = clip
                    putExtra(Intent.EXTRA_STREAM, uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                activity.startActivity(Intent.createChooser(share, null))
            }
        }
    }

    // Android path_provider can use either app cache location. Accept only direct
    // children of the image cache, never its Hive database or an arbitrary file.
    private fun prepare(context: Context, path: String, save: Boolean): Export? {
        val file = File(path).canonicalFile
        require(file.parentFile == File(context.cacheDir.canonicalFile, CACHE) ||
            file.parentFile == File(context.codeCacheDir.canonicalFile, CACHE))
        require(file.isFile && !file.name.endsWith(".tmp"))
        FileInputStream(file).use { input ->
            val length = input.channel.size()
            require(length in 1L..MAX_BYTES)
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFileDescriptor(input.fd, null, bounds)
            require(bounds.outWidth > 0 && bounds.outHeight > 0)
            val mime = requireNotNull(bounds.outMimeType)
            val ext = when (mime) {
                "image/jpeg" -> "jpg"
                "image/png", "image/webp", "image/gif", "image/avif", "image/heic", "image/heif" -> mime.substringAfter('/')
                else -> error("Unsupported image")
            }
            input.channel.position(0)
            if (save) {
                saveOriginal(context, input, length, mime, ext)
                return null
            }
            val dir = File(context.cacheDir.canonicalFile, "pixel_exports")
            check((dir.mkdirs() || dir.isDirectory) && dir.canonicalFile == dir)
            // Receivers may open a URI after the chooser closes. Retain a bounded
            // set for at most a day, pruning on the next export, not on return.
            val cutoff = System.currentTimeMillis() - TimeUnit.DAYS.toMillis(1)
            var budget = 2 * MAX_BYTES - length
            var slots = 15
            for (old in checkNotNull(dir.listFiles()).sortedByDescending { it.lastModified() }) {
                val size = old.length()
                if (old.lastModified() < cutoff || size > budget || slots == 0) {
                    if (old.delete() || !old.exists()) continue
                }
                // Even an expired file we could not remove counts against both caps.
                check(size <= budget && slots > 0)
                budget -= size
                slots--
            }
            val copy = File.createTempFile("img_", ".$ext", dir)
            try {
                copy.outputStream().use { writeOriginal(input, length, it) }
                val uri = FileProvider.getUriForFile(context, "${context.packageName}.pixel_images", copy)
                return Export(copy, uri, mime)
            } catch (e: Exception) {
                copy.delete()
                throw e
            }
        }
    }

    private fun saveOriginal(context: Context, input: FileInputStream, length: Long, mime: String, ext: String) {
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, "PiliPixel_${System.currentTimeMillis()}.$ext")
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, "Pictures/PiliPixel")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = requireNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values))
        try {
            requireNotNull(resolver.openOutputStream(uri)).use { writeOriginal(input, length, it) }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            check(resolver.update(uri, values, null, null) == 1)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
    }

    private fun writeOriginal(input: FileInputStream, length: Long, output: OutputStream) {
        val block = ByteArray(64 * 1024)
        var left = length
        while (left > 0) {
            val n = input.read(block, 0, minOf(left.toInt(), block.size))
            check(n > 0)
            output.write(block, 0, n)
            left -= n
        }
        check(input.read() == -1)
    }
}
