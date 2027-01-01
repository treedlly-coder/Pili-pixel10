package com.example.pilinara

import android.content.res.Configuration
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager.LayoutParams
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private lateinit var engineChannel: MethodChannel
    private var volumeManager: PixelVolumeManager? = null
    private var brightnessManager: PixelBrightnessManager? = null
    private var searchBridge: PixelSearchBridge? = null
    private var resumed = false
    private val pixelRuntime = lazy {
        PixelRuntime(this) {
            if (::engineChannel.isInitialized) engineChannel.invokeMethod("discard", null)
        }.also { if (resumed) it.resume() }
    }
    private val pixel by pixelRuntime
    private lateinit var methodChannel: MethodChannel

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // AudioServiceActivity can attach a new Activity to the same Dart isolate.
        if (!flutterEngine.plugins.has(PixelPlaybackPlugin::class.java)) {
            flutterEngine.plugins.add(PixelPlaybackPlugin())
        }

        volumeManager?.close()
        brightnessManager?.close()
        brightnessManager = PixelBrightnessManager(this, flutterEngine.dartExecutor.binaryMessenger)
            .also { it.resumed(resumed) }
        volumeManager = PixelVolumeManager(this, flutterEngine.dartExecutor.binaryMessenger)
            .also { it.resumed(resumed) }
        searchBridge?.close()
        searchBridge = PixelSearchBridge(this, flutterEngine.dartExecutor.binaryMessenger) { resumed }
        engineChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "PiliPixel/idleEngine")
        engineChannel.setMethodCallHandler { call, result ->
            if (call.method == "allowed") {
                result.success(resumed && pixel.canWarm())
            } else {
                result.notImplemented()
            }
        }
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "PiliNara")
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pixelImage" -> PixelImages.handle(this, call, result) { resumed }
                "pixelInspect" -> result.success(pixel.conditions() + mapOf(
                    "network" to networkLabel(),
                    "nativePages" to PixelPageMetrics.summary(),
                    "display" to pixel.displaySnapshot()
                ))
                "pixelPerformance" -> result.success(
                    resumed && PixelPerformanceActivity.open(this, call.arguments)
                )
                "pixelHaptic" -> {
                    pixel.feedback(call.arguments as? String ?: "tick")
                    result.success(null)
                }
                "pixelDisplay" -> result.success(pixel.displaySnapshot())
                "pixelDisplayAttach" -> result.success(pixel.reattachDisplay(call.arguments as? String))
                "pixelDisplayRestore", "pixelDisplaySet" -> result.success(
                    pixel.selectDisplay(call.arguments as? String, call.method == "pixelDisplayRestore")
                )
                "pixelScroll" -> {
                    pixel.scroll(call.arguments == true)
                    result.success(null)
                }
                "pixelRate" -> {
                    pixel.video(call.arguments as? Int ?: 0)
                    result.success(null)
                }
                "pixelPredictionLink" -> result.success(runCatching {
                    if (!resumed || !pixel.canWarm()) return@runCatching null
                    val cm = getSystemService(ConnectivityManager::class.java)
                    if (cm.restrictBackgroundStatus != ConnectivityManager.RESTRICT_BACKGROUND_STATUS_DISABLED)
                        return@runCatching null
                    val net = cm.activeNetwork ?: return@runCatching null
                    val caps = cm.getNetworkCapabilities(net) ?: return@runCatching null
                    if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                        caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) &&
                        caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED))
                        net.networkHandle else null
                }.getOrNull())
                "pixelConditions" -> result.success(pixel.conditions())
                "pixelG5" -> result.success(pixel.g5Profile)
                "pixelDecoders" -> pixel.decoders { result.success(it) }
                "pixelReady" -> {
                    reportFullyDrawn()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    // User-initiated diagnostics only. No network I/O or active network identifiers.
    private fun networkLabel(): String = runCatching {
        val cm = getSystemService(ConnectivityManager::class.java) ?: return@runCatching "未知"
        val network = cm.activeNetwork ?: return@runCatching "离线"
        val caps = cm.getNetworkCapabilities(network) ?: return@runCatching "未知"
        when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "蜂窝"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "有线"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "VPN"
            else -> "其他"
        }
    }.getOrDefault("未知")

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val handled = super.dispatchKeyEvent(event)
        volumeManager?.afterKey(event.keyCode, event.action)
        return handled
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (pixelRuntime.isInitialized()) pixel.touch(event.actionMasked)
        return super.dispatchTouchEvent(event)
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        brightnessManager?.resumed(true)
        volumeManager?.resumed(true)
        if (pixelRuntime.isInitialized()) pixel.resume()
    }

    override fun onPause() {
        resumed = false
        brightnessManager?.resumed(false)
        volumeManager?.resumed(false)
        if (pixelRuntime.isInitialized()) pixel.pause()
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        searchBridge?.close()
        searchBridge = null
        volumeManager?.close()
        volumeManager = null
        brightnessManager?.close()
        brightnessManager = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        searchBridge?.close()
        searchBridge = null
        volumeManager?.close()
        volumeManager = null
        brightnessManager?.close()
        brightnessManager = null
        if (pixelRuntime.isInitialized()) pixel.close()
        if (::engineChannel.isInitialized) engineChannel.setMethodCallHandler(null)
        if (::methodChannel.isInitialized) methodChannel.setMethodCallHandler(null)
        super.onDestroy()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (AndroidHelper.isFoldable) {
            AndroidHelper.ToDart.onConfigurationChanged?.run()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
    }
}

/** Sessions, texture IDs and export jobs belong to the engine, never to a window. */
private class PixelPlaybackPlugin : FlutterPlugin {
    private var media3: PixelMedia3? = null
    private var webp: PixelWebp? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        media3 = PixelMedia3(binding)
        webp = PixelWebp(binding.binaryMessenger, binding.applicationContext.cacheDir)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        media3?.close()
        media3 = null
        webp?.release()
        webp = null
    }
}
