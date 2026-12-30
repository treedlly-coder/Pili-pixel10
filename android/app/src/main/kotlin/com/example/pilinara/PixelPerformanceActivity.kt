package com.example.pilinara

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat

private val titles = listOf("设备状态", "刷新率", "推荐滚动", "首页加载", "播放诊断")

/** A read-only snapshot. No Flutter engine, window rate request or player reference. */
class PixelPerformanceActivity : ComponentActivity() {
    companion object {
        fun open(host: Activity, raw: Any?): Boolean {
            val data = raw as? Map<*, *> ?: return false
            val version = data["version"] as? String ?: return false
            val dark = data["dark"] as? Boolean ?: return false
            val palette = PixelTheme.palette(data["colors"]) ?: return false
            val sections = data["sections"] as? List<*> ?: return false
            if (version.length !in 1..96 || version.isBlank() || sections.size != titles.size) return false

            // Bound the UTF-16 payload before IPC. Never retain the arbitrary bridge map.
            var left = 32_768 - version.length
            val parts = ArrayList<String>(titles.size)
            for (part in sections) {
                if (part !is String || part.length > left || part.isBlank()) return false
                parts.add(part)
                left -= part.length
            }
            val intent = Intent(host, PixelPerformanceActivity::class.java)
                .putExtra("version", version).putExtra("dark", dark)
                .putExtra("colors", palette).putStringArrayListExtra("sections", parts)
            return try {
                host.startActivity(intent)
                true
            } catch (_: RuntimeException) {
                false
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val version = intent.getStringExtra("version") ?: return finish()
        val palette = intent.getBundleExtra("colors") ?: return finish()
        val sections = intent.getStringArrayListExtra("sections") ?: return finish()
        if (sections.size != titles.size) return finish()
        val dark = intent.getBooleanExtra("dark", false)
        val scheme = PixelTheme.scheme(dark, palette)
        WindowCompat.enableEdgeToEdge(window)
        WindowCompat.getInsetsController(window, window.decorView).apply {
            isAppearanceLightStatusBars = !dark
            isAppearanceLightNavigationBars = !dark
        }
        setContent {
            MaterialExpressiveTheme(colorScheme = scheme) {
                Report(version, sections, onBack = ::finish, onCopy = ::copy)
            }
        }
    }

    private fun copy(text: String) {
        try {
            val clipboard = checkNotNull(getSystemService(ClipboardManager::class.java))
            clipboard.setPrimaryClip(ClipData.newPlainText("PiliPixel 运行性能", text))
        } catch (_: RuntimeException) {
            Toast.makeText(this, "复制失败，请重试", Toast.LENGTH_SHORT).show()
        }
    }
}

@Composable
private fun Report(version: String, sections: List<String>, onBack: () -> Unit, onCopy: (String) -> Unit) {
    val colors = MaterialTheme.colorScheme
    Surface(Modifier.fillMaxSize()) {
        Box(Modifier.safeDrawingPadding(), contentAlignment = Alignment.TopCenter) {
            Column(Modifier.widthIn(max = 720.dp).fillMaxSize()) {
                BoxWithConstraints(Modifier.fillMaxWidth()) {
                    val scale = LocalDensity.current.fontScale
                    val compact = maxWidth < 340.dp * scale
                    val titleSize = if (maxWidth < 210.dp * scale) 18.sp else 20.sp
                    val copyAll = { onCopy(version + "\n" + sections.joinToString("\n")) }
                    Row(
                        Modifier.padding(start = 4.dp, end = 16.dp, top = 6.dp, bottom = 6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        IconButton(onClick = onBack, modifier = Modifier.semantics { contentDescription = "返回" }) {
                            Canvas(Modifier.size(24.dp)) {
                                val w = size.width / 24f
                                val tip = Offset(4 * w, center.y)
                                fun line(x: Int, y: Int) =
                                    drawLine(colors.onSurface, tip, Offset(x * w, y * w), 2 * w, StrokeCap.Round)
                                line(12, 4)
                                line(12, 20)
                                line(21, 12)
                            }
                        }
                        Text(
                            "本次运行性能", Modifier.weight(1f).semantics { heading() },
                            fontWeight = FontWeight.SemiBold, lineHeight = 27.sp,
                            fontSize = titleSize
                        )
                        val description = "复制完整性能记录"
                        if (compact) {
                            CopyIcon(description, copyAll)
                        } else {
                            Button(onClick = copyAll, modifier = Modifier.semantics { contentDescription = description }) {
                                Text("复制全部")
                            }
                        }
                    }
                }
                LazyColumn(
                    contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    item {
                        Surface(color = colors.primaryContainer, shape = RoundedCornerShape(24.dp)) {
                            Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 16.dp)) {
                                Text(version, style = MaterialTheme.typography.titleMedium)
                                Text("当前快照 · 返回「关于」可刷新", style = MaterialTheme.typography.bodyMedium)
                            }
                        }
                    }
                    items(titles.size) { i ->
                        Section(titles[i], sections[i], initiallyOpen = i < 3, onCopy = onCopy)
                    }
                }
            }
        }
    }
}

@Composable
private fun Section(title: String, body: String, initiallyOpen: Boolean, onCopy: (String) -> Unit) {
    var open by rememberSaveable { mutableStateOf(initiallyOpen) }
    val colors = MaterialTheme.colorScheme
    Surface(shape = RoundedCornerShape(22.dp), color = colors.surfaceContainer, contentColor = colors.onSurface) {
        Column(Modifier.fillMaxWidth().animateContentSize()) {
            Row(Modifier.padding(end = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Row(
                    Modifier.weight(1f)
                        .clickable(role = Role.Button) { open = !open }
                        .semantics { contentDescription = (if (open) "收起" else "展开") + title }
                        .padding(start = 18.dp, end = 8.dp, top = 16.dp, bottom = 16.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    // The row already announces the action and section title.
                    Text(title, Modifier.weight(1f).clearAndSetSemantics {}, style = MaterialTheme.typography.titleMedium)
                    Canvas(Modifier.size(18.dp)) {
                        val y = if (open) size.height / 6f else -size.height / 6f
                        val end = Offset(size.width / 3f, y)
                        val tip = Offset(center.x, center.y - y)
                        drawLine(colors.onSurfaceVariant, end + center, tip, 2.dp.toPx(), StrokeCap.Round)
                        drawLine(colors.onSurfaceVariant, end.copy(x = -end.x) + center, tip, 2.dp.toPx(), StrokeCap.Round)
                    }
                }
                CopyIcon("复制$title") { onCopy(body) }
            }
            if (open) {
                HorizontalDivider(Modifier.padding(horizontal = 18.dp), color = colors.outlineVariant)
                Text(
                    body, Modifier.padding(horizontal = 18.dp, vertical = 14.dp),
                    style = MaterialTheme.typography.bodyMedium, lineHeight = 22.sp
                )
            }
        }
    }
}

@Composable
private fun CopyIcon(label: String, onClick: () -> Unit) {
    val color = MaterialTheme.colorScheme.primary
    IconButton(onClick = onClick, modifier = Modifier.semantics { contentDescription = label }) {
        Canvas(Modifier.size(20.dp)) {
            val w = size.width / 20f
            drawRoundRect(color, Offset(6 * w, 5 * w), Size(12 * w, 14 * w),
                CornerRadius(2 * w), style = Stroke(1.7f * w))
            drawLine(color, Offset(2 * w, 15 * w), Offset(2 * w, w), 1.7f * w, StrokeCap.Round)
            drawLine(color, Offset(2 * w, w), Offset(13 * w, w), 1.7f * w, StrokeCap.Round)
        }
    }
}
