package com.example.pilinara

import android.os.Build
import android.os.Bundle
import android.view.HapticFeedbackConstants as Haptic
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

/** This window only renders the current session. Dart owns all persisted values. */
class PixelSearchActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val session = PixelSearchBridge.current ?: return finish()
        if (session.id != intent.getStringExtra("session") || session.closed.value) return finish()
        setPixelContent(PixelPageMetrics.Page.SEARCH, session.dark, session.colors) {
            if (session.closed.value && !isFinishing) {
                LaunchedEffect(Unit) { finish() }
            } else {
                SearchPreferences(session, ::finish)
            }
        }
    }

    override fun onPause() {
        // Flutter can resume and open a new window before the exit animation
        // reaches onDestroy. Backgrounding and rotation keep their session.
        if (isFinishing) PixelSearchBridge.finish(intent.getStringExtra("session"))
        super.onPause()
    }

    override fun onDestroy() {
        if (!isChangingConfigurations) PixelSearchBridge.finish(intent.getStringExtra("session"))
        super.onDestroy()
    }
}

@Composable
private fun SearchPreferences(session: PixelSearchSession, onBack: () -> Unit) {
    val pending by session.pending
    val error by session.error
    val colors = MaterialTheme.colorScheme
    PixelScreen("搜索偏好", onBack = onBack, action = {
        if (pending) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
    }) {
        error?.let { message ->
            Text(
                message,
                Modifier.padding(horizontal = 22.dp, vertical = 6.dp)
                    .semantics { liveRegion = LiveRegionMode.Polite },
                color = colors.error, style = MaterialTheme.typography.bodyMedium
            )
        }
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState())
                .padding(start = 16.dp, end = 16.dp, bottom = 24.dp)
        ) {
            Group("输入与历史") {
                Option(session, SearchKey.searchSuggestion, "搜索建议", "输入时显示相关关键词")
                PixelDivider()
                Option(session, SearchKey.recordSearchHistory, "记录搜索历史", "关闭后保留已有记录")
            }
            Group("搜索页") {
                Option(session, SearchKey.enableHotKey, "大家都在搜", "显示近期热搜词")
                PixelDivider()
                Option(session, SearchKey.enableSearchRcmd, "搜索发现", "显示推荐搜索词")
                PixelDivider()
                Option(session, SearchKey.enableSearchWord, "搜索默认词", "在首页搜索框中显示推荐词")
            }
        }
    }
}

@Composable
private fun Group(title: String, content: @Composable () -> Unit) {
    Text(
        title,
        Modifier.padding(start = 16.dp, top = 16.dp, bottom = 8.dp).semantics { heading() },
        color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.titleSmall
    )
    PixelPanel { Column(Modifier.fillMaxWidth()) { content() } }
}

@Composable
private fun Option(session: PixelSearchSession, key: SearchKey, title: String, detail: String) {
    val view = LocalView.current
    val checked = session.values.value[key] ?: return
    PixelToggleRow(title, detail, checked, enabled = !session.pending.value) { next ->
        if (session.pending.value || session.closed.value || session.values.value[key] == next) return@PixelToggleRow
        if (session.haptics && view.hasWindowFocus()) {
            val effect = if (Build.VERSION.SDK_INT >= 34) {
                if (next) Haptic.TOGGLE_ON else Haptic.TOGGLE_OFF
            } else Haptic.VIRTUAL_KEY
            view.performHapticFeedback(effect)
        }
        session.change(key, next)
    }
}
