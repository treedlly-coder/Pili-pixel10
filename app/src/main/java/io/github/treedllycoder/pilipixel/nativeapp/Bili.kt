package io.github.treedllycoder.pilipixel.nativeapp

import android.text.Html
import android.webkit.CookieManager
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okhttp3.*
import org.json.JSONObject
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

const val SITE="https://www.bilibili.com/"
const val API="https://api.bilibili.com"
const val LIVE="https://api.live.bilibili.com"
const val UA="Mozilla/5.0 (Linux; Android 17; Pixel 10) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36"
class ServiceError(val code:Int,message:String):IOException(message)
fun Throwable.explain()=when(this) {
    is ServiceError->when(code) {
        -101->"登录后即可查看"
        -352,-412,412->"请求受限，请稍后再试或重新登录"
        else->message?:"请求失败"
    }
    is java.net.UnknownHostException->"无法连接网络，请检查网络设置"
    is java.net.SocketTimeoutException->"连接超时，请重试"
    is IllegalArgumentException->message?:"没有可播放的视频"
    else->"暂时无法加载，请稍后重试"
}

class Bili {
    private val client=OkHttpClient.Builder().followRedirects(false)
        .connectTimeout(7,TimeUnit.SECONDS).callTimeout(14,TimeUnit.SECONDS).build()
    private var key=""
    private var expiry=0L
    private val gate=Mutex()
    private val cookies get()=CookieManager.getInstance()
    fun signedIn()=cookies.getCookie(API)?.split(';')?.any{it.trim().startsWith("SESSDATA=")}==true

    private suspend fun fetch(path:String,params:Map<String,Any> = emptyMap(),sign:Boolean=false,referer:String=SITE):JSONObject {
        val base=if(path.startsWith("/"))API+path else path
        val query=WebQuery.query(params,if(sign)webKey() else "")
        val url=base+if(query.isEmpty())"" else "?$query"
        val request=Request.Builder().url(url).header("User-Agent",UA).header("Referer",referer)
            .header("Accept","application/json").header("Cookie",cookies.getCookie(base).orEmpty()).build()
        return suspendCancellableCoroutine { cont->
            val call=client.newCall(request)
            cont.invokeOnCancellation{call.cancel()}
            call.enqueue(object: Callback {
                override fun onFailure(call:Call,e:IOException){cont.resumeWithException(e)}
                override fun onResponse(call:Call,response:Response) {
                    val result=runCatching {
                        response.use { r->
                            if(!r.isSuccessful) throw ServiceError(r.code,"服务暂不可用（HTTP "+r.code+"）")
                            val raw=JSONObject(r.body?.string().orEmpty())
                            val code=raw.optInt("code",-1)
                            if(code!=0 && !(path.endsWith("/nav") && code == -101))
                                throw ServiceError(code,raw.str("message").take(90).ifEmpty{"服务暂不可用"})
                            raw
                        }
                    }
                    cont.resumeWith(result)
                }
            })
        }
    }
    private fun JSONObject.data()=obj("data")
    private suspend fun nav():JSONObject {
        val data=fetch("/x/web-interface/nav").data()
        key=WebQuery.key(data.obj("wbi_img"))
        expiry=System.currentTimeMillis()+3600_000
        return data
    }
    private suspend fun webKey()=gate.withLock{
        if(key.isBlank() || System.currentTimeMillis()>expiry)nav()
        key.ifEmpty{throw ServiceError(-1,"无法初始化视频服务")}
    }
    suspend fun profile():Profile?=gate.withLock{
        val o=nav()
        if(o.optBoolean("isLogin"))Profile(o.str("uname"),o.str("face").secure(),o.optLong("mid")) else null
    }
    private fun card(o:JSONObject):Film? {
        val bv=o.str("bvid").ifEmpty{o.str("bv_id")}
        val id=bv.ifEmpty{o.obj("player_args").str("aid").ifEmpty{o.str("param")}}
        if(!Regex("BV[0-9a-zA-Z]{10}|[1-9][0-9]{0,18}").matches(id))return null
        val title=Html.fromHtml(o.str("title"),Html.FROM_HTML_MODE_LEGACY).toString().trim()
        if(title.isBlank())return null
        val author=o.obj("owner").str("name").ifBlank{o.str("author")}.ifBlank{o.obj("args").str("up_name")}
            .ifBlank{o.obj("upper").str("name")}.ifBlank{o.str("desc").substringBefore('·').take(28)}
        val duration=o.str("duration").ifBlank{o.obj("player_args").str("duration")}
        val count=o.obj("stat").optLong("view",o.optLong("play",o.obj("cnt_info").optLong("play",0)))
        return Film(id,title,o.str("pic").ifBlank{o.str("cover")}.secure(),author,
            duration.toLongOrNull()?.takeIf{it>0}?.let(::clock)?:duration.ifBlank{o.str("cover_right_text")},
            views(count).ifBlank{o.str("cover_left_text_1")})
    }
    suspend fun list(channel:Channel,page:Int,q:String,offset:String?,web:Boolean,mid:Long):Page=withContext(Dispatchers.IO) {
        val pn=mapOf("pn" to page,"ps" to 20)
        var cursor:String?=null
        val items=when(channel) {
            Channel.Feed->if(web) {
                fetch("/x/web-interface/wbi/index/top/feed/rcmd",mapOf("feed_version" to "V8","version" to 1,"homepage_ver" to 1,
                    "ps" to 20,"fresh_idx" to page,"brush" to page,"fresh_type" to 4),true).data().arr("item").objects()
                    .filter{it.str("goto")=="av"}.mapNotNull(::card)
            } else {
                val args=mapOf("build" to 8430300,"c_locale" to "zh_CN","channel" to "master","column" to 2,"device" to "phone",
                    "device_name" to "android","device_type" to 0,"disable_rcmd" to 0,"flush" to 8,"fnval" to 976,
                    "fnver" to 0,"force_host" to 2,"https_url_req" to 1,"idx" to (offset?: "0"),"mobi_app" to "android_i",
                    "platform" to "android","player_net" to 1,"pull" to (page==1),"qn" to 32,"s_locale" to "zh_CN","voice_balance" to 0)
                val rows=fetch("https://app.bilibili.com/x/v2/feed/index",args).data().arr("items").objects()
                cursor=rows.lastOrNull()?.str("idx")
                rows.filter{it.str("card_goto")=="av" && it.isNull("ad_info")}.mapNotNull(::card)
            }
            Channel.Hot->fetch("/x/web-interface/popular",pn).data().arr("list").objects().mapNotNull(::card)
            Channel.Search-> {
                val direct=Regex("BV[0-9a-zA-Z]{10}").find(q)?.value
                if(direct!=null)listOf(detail(Film(direct,q)).film)
                else fetch("/x/web-interface/wbi/search/type",mapOf("keyword" to q,"search_type" to "video","page" to page,"page_size" to 20),true)
                    .data().arr("result").objects().mapNotNull(::card)
            }
            Channel.Follow->{
                val root=fetch("/x/polymer/web-dynamic/v1/feed/all",mapOf("type" to "video","offset" to offset.orEmpty(),"page" to page),true).data()
                cursor=root.str("offset")
                root.arr("items").objects().mapNotNull {
                    val m=it.obj("modules")
                    val v=m.obj("module_dynamic").obj("major").obj("archive")
                    card(v)?.copy(owner=m.obj("module_author").str("name"),length=v.str("duration_text"),stat=v.obj("stat").str("play"))
                }
            }
            Channel.Later->fetch("/x/v2/history/toview").data().arr("list").objects().mapNotNull(::card)
            Channel.Stars->{
                val folder=fetch("/x/v3/fav/folder/created/list-all",mapOf("up_mid" to mid)).data().arr("list").objects().firstOrNull()
                if(folder==null) emptyList() else fetch("/x/v3/fav/resource/list",pn+("media_id" to folder.optLong("id"))).data().arr("medias").objects().mapNotNull(::card)
            }
            Channel.Live->fetch("$LIVE/xlive/web-interface/v1/second/getUserRecommend",mapOf("page" to page,"page_size" to 20,"platform" to "web"),referer="https://live.bilibili.com/")
                .data().arr("list").objects().mapNotNull {
                    val id=it.str("roomid").ifEmpty{it.str("room_id")}
                    if(id.toLongOrNull()==null)null else Film(id,it.str("title"),it.str("cover").ifBlank{it.str("user_cover")}.secure(),it.str("uname"),"直播",views(it.optLong("online")),true)
                }
            Channel.History->emptyList()
        }
        Page(items.distinctBy{it.id},cursor)
    }
    suspend fun detail(f:Film):Detail=withContext(Dispatchers.IO){
        if(f.live)return@withContext Detail(f,"",listOf(Part(f.id.toLong(),"直播")))
        val key=if(f.id.startsWith("BV"))"bvid" else "aid"
        val d=fetch("/x/web-interface/view",mapOf(key to f.id)).data()
        val parts=d.arr("pages").objects().map{Part(it.optLong("cid"),it.str("part"))}.filter{it.cid>0}
            .ifEmpty{listOf(Part(d.optLong("cid"),"正片"))}
        require(parts.first().cid>0){"暂无可用分集"}
        Detail(card(d)?:f,d.str("desc"),parts,d.optLong("aid"))
    }
    suspend fun comments(aid:Long):List<Comment> =withContext(Dispatchers.IO){
        fetch("/x/v2/reply",mapOf("type" to 1,"oid" to aid,"sort" to 2,"pn" to 1,"ps" to 20)).data().arr("replies").objects().map{
            Comment(it.obj("member").str("uname"),it.obj("content").str("message"),it.optLong("like"))
        }
    }
    suspend fun sources(d:Detail,index:Int):List<Stream> =withContext(Dispatchers.IO){
        val id=d.film.id
        val result=if(d.film.live) live(id) else {
            val args=mapOf("bvid" to id,"cid" to d.parts[index].cid,"fnval" to 2064,"qn" to 116,"fnver" to 0,"fourk" to 0,"web_location" to 1315873)
            val data=fetch("/x/player/wbi/playurl",args,true,SITE+"video/$id").data()
            Policy.dash(data)
        }
        require(result.isNotEmpty()){if(d.film.live)"未开播或没有兼容线路" else "没有可用的 SDR 视频流，请检查登录状态"}
        result
    }
    private suspend fun live(id:String):List<Stream> {
        val root=fetch("$LIVE/xlive/web-room/v2/index/getRoomPlayInfo",mapOf("room_id" to id,"protocol" to "0,1",
            "format" to "0,1,2","codec" to "0,1","qn" to 400,"platform" to "web","ptype" to 8),true,"https://live.bilibili.com/$id")
            .data().obj("playurl_info").obj("playurl")
        return buildList {
            for(s in root.arr("stream").objects())for(fmt in s.arr("format").objects())for(c in fmt.arr("codec").objects()){
                val hls="hls" in s.str("protocol_name")
                if(!Policy.allowed(c,true)||(!hls && c.str("codec_name")!="avc"))continue
                for(host in c.arr("url_info").objects().take(2)){
                    val url=(host.str("host")+c.str("base_url")+host.str("extra")).secure()
                    if(url.isNotBlank())add(Stream(c.optInt("current_qn"),c.str("codec_name"),url,hls=hls))
                }
            }
        }.sortedWith(compareByDescending<Stream>{it.hls}.thenByDescending{it.quality})
    }
}
