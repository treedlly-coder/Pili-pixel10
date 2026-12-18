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
    private val pixel by lazy { PixelRuntime(this) }
    private lateinit var methodChannel: MethodChannel

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "PiliNara")
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pixelHaptic" -> {
                    pixel.feedback(call.arguments as? String ?: "tick")
                    result.success(null)
                }
                "pixelAutomatic" -> {
                    pixel.automatic(call.arguments == true)
                    result.success(null)
                }
                "pixelRate" -> {
                    pixel.video(call.arguments as? Int ?: 0)
                    result.success(null)
                }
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
        pixel.touch(event.actionMasked)
        return super.dispatchTouchEvent(event)
    }

    override fun onResume() {
        super.onResume()
        pixel.resume()
    }

    override fun onPause() {
        pixel.pause()
        super.onPause()
    }

    override fun onDestroy() {
        pixel.close()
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

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        AndroidHelper.ToDart.onUserLeaveHint?.run()
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration?
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pixel.resetInteraction()
        AndroidHelper.isPipMode = isInPictureInPictureMode
        methodChannel.invokeMethod("onPipChanged", isInPictureInPictureMode)
    }
}
