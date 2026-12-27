package io.github.treedllycoder.pilipixel.nativeapp

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.view.SurfaceView
import androidx.media3.common.*
import androidx.media3.datasource.*
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.*
import androidx.media3.session.MediaSession

fun wifi(ctx:Context):Boolean {
    val cm=ctx.getSystemService(ConnectivityManager::class.java)
    return cm.getNetworkCapabilities(cm.activeNetwork)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)==true
}
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
class Playback(ctx:Context,private val live:Boolean) {
    val player=ExoPlayer.Builder(ctx)
        .setAudioAttributes(AudioAttributes.DEFAULT,true)
        .setHandleAudioBecomingNoisy(true)
        .setVideoChangeFrameRateStrategy(C.VIDEO_CHANGE_FRAME_RATE_STRATEGY_ONLY_IF_SEAMLESS)
        .build()
    private val session=MediaSession.Builder(ctx,player).build()
    private val http=DefaultHttpDataSource.Factory().setUserAgent(UA)
        .setDefaultRequestProperties(mapOf("Referer" to if(live)"https://live.bilibili.com/" else SITE))
        .setConnectTimeoutMs(8000).setReadTimeoutMs(13000)
    private val ds=DefaultDataSource.Factory(ctx,http)
    private val direct=ProgressiveMediaSource.Factory(ds)
    private val adaptive=DefaultMediaSourceFactory(ds)
    private val allowed=object:Player.Listener {
        override fun onTracksChanged(tracks:Tracks){
            for(group in tracks.groups) {
                if(group.type!=C.TRACK_TYPE_VIDEO)continue
                for(i in 0 until group.length)if(group.isTrackSelected(i)){
                    val f=group.getTrackFormat(i)
                    if(!Policy.fits(f.width.coerceAtLeast(0),f.height.coerceAtLeast(0),f.frameRate.coerceAtLeast(0f).toDouble()) ||
                        f.colorInfo?.colorTransfer in setOf(C.COLOR_TRANSFER_ST2084,C.COLOR_TRANSFER_HLG) ||
                        f.sampleMimeType==MimeTypes.VIDEO_DOLBY_VISION) {
                        player.stop()
                        unsupported()
                        return
                    }
                }
            }
        }
    }
    var unsupported:()->Unit={}
    init {
        player.addListener(allowed)
        player.trackSelectionParameters=player.trackSelectionParameters.buildUpon()
            .setMaxVideoSize(1920,1920).setMaxVideoFrameRate(60).build()
    }
    fun start(track:Stream,pos:Long,play:Boolean,speed:Float){
        val video=MediaItem.Builder().setUri(track.video).apply {
            if(track.hls)setMimeType(MimeTypes.APPLICATION_M3U8)
        }.build()
        val source=when {
            track.hls->adaptive.createMediaSource(video)
            track.audio!=null->MergingMediaSource(true,true,direct.createMediaSource(video),
                direct.createMediaSource(MediaItem.fromUri(track.audio)))
            else->direct.createMediaSource(video)
        }
        player.setMediaSource(source)
        if(pos>0 && !live)player.seekTo(pos)
        player.setPlaybackSpeed(if(live)1f else speed)
        player.playWhenReady=play
        player.prepare()
    }
    fun release(){player.removeListener(allowed);session.release();player.release()}
}
