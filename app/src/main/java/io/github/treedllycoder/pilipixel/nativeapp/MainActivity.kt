package io.github.treedllycoder.pilipixel.nativeapp

import android.app.Activity
import android.os.Bundle
import android.os.SystemClock
import android.view.HapticFeedbackConstants as Haptic
import android.view.View
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.*
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import androidx.core.view.WindowCompat
import coil3.compose.AsyncImage

class MainActivity: ComponentActivity() {
    private val model by viewModels<Shelf>()
    @OptIn(ExperimentalMaterial3ExpressiveApi::class)
    override fun onCreate(savedInstanceState:Bundle?){
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            val s=model
            val dark=isSystemInDarkTheme()
            val scheme=if(s.dynamic) {
                if(dark)dynamicDarkColorScheme(this) else dynamicLightColorScheme(this)
            }else if(dark)darkColorScheme(primary=Color(0xFF91D6B9),primaryContainer=Color(0xFF145044),
                onPrimaryContainer=Color(0xFFB6F9D8),secondaryContainer=Color(0xFF294C43),surface=Color(0xFF101513))
            else lightColorScheme(primary=Color(0xFF116653),primaryContainer=Color(0xFFB5F3D7),onPrimaryContainer=Color(0xFF083F33),
                secondaryContainer=Color(0xFFD4EBE1),surface=Color(0xFFF6FBF7))
            val touch=remember{Pulse(window.decorView,s)}
            SideEffect {
                val bars=WindowCompat.getInsetsController(window,window.decorView)
                bars.isAppearanceLightStatusBars=!dark && s.film==null
                bars.isAppearanceLightNavigationBars=!dark
            }
            MaterialExpressiveTheme(colorScheme=scheme) {
                CompositionLocalProvider(LocalPulse provides touch){
                    Surface(Modifier.fillMaxSize()){ Root(s) }
                }
            }
        }
    }
}
class Pulse(private val view:View,private val s:Shelf){
    private var last=0L
    operator fun invoke(event:Int=Haptic.SEGMENT_TICK){
        val now=SystemClock.elapsedRealtime()
        if(!s.touch|| !view.hasWindowFocus() || now-last<50)return
        last=now
        view.performHapticFeedback(event)
    }
}
val LocalPulse=staticCompositionLocalOf<Pulse>{error("Missing feedback owner")}
val colors @Composable get()=MaterialTheme.colorScheme
val type @Composable get()=MaterialTheme.typography

@Composable fun Action(icon:ImageVector,name:String,action:()->Unit){
    val pulse=LocalPulse.current
    IconButton(onClick={pulse();action()}){Icon(icon,name)}
}
@Composable fun Header(title:String,back:()->Unit,extra:@Composable RowScope.()->Unit={}){
    Row(Modifier.fillMaxWidth().padding(horizontal=6.dp,vertical=4.dp),verticalAlignment=Alignment.CenterVertically){
        Action(Icons.AutoMirrored.Filled.ArrowBack,"返回",back)
        Text(title,Modifier.weight(1f),style=type.titleLarge,fontWeight=FontWeight.Bold,maxLines=1,overflow=TextOverflow.Ellipsis)
        extra()
    }
}
@Composable fun Root(s:Shelf){
    val holder=rememberSaveableStateHolder()
    val pulse=LocalPulse.current
    val active=s.film
    BackHandler(enabled=active==null && !s.login && (s.sub!=null || s.mine || s.selected!=Channel.Feed)){
        if(s.sub!=null)s.sub=null else s.open(Channel.Feed)
    }
    if(active!=null){
        key(active.id,active.live){ Watch(s,active){s.film=null} }
        return
    }
    if(s.login){ Login(s);return }
    val current=s.sub?:s.selected
    val mine=s.mine && s.sub==null
    Column(Modifier.fillMaxSize().statusBarsPadding().imePadding()){
        if(s.sub!=null){
            if(current==Channel.Search)SearchBarNative(s)
            else Header(current.label,{s.sub=null}){
                if(current==Channel.History && s.grids[current]?.list?.isNotEmpty()==true){
                    var confirm by remember{mutableStateOf(false)}
                    Action(Icons.Default.Delete,"清空本机历史"){confirm=true}
                    if(confirm)Confirm("清空本机历史和播放进度？",{confirm=false}){s.clearRecent()}
                }
            }
        }else if(!mine){
            Row(Modifier.padding(start=18.dp,end=10.dp,top=10.dp,bottom=8.dp).fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                Text(if(current==Channel.Follow)"关注动态" else "PiliPixel",style=type.headlineSmall,
                    fontWeight=FontWeight.Black,color=colors.primary,letterSpacing=(-0.8).sp)
                Spacer(Modifier.width(16.dp))
                Surface(onClick={pulse();s.open(Channel.Search)},modifier=Modifier.weight(1f).heightIn(min=46.dp),shape=CircleShape,color=colors.surfaceContainerHigh){
                    Row(Modifier.padding(horizontal=14.dp),verticalAlignment=Alignment.CenterVertically){
                        Icon(Icons.Default.Search,null,Modifier.size(21.dp))
                        Text("搜索视频",Modifier.padding(start=8.dp),maxLines=1,style=type.bodyMedium,color=colors.onSurfaceVariant,overflow=TextOverflow.Ellipsis)
                    }
                }
            }
            if(current!=Channel.Follow)Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal=14.dp,vertical=5.dp),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                for(c in listOf(Channel.Feed,Channel.Hot,Channel.Live)){
                    val chosen=c==current
                    Surface(onClick={pulse();if(chosen)s.load(c) else s.open(c)},shape=RoundedCornerShape(if(chosen)14.dp else 26.dp),
                        color=if(chosen)colors.primary else colors.surfaceContainer){
                        Text(c.label,Modifier.padding(horizontal=21.dp,vertical=9.dp),style=type.titleSmall,fontWeight=FontWeight.Bold)
                    }
                }
            }
        }
        Box(Modifier.weight(1f).fillMaxWidth()){
            holder.SaveableStateProvider(if(mine)"mine" else current.name){
                if(mine)Mine(s) else GridPanel(s,current)
            }
        }
        if(s.sub==null)NavigationBar(containerColor=colors.surfaceContainer){
            NavigationBarItem(!mine && current!=Channel.Follow,{pulse();s.open(Channel.Feed)},{Icon(Icons.Default.Home,"首页")})
            NavigationBarItem(!mine && current==Channel.Follow,{pulse();s.open(Channel.Follow)},{Icon(Icons.Default.Favorite,"动态")})
            NavigationBarItem(mine,{pulse();s.mine=true},{Icon(Icons.Default.Person,"我的")})
        }else Spacer(Modifier.navigationBarsPadding())
    }
}
@Composable private fun SearchBarNative(s:Shelf){
    val kb=LocalSoftwareKeyboardController.current
    val submit={kb?.hide();s.searchNow()}
    Row(Modifier.fillMaxWidth().padding(end=14.dp,top=8.dp,bottom=8.dp),verticalAlignment=Alignment.CenterVertically){
        Action(Icons.AutoMirrored.Filled.ArrowBack,"返回"){s.sub=null}
        OutlinedTextField(s.search,{s.search=it.take(256)},Modifier.weight(1f),placeholder={Text("关键词或 BV 号")},singleLine=true,
            shape=CircleShape,keyboardOptions=KeyboardOptions(imeAction=ImeAction.Search),
            keyboardActions=KeyboardActions(onSearch={submit()}),trailingIcon={Action(Icons.Default.Search,"搜索",submit)})
    }
}
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable fun Waiting(){
    Box(Modifier.fillMaxWidth().padding(24.dp),contentAlignment=Alignment.Center){ LoadingIndicator() }
}
@Composable fun Notice(message:String,button:String="重试",retry:(()->Unit)?=null){
    Column(Modifier.fillMaxWidth().padding(22.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(14.dp)){
        Text(message,color=colors.onSurfaceVariant,style=type.bodyLarge)
        if(retry!=null)FilledTonalButton(onClick=retry){Text(button)}
    }
}
@OptIn(ExperimentalMaterial3Api::class)
@Composable fun GridPanel(s:Shelf,c:Channel){
    val g=s.grids[c]?:Grid()
    val pulse=LocalPulse.current
    val state=rememberLazyGridState()
    val density=LocalDensity.current.fontScale
    if(c in setOf(Channel.Follow,Channel.Stars,Channel.Later) && s.account==null){
        if(s.checking)Waiting() else Notice("登录后查看"+c.label,"去登录"){s.login=true}
        return
    }
    if(c==Channel.Search && s.grids[c]==null){Notice("输入关键词，或粘贴带 BV 号的视频链接");return}
    LaunchedEffect(g.page,g.list.firstOrNull()?.id){
        if(g.page==1 && !g.loading && state.firstVisibleItemIndex>0)state.scrollToItem(0)
    }
    PullToRefreshBox(isRefreshing=g.loading && g.list.isNotEmpty() && g.page==0,onRefresh={pulse(Haptic.GESTURE_THRESHOLD_ACTIVATE);s.load(c)}){
        LazyVerticalGrid(columns=GridCells.Adaptive(if(density>1.4f)235.dp else 158.dp),state=state,
            contentPadding=PaddingValues(12.dp,10.dp,12.dp,20.dp),horizontalArrangement=Arrangement.spacedBy(10.dp),verticalArrangement=Arrangement.spacedBy(13.dp),
            modifier=Modifier.fillMaxSize()){
            items(g.list,key={it.id}){film->CardItem(film){pulse();s.film=film}}
            item(span={GridItemSpan(maxLineSpan)}){
                when {
                    g.loading->Waiting()
                    g.message.isNotEmpty()->Notice(g.message){s.load(c,g.list.isNotEmpty())}
                    g.list.isEmpty()->Notice(if(c==Channel.History)"还没有本机播放记录" else "暂无内容","刷新"){s.load(c)}
                    !g.done->{
                        LaunchedEffect(g.page){s.load(c,true)}
                        Waiting()
                    }
                    else->Notice("已全部加载")
                }
            }
        }
        if(c==Channel.Feed && g.list.isEmpty() && !g.loading){
            TextButton(onClick={s.useWeb=!s.useWeb;s.save();s.load(c)},modifier=Modifier.align(Alignment.BottomCenter)){
                Text(if(s.useWeb)"切换到 App 推荐" else "切换到网页推荐")
            }
        }
    }
}
@Composable private fun CardItem(f:Film,open:()->Unit){
    Surface(onClick=open,shape=RoundedCornerShape(20.dp),color=colors.surfaceContainerLow){
        Column{
            Box(Modifier.fillMaxWidth().aspectRatio(1.65f).clip(RoundedCornerShape(17.dp)).background(colors.surfaceContainerHigh)){
                val h=with(LocalDensity.current){128.dp.roundToPx()}
                val url=remember(f.cover,h){if(BuildConfig.DEBUG && f.cover.startsWith("file:"))f.cover else f.cover.thumbnail(h)}
                var original by remember(url){mutableStateOf(false)}
                AsyncImage(if(original)f.cover else url,null,Modifier.fillMaxSize(),contentScale=ContentScale.Crop,
                    onError={if(!original && f.cover!=url)original=true})
                if(f.length.isNotBlank())Text(f.length,Modifier.align(Alignment.BottomEnd).padding(6.dp).background(
                    if(f.live)colors.primary else Color.Black.copy(.68f),RoundedCornerShape(7.dp)).padding(horizontal=6.dp,vertical=2.dp),
                    color=if(f.live)colors.onPrimary else Color.White,style=type.labelSmall,maxLines=1)
            }
            Text(f.title,Modifier.padding(horizontal=9.dp,vertical=7.dp),style=type.bodyMedium,fontWeight=FontWeight.SemiBold,minLines=2,maxLines=2,overflow=TextOverflow.Ellipsis)
            Row(Modifier.padding(start=9.dp,end=9.dp,bottom=11.dp),verticalAlignment=Alignment.CenterVertically){
                Text(f.owner,Modifier.weight(1f),color=colors.onSurfaceVariant,style=type.labelMedium,maxLines=1,overflow=TextOverflow.Ellipsis)
                if(f.stat.isNotEmpty())Text("  ▷ "+f.stat,color=colors.onSurfaceVariant,style=type.labelSmall,maxLines=1)
            }
        }
    }
}

