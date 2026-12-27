package io.github.treedllycoder.pilipixel.nativeapp

import android.app.Activity
import android.content.pm.ActivityInfo
import android.content.Context
import android.content.ContextWrapper
import android.view.SurfaceView
import android.view.HapticFeedbackConstants as Haptic
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.*
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.media3.common.*
import coil3.compose.AsyncImage
import kotlinx.coroutines.*

private tailrec fun Context.activity():Activity=if(this is Activity)this else (this as ContextWrapper).baseContext.activity()

@Composable fun Watch(s:Shelf,f:Film,close:()->Unit){
    val ctx=LocalContext.current
    val activity=ctx.activity()
    val owner=LocalLifecycleOwner.current
    val pulse=LocalPulse.current
    val engine=remember{Playback(ctx.applicationContext,f.live)}
    val player=engine.player
    var detail by remember{mutableStateOf<Detail?>(null)}
    var part by remember{mutableIntStateOf(0)}
    var tracks by remember{mutableStateOf(emptyList<Stream>())}
    var chosen by remember{mutableStateOf<Stream?>(null)}
    var error by remember{mutableStateOf("")}
    var requested by remember{mutableStateOf(Policy.auto(s.auto,s.wifi,wifi(ctx)) || BuildConfig.DEBUG)}
    var explicit by remember{mutableStateOf(false)}
    var refresh by remember{mutableIntStateOf(0)}
    var busy by remember{mutableStateOf(false)}
    var playing by remember{mutableStateOf(false)}
    var full by remember{mutableStateOf(false)}
    var ratio by remember{mutableFloatStateOf(16f/9)}
    var pos by remember{mutableLongStateOf(0)}
    var duration by remember{mutableLongStateOf(0)}
    var speed by remember{mutableFloatStateOf(1f)}
    var drag by remember{mutableStateOf<Float?>(null)}
    var visible by remember{mutableStateOf(true)}
    var active by remember{mutableStateOf(owner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED))}
    var hasFrame by remember{mutableStateOf(false)}
    var revision by remember{mutableIntStateOf(0)}
    var recorded by remember{mutableStateOf(false)}
    var usedFallback by remember{mutableStateOf(false)}
    var savedPos by remember{mutableLongStateOf(0L)}
    fun save(){
        val d=detail?:return
        if(f.live||!hasFrame)return
        val at=player.currentPosition
        val end=player.duration
        s.rememberAt(d.film.id,d.parts[part].cid,if(end>0L && at>=end-2500)0 else at.coerceAtLeast(0))
    }
    fun start(t:Stream,at:Long,play:Boolean){
        if(!active)return
        error="";chosen=t;busy=true;hasFrame=false
        pos=at;savedPos=at;drag=null;revision++
        engine.start(t,at,play,speed)
    }
    fun change(i:Int,manual:Boolean){
        if(i==part && manual)return
        save()
        player.pause();player.clearMediaItems()
        chosen=null;tracks=emptyList();error="";playing=false;hasFrame=false
        pos=0;duration=0;savedPos=0;drag=null;part=i;recorded=false;usedFallback=false
        explicit=manual
        requested=manual||Policy.auto(true,s.wifi,wifi(ctx))
        if(BuildConfig.DEBUG && !manual)requested=true
        visible=true;refresh++
    }
    fun playClick(){
        pulse(Haptic.VIRTUAL_KEY)
        when {
            !active->return
            error.isNotEmpty()||chosen==null->{
                error="";requested=true;explicit=true;usedFallback=false;refresh++
            }
            player.playWhenReady && player.playbackState!=Player.STATE_ENDED->player.pause()
            else->{
                if(player.playbackState==Player.STATE_ENDED)player.seekTo(0)
                player.play()
            }
        }
    }
    BackHandler {if(full)full=false else close()}
    DisposableEffect(full){
        val window=activity.window
        val bars=WindowCompat.getInsetsController(window,window.decorView)
        if(full){
            bars.systemBarsBehavior=androidx.core.view.WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            bars.hide(WindowInsetsCompat.Type.systemBars())
            if(ratio>=1f)activity.requestedOrientation=ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        }
        onDispose {
            if(full){
                activity.requestedOrientation=ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                bars.show(WindowInsetsCompat.Type.systemBars())
            }
        }
    }
    DisposableEffect(engine,owner){
        val listener=object:Player.Listener {
            override fun onVideoSizeChanged(size:VideoSize){
                if(size.width>0 && size.height>0)ratio=size.width*size.pixelWidthHeightRatio/size.height
            }
            override fun onRenderedFirstFrame(){
                hasFrame=true
                if(BuildConfig.DEBUG)android.util.Log.i("PixelNative","frame part=$part")
            }
            override fun onIsPlayingChanged(isPlaying:Boolean){
                playing=isPlaying
                if(isPlaying && !active){player.pause();return}
                if(isPlaying && !recorded){detail?.let{s.record(it.film)};recorded=true}
                if(BuildConfig.DEBUG)android.util.Log.i("PixelNative","play=$isPlaying part=$part")
            }
            override fun onPlayWhenReadyChanged(playWhenReady:Boolean,reason:Int){
                if(playWhenReady && !active)player.pause()
            }
            override fun onPlaybackStateChanged(state:Int){
                busy=state==Player.STATE_BUFFERING
                if(state==Player.STATE_READY)duration=player.duration.coerceAtLeast(0)
                if(state==Player.STATE_ENDED){
                    visible=true
                    val n=detail?.parts?.size?:0
                    if(active && !f.live && s.next && part+1<n && player.playWhenReady)change(part+1,false)
                }
            }
            override fun onPlayerError(e:PlaybackException){
                busy=false
                val alternate=tracks.firstOrNull{it.quality==chosen?.quality && it!=chosen}
                if(active && !usedFallback && alternate!=null && (explicit || !s.wifi || wifi(ctx))){
                    usedFallback=true
                    start(alternate,player.currentPosition.coerceAtLeast(savedPos),player.playWhenReady)
                }else{
                    error="播放失败 · "+e.errorCodeName.removePrefix("ERROR_CODE_")
                    visible=true
                }
            }
        }
        engine.unsupported={error="此视频超出 1080p60 SDR 范围";visible=true;busy=false}
        player.addListener(listener)
        val observer=LifecycleEventObserver{_,event->
            when(event){
                Lifecycle.Event.ON_RESUME->active=true
                Lifecycle.Event.ON_PAUSE->{
                    active=false;player.pause();save();visible=true
                    requested=false;explicit=false
                    if(chosen==null)busy=false
                    if(BuildConfig.DEBUG)android.util.Log.i("PixelNative","paused="+!player.playWhenReady)
                }
                Lifecycle.Event.ON_STOP->{
                    player.clearMediaItems();chosen=null;hasFrame=false;busy=false
                }
                else->Unit
            }
        }
        owner.lifecycle.addObserver(observer)
        onDispose{
            owner.lifecycle.removeObserver(observer);save()
            player.removeListener(listener)
            engine.release()
        }
    }
    LaunchedEffect(part,refresh,requested){
        val selected=part
        try{
            busy=true
            val d=detail?:Samples.detail(f)?:s.api.detail(f)
            ensureActive()
            detail=d
            if(!requested || !active){busy=false;return@LaunchedEffect}
            val items=Samples.sources()?:s.api.sources(d,selected)
            ensureActive()
            if(!active || selected!=part)return@LaunchedEffect
            if(!explicit && !BuildConfig.DEBUG && s.wifi && !wifi(ctx)){busy=false;requested=false;return@LaunchedEffect}
            tracks=items
            val t=Policy.pick(items,if(f.live)400 else s.quality)?:throw IllegalArgumentException("没有片源")
            val at=if(f.live)0L else s.position(d.film.id,d.parts[selected].cid)
            start(t,at,true)
        }catch(e:Exception){
            ensureActive();busy=false;error=e.explain()
        }
    }
    LaunchedEffect(playing,revision){
        while(isActive && playing){
            pos=player.currentPosition.coerceAtLeast(0)
            duration=player.duration.coerceAtLeast(0)
            delay(400)
        }
    }
    LaunchedEffect(visible,playing,drag,full){
        if(visible && playing && drag==null){delay(3300);visible=false}
    }
    val d=detail
    Column(Modifier.fillMaxSize().background(if(full)Color.Black else colors.surface)){
        if(!full)Spacer(Modifier.fillMaxWidth().background(Color.Black).statusBarsPadding())
        Box((if(full)Modifier.fillMaxSize() else Modifier.fillMaxWidth().heightIn(max=348.dp).aspectRatio(16f/9f))
            .background(Color.Black).clickable{visible=!visible},contentAlignment=Alignment.Center){
            BoxWithConstraints(Modifier.fillMaxSize(),contentAlignment=Alignment.Center){
                val fit=if(maxWidth/maxHeight>ratio) Modifier.fillMaxHeight().aspectRatio(ratio) else Modifier.fillMaxWidth().aspectRatio(ratio)
                AndroidView(factory={SurfaceView(it).also(player::setVideoSurfaceView)},
                    modifier=fit,update={it.keepScreenOn=playing && active},onRelease={it.keepScreenOn=false})
            }
            if(!hasFrame && !BuildConfig.DEBUG){
                AsyncImage(f.cover,null,Modifier.fillMaxSize(),contentScale=ContentScale.Crop)
                Box(Modifier.fillMaxSize().background(Color.Black.copy(.56f)))
            }
            CompositionLocalProvider(LocalContentColor provides Color.White){
                if(visible || !playing || error.isNotBlank()){
                    Box(Modifier.fillMaxSize().background(Color.Black.copy(.32f)))
                    Row(Modifier.align(Alignment.TopStart).fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                        Action(Icons.AutoMirrored.Filled.ArrowBack,"返回"){if(full)full=false else close()}
                        if(full)Text(f.title,Modifier.weight(1f),maxLines=1,overflow=TextOverflow.Ellipsis)
                    }
                    when{
                        error.isNotEmpty()->Column(Modifier.padding(horizontal=26.dp),horizontalAlignment=Alignment.CenterHorizontally){
                            Text(error,maxLines=2,style=type.bodySmall,overflow=TextOverflow.Ellipsis)
                            FilledTonalButton(onClick={playClick()}){Text("重新加载")}
                        }
                        busy->CircularProgressIndicator(Modifier.size(32.dp),color=Color.White)
                        else->FilledIconButton(onClick={playClick()},modifier=Modifier.size(55.dp)){
                            if(playing)Text("Ⅱ",style=type.headlineMedium) else Icon(Icons.Default.PlayArrow,"播放",Modifier.size(33.dp))
                        }
                    }
                    if(error.isBlank()){
                        Row(Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal=9.dp),verticalAlignment=Alignment.CenterVertically){
                            if(!f.live && chosen!=null){
                                Text(clock(((drag?.toLong()?:pos)/1000)),style=type.labelSmall)
                                Slider(value=drag?:pos.toFloat().coerceIn(0f,duration.coerceAtLeast(1).toFloat()),onValueChange={drag=it},
                                    onValueChangeFinished={drag?.let{v->pos=v.toLong();player.seekTo(pos);pulse()};drag=null},
                                    modifier=Modifier.weight(1f).padding(horizontal=6.dp),valueRange=0f..duration.coerceAtLeast(1).toFloat(),enabled=duration>0)
                                Text(clock(duration/1000),style=type.labelSmall)
                            }else Text(if(f.live)"直播" else if(!busy && s.wifi && !wifi(ctx))"非 Wi-Fi · 点击播放" else "",Modifier.weight(1f),style=type.labelMedium)
                            TextButton(onClick={full=!full}){Text(if(full)"退出" else "全屏",color=Color.White)}
                        }
                    }
                }
            }
        }
        if(!full){
            Column(Modifier.fillMaxSize().navigationBarsPadding()){
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal=12.dp,vertical=5.dp),
                    horizontalArrangement=Arrangement.spacedBy(8.dp),verticalAlignment=Alignment.CenterVertically){
                    var menu by remember{mutableStateOf(false)}
                    Box{
                        FilledTonalButton(onClick={menu=true},enabled=tracks.isNotEmpty() && chosen!=null){
                            Text(chosen?.let{if(f.live)"直播线路" else label(it.quality)+" · "+it.codec.uppercase()}?:"画质")
                        }
                        DropdownMenu(menu,{menu=false}){
                            tracks.forEachIndexed{i,t->
                                DropdownMenuItem(text={Text(if(f.live)"线路 "+(i+1)+" · "+t.codec else label(t.quality)+" · "+t.codec.uppercase())},
                                    onClick={
                                        menu=false
                                        if(t!=chosen && active){
                                            val at=player.currentPosition.coerceAtLeast(0)
                                            val resume=player.playWhenReady
                                            usedFallback=false
                                            start(t,at,resume)
                                        }
                                    })
                            }
                        }
                    }
                    if(!f.live){
                        var rates by remember{mutableStateOf(false)}
                        Box{
                            OutlinedButton(onClick={rates=true}){Text("$speed×")}
                            DropdownMenu(rates,{rates=false}){
                                listOf(.5f,.75f,1f,1.25f,1.5f,1.75f,2f).forEach{v->
                                    DropdownMenuItem(text={Text("$v×")},onClick={rates=false;speed=v;player.setPlaybackSpeed(v)})
                                }
                            }
                        }
                        if((d?.parts?.size?:0)>1)TextButton(onClick={s.next=!s.next;s.save()}){Text(if(s.next)"连播已开" else "连播已关")}
                    }
                }
                if(d!=null)key(d.film.id){
                    Description(d,part,s){change(it,true)}
                }
            }
        }
    }
}

@Composable private fun Description(d:Detail,part:Int,s:Shelf,pick:(Int)->Unit){
    var expanded by remember{mutableStateOf(false)}
    var comments by remember{mutableStateOf<List<Comment>?>(null)}
    var fail by remember{mutableStateOf("")}
    var loading by remember{mutableStateOf(false)}
    val scope=rememberCoroutineScope()
    val f=d.film
    LazyColumn(Modifier.fillMaxSize(),contentPadding=PaddingValues(horizontal=16.dp,vertical=6.dp)){
        item{
            Text(f.title,style=type.titleLarge,fontWeight=FontWeight.Bold)
            Text(listOf(f.owner,if(f.stat.isBlank())"" else f.stat+if(f.live)" 人气" else " 播放").filter{it.isNotBlank()}.joinToString("   ·   "),
                Modifier.padding(vertical=9.dp),color=colors.primary,style=type.labelLarge)
        }
        if(d.parts.size>1)item{
            LazyRow(horizontalArrangement=Arrangement.spacedBy(6.dp)){
                itemsIndexed(d.parts){i,p->FilterChip(part==i,{pick(i)},label={
                    Text("P"+(i+1)+"  "+p.label,Modifier.widthIn(max=165.dp),maxLines=1,overflow=TextOverflow.Ellipsis)
                })}
            }
        }
        if(f.live)return@LazyColumn
        if(d.desc.isNotBlank())item{
            Text(d.desc,Modifier.fillMaxWidth().clickable{expanded=!expanded}.padding(vertical=10.dp),maxLines=if(expanded)Int.MAX_VALUE else 3,
                style=type.bodyMedium,overflow=TextOverflow.Ellipsis,color=colors.onSurfaceVariant)
        }
        if(d.aid>0)item{
            HorizontalDivider()
            if(comments==null)TextButton(enabled=!loading,onClick={
                loading=true
                scope.launch {
                    try{comments=s.api.comments(d.aid);fail=""}catch(e:Exception){ensureActive();fail=e.explain()}finally{loading=false}
                }
            }){Text(if(loading)"加载中…" else if(fail.isEmpty())"查看热门评论" else "$fail · 重试")}
            else Text(if(comments.isNullOrEmpty())"暂无评论" else "热门评论",Modifier.padding(vertical=12.dp),style=type.titleMedium)
        }
        items(comments.orEmpty()){c->
            Text(c.name+" · "+views(c.likes).ifEmpty{"0"}+" 赞",color=colors.primary,style=type.labelMedium)
            Text(c.body,Modifier.padding(top=5.dp,bottom=17.dp),style=type.bodyMedium)
        }
    }
}
