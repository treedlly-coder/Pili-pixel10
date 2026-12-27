package io.github.treedllycoder.pilipixel.nativeapp

import android.view.HapticFeedbackConstants as Haptic
import android.net.Uri
import android.webkit.*
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import coil3.compose.AsyncImage

@Composable fun Confirm(message:String,dismiss:()->Unit,ok:()->Unit){
    AlertDialog(onDismissRequest=dismiss,title={Text(message)},confirmButton={TextButton(onClick={dismiss();ok()}){Text("确认")}},
        dismissButton={TextButton(onClick=dismiss){Text("取消")}})
}
@Composable private fun Option(name:String,value:Boolean,update:(Boolean)->Unit){
    val pulse=LocalPulse.current
    Row(Modifier.fillMaxWidth().padding(horizontal=18.dp,vertical=4.dp),verticalAlignment=Alignment.CenterVertically){
        Text(name,Modifier.weight(1f),style=type.bodyLarge)
        Switch(value,{if(!it)pulse(Haptic.TOGGLE_OFF);update(it);if(it)pulse(Haptic.TOGGLE_ON)})
    }
}
@Composable private fun Group(title:String,body:@Composable ColumnScope.()->Unit){
    Text(title,Modifier.padding(start=9.dp,top=18.dp,bottom=8.dp),color=colors.primary,style=type.labelLarge)
    Column(Modifier.fillMaxWidth().background(colors.surfaceContainer, RoundedCornerShape(24.dp)).padding(vertical=7.dp),content=body)
}
@Composable fun Mine(s:Shelf){
    val p=s.account
    val pulse=LocalPulse.current
    var confirm by remember{mutableStateOf(false)}
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp)){
        Text("我的",style=type.headlineLarge,fontWeight=FontWeight.Bold)
        Spacer(Modifier.height(16.dp))
        Surface(shape=RoundedCornerShape(28.dp),color=colors.primaryContainer){
            Row(Modifier.fillMaxWidth().padding(17.dp),verticalAlignment=Alignment.CenterVertically){
                if(p!=null)AsyncImage(p.image,null,Modifier.size(46.dp).clip(CircleShape))
                else Icon(Icons.Default.AccountCircle,null,Modifier.size(44.dp))
                Text(p?.name?:"访客",Modifier.weight(1f).padding(horizontal=9.dp),style=type.titleMedium)
                if(s.checking)CircularProgressIndicator(Modifier.size(24.dp))
                else Button(onClick={if(p==null)s.login=true else confirm=true}){Text(if(p==null)"登录" else "退出")}
            }
        }
        if(s.status.isNotEmpty())Notice(s.status,"重新检查"){s.verify()}
        Group("资料库"){
            for((c,icon) in listOf(Channel.History to Icons.Default.DateRange, Channel.Later to Icons.AutoMirrored.Filled.List,Channel.Stars to Icons.Default.Star)){
                Row(Modifier.fillMaxWidth().clickable{pulse();s.open(c)}.padding(horizontal=18.dp,vertical=13.dp),verticalAlignment=Alignment.CenterVertically){
                    Icon(icon,null,tint=colors.primary)
                    Text(when(c){Channel.History->"本机历史";Channel.Stars->"默认收藏夹";else->c.label},Modifier.weight(1f).padding(start=16.dp))
                    Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight,null)
                }
            }
        }
        Group("播放"){
            Option("打开视频自动播放",s.auto){s.auto=it;s.save()}
            Option("仅在 Wi-Fi 下自动播放",s.wifi){s.wifi=it;s.save()}
            Option("连续播放分集",s.next){s.next=it;s.save()}
            var menu by remember{mutableStateOf(false)}
            Row(Modifier.fillMaxWidth().padding(horizontal=18.dp),verticalAlignment=Alignment.CenterVertically){
                Text("首选画质",Modifier.weight(1f))
                Box{
                    TextButton(onClick={menu=true}){Text(label(s.quality));Icon(Icons.Default.ArrowDropDown,null)}
                    DropdownMenu(menu,{menu=false}){
                        labels.forEach{(q,name)->DropdownMenuItem(text={Text(name)},onClick={s.quality=q;s.save();menu=false})}
                    }
                }
            }
        }
        Group("外观与交互"){
            Option("系统动态配色",s.dynamic){s.dynamic=it;s.save()}
            Option("触感反馈",s.touch){s.touch=it;s.save()}
            Option("使用网页端推荐",s.useWeb){s.useWeb=it;s.save();s.load(Channel.Feed)}
        }
        Text("PiliPixel  0.5.0  ·  Android 17\nKotlin  /  Compose  /  Media3\n基于 PiliNara 与 PiliPlus 的接口设计  ·  GPL v3",
            Modifier.padding(12.dp,24.dp),color=colors.onSurfaceVariant,style=type.bodySmall)
    }
    if(confirm)Confirm("退出当前账号并清空本机历史？",{confirm=false}){s.logout()}
}
private fun official(u:Uri):Boolean {
    val h=u.host?.lowercase()?:return false
    return u.scheme=="https" && (h=="bilibili.com"||h.endsWith(".bilibili.com"))
}
@Composable fun Login(s:Shelf){
    val close={s.login=false;s.status=""}
    BackHandler {close()}
    var failure by remember{mutableStateOf(false)}
    var retry by remember{mutableIntStateOf(0)}
    Column(Modifier.fillMaxSize().safeDrawingPadding().imePadding()){
        Header("哔哩哔哩登录",close){
            TextButton(enabled=!s.checking,onClick={CookieManager.getInstance().flush();s.verify()}){Text("完成登录")}
        }
        if(s.status.isNotEmpty())Text(s.status,Modifier.padding(12.dp),color=colors.error)
        if(failure)Notice("登录页加载失败"){failure=false;retry++}
        else key(retry){
            AndroidView(factory={ctx->
                WebView(ctx).apply {
                    settings.javaScriptEnabled=true
                    settings.domStorageEnabled=true
                    settings.allowFileAccess=false
                    settings.allowContentAccess=false
                    settings.mixedContentMode=WebSettings.MIXED_CONTENT_NEVER_ALLOW
                    CookieManager.getInstance().setAcceptThirdPartyCookies(this,false)
                    webViewClient=object:WebViewClient(){
                        override fun shouldOverrideUrlLoading(view:WebView,r:WebResourceRequest)=!official(r.url)
                        override fun onReceivedError(view:WebView,r:WebResourceRequest,e:WebResourceError){if(r.isForMainFrame)failure=true}
                        override fun onPageFinished(view:WebView,url:String){
                            if(official(Uri.parse(url)) && s.api.signedIn() && !s.checking && s.status.isBlank()){
                                CookieManager.getInstance().flush();s.verify()
                            }
                        }
                    }
                    loadUrl("https://passport.bilibili.com/h5-app/passport/login")
                }
            }, modifier=Modifier.fillMaxSize(),onRelease={it.stopLoading();it.destroy()})
        }
    }
}
