package com.example.pilinara

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

@Composable
internal fun PixelScreen(
    title: String,
    onBack: () -> Unit,
    action: @Composable (compact: Boolean) -> Unit = {},
    content: @Composable () -> Unit
) {
    val colors = MaterialTheme.colorScheme
    Surface(Modifier.fillMaxSize(), color = colors.surface, contentColor = colors.onSurface) {
        Box(Modifier.safeDrawingPadding(), contentAlignment = Alignment.TopCenter) {
            Column(Modifier.widthIn(max = 720.dp).fillMaxSize()) {
                BoxWithConstraints(Modifier.fillMaxWidth()) {
                    val scale = LocalDensity.current.fontScale
                    val compact = maxWidth < 340.dp * scale
                    val titleSize = if (maxWidth < 210.dp * scale) 18.sp else 20.sp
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
                            title, Modifier.weight(1f).semantics { heading() },
                            fontWeight = FontWeight.SemiBold, lineHeight = 27.sp, fontSize = titleSize
                        )
                        action(compact)
                    }
                }
                content()
            }
        }
    }
}

@Composable
internal fun PixelPanel(content: @Composable () -> Unit) {
    val colors = MaterialTheme.colorScheme
    Surface(
        shape = RoundedCornerShape(22.dp), color = colors.surfaceContainer,
        contentColor = colors.onSurface, content = content
    )
}

@Composable
internal fun PixelDivider() {
    HorizontalDivider(Modifier.padding(horizontal = 18.dp), color = MaterialTheme.colorScheme.outlineVariant)
}

/** The row is the single focus, touch and accessibility target. */
@Composable
internal fun PixelToggleRow(
    title: String,
    detail: String,
    checked: Boolean,
    enabled: Boolean,
    onChange: (Boolean) -> Unit
) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 64.dp)
            .semantics { contentDescription = "$title，$detail" }
            .toggleable(value = checked, enabled = enabled, role = Role.Switch, onValueChange = onChange)
            .padding(start = 18.dp, end = 14.dp, top = 14.dp, bottom = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Column(Modifier.weight(1f).clearAndSetSemantics {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            Text(detail, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
        }
        Switch(checked = checked, onCheckedChange = null, enabled = enabled)
    }
}
