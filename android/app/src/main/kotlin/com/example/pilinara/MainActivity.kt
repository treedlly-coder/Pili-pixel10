package com.example.pilinara

import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.view.MotionEvent
import android.view.WindowManager.LayoutParams
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private lateinit var engineChannel: MethodChannel
    private val pixel by lazy {
        PixelRuntime(this) {
            if (::engineChannel.isInitialized) engineChannel.invokeMethod("discard", null)
        }
    }
    private var displayReady = false
    private var resumed = false
    private lateinit var methodChannel: MethodChannel

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        engineChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "PiliPixel/idleEngine")
        engineChannel.setMethodCallHandler { call, result ->
            if (call.method == "allowed") {
                result.success(resumed && displayReady && pixel.canWarm())
            } else {
                result.notImplemented()
            }
        }
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "PiliNara")
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pixelHaptic" -> {
                    pixel.feedback(call.arguments as? String ?: "tick")
                    result.success(null)
                }
                "pixelAutomatic" -> {
                    displayReady = true
                    if (resumed) pixel.resume()
                    pixel.automatic(call.arguments == true)
                    result.success(null)
                }
                "pixelScroll" -> {
                    if (displayReady) pixel.scroll(call.arguments == true)
                    result.success(null)
                }
                "pixelRate" -> {
                    pixel.video(call.arguments as? Int ?: 0)
                    result.success(null)
                }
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

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (displayReady) pixel.touch(event.actionMasked)
        return super.dispatchTouchEvent(event)
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        if (displayReady) pixel.resume()
    }

    override fun onPause() {
        resumed = false
        if (displayReady) pixel.pause()
        super.onPause()
    }

    override fun onDestroy() {
        if (displayReady) pixel.close()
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
