package com.example.pilinara

import android.app.Activity
import android.app.ActivityManager
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.Toast

/**
 * The launcher's NEW_TASK | CLEAR_TASK applies to this isolated, no-UI task.
 * Never forward the caller's intent, extras, ClipData, grants or launch flags.
 */
class PixelShortcutActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            if (savedInstanceState != null || intent?.action != Intent.ACTION_VIEW) return
            val link = when (val data = intent?.dataString) {
                "pilipixel-shortcut://search", "pilipixel-shortcut://following",
                "pilipixel-shortcut://history", "pilipixel-shortcut://favorites" -> data
                else -> return
            }
            val main = ComponentName(this, MainActivity::class.java)
            // A singleTask re-launch would finish a settings/report window
            // above Flutter. Keep that window and its pending edits instead.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val tasks = getSystemService(ActivityManager::class.java)?.appTasks.orEmpty()
                val existing = tasks.firstOrNull { task ->
                    val info = runCatching { task.taskInfo }.getOrNull()
                    info != null && info.baseActivity == main &&
                        info.topActivity != null && info.topActivity != main
                }
                if (existing != null) {
                    existing.moveToFront()
                    Toast.makeText(this, "请先返回应用主页再使用快捷方式", Toast.LENGTH_SHORT).show()
                    return
                }
            }
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link))
                .setComponent(main)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP))
        } catch (_: SecurityException) {
            // A task may be removed or access revoked while it is queried.
        } catch (_: IllegalArgumentException) {
            // A disappeared task must not cause a second, destructive launch.
        } finally {
            finish()
        }
    }
}
