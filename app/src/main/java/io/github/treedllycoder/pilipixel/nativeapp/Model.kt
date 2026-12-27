package io.github.treedllycoder.pilipixel.nativeapp

import org.json.JSONArray
import org.json.JSONObject
import java.net.URI
import java.net.URLEncoder
import java.security.MessageDigest
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

data class Film(val id:String, val title:String, val cover:String="", val owner:String="",
                val length:String="", val stat:String="", val live:Boolean=false) {
    fun json() = JSONObject().put("id",id).put("title",title).put("cover",cover)
        .put("owner",owner).put("length",length).put("stat",stat).put("live",live)
}
data class Part(val cid:Long,val label:String)
data class Detail(val film:Film,val desc:String,val parts:List<Part>,val aid:Long=0)
data class Stream(val quality:Int,val codec:String,val video:String,val audio:String?=null,
                  val hls:Boolean=false)
data class Comment(val name:String,val body:String,val likes:Long)
data class Profile(val name:String,val image:String,val mid:Long)
enum class Channel(val label:String) {
    Feed("推荐"), Hot("热门"), Live("直播"), Follow("动态"), Search("搜索"), History("历史记录"), Later("稍后再看"), Stars("我的收藏")
}
data class Page(val films:List<Film>,val cursor:String?=null)
fun JSONObject.arr(name:String)=optJSONArray(name)?:JSONArray()
fun JSONObject.obj(name:String)=optJSONObject(name)?:JSONObject()
fun JSONObject.str(name:String)=optString(name,"").takeUnless{it=="null"}.orEmpty()
fun JSONArray.objects()=(0 until length()).mapNotNull{optJSONObject(it)}
fun String.secure()=when {
    startsWith("//")->"https:$this"
    startsWith("http://")->"https://"+removePrefix("http://")
    startsWith("https://")->this
    else->""
}
fun String.thumbnail(height:Int):String {
    val src=secure()
    val uri=runCatching { URI(src) }.getOrNull()?:return src
    if(uri.host?.endsWith(".hdslb.com")!=true || uri.rawQuery!=null || uri.fragment!=null ||
        uri.userInfo!=null || '@' in src || !Regex("(?i)\\.(jpg|jpeg|png|webp)$").containsMatchIn(src)) return src
    return "$src@"+height.coerceIn(64,1080)+"h_85q.webp"
}
fun clock(seconds:Long):String {
    val t=seconds.coerceAtLeast(0)
    return if(t<3600) String.format(Locale.ROOT,"%02d:%02d",t/60,t%60)
        else String.format(Locale.ROOT,"%02d:%02d:%02d",t/3600,t/60%60,t%60)
}
fun views(n:Long)=when {
    n>=100000000->String.format(Locale.ROOT,"%.1f亿",n/1e8)
    n>=10000->String.format(Locale.ROOT,"%.1f万",n/1e4)
    n>0->n.toString()
    else->""
}
val labels=linkedMapOf(116 to "1080P60",112 to "1080P+",80 to "1080P",74 to "720P60",64 to "720P",32 to "480P",16 to "360P",6 to "240P")
fun label(q:Int)=labels[q]?:when(q){400->"蓝光";250->"超清";150->"高清";else->"流畅"}
object Policy {
    private val bad=Regex("hdr|dolby|杜比|dvh|dvav|dovi|hlg|arib.std.b67|smpte.?2084|\\bpq\\b|[248]k|2160p|1440p",RegexOption.IGNORE_CASE)
    fun fits(width:Int,height:Int,fps:Double)=width>=0 && height>=0 && max(width,height)<=1920 &&
        min(width,height)<=1080 && fps.isFinite() && fps in 0.0..60.5
    fun allowed(o:JSONObject,live:Boolean=false):Boolean {
        val q=o.optInt(if(live)"current_qn" else "id")
        if(if(live) q !in setOf(80,150,250,400) else q !in labels)return false
        val codec=o.str(if(live)"codec_name" else "codecs").lowercase()
        if(!live && listOf("avc1","av01","hev1","hvc1").none{codec.startsWith(it)})return false
        if(listOf("is_hdr","hdr","is_dolby").any{o.str(it) in listOf("true","1")})return false
        if(listOf("color_transfer","transfer_characteristics","transfer").any{o.str(it) in listOf("16","18")})return false
        if(bad.containsMatchIn(codec) || listOf("format","dynamic_range","hdr_type","video_range","color_transfer","transfer_characteristics","transfer","hdr").any{bad.containsMatchIn(o.str(it))})return false
        val rate=listOf("frameRate","frame_rate","fps").map{o.str(it)}.firstOrNull{it.isNotBlank() && it!="N/A"}?:"0"
        val frac=rate.split("/")
        val divisor=if(frac.size==1)1.0 else frac.getOrNull(1)?.toDoubleOrNull()?:return false
        if(frac.size>2 || divisor<=0 || !divisor.isFinite())return false
        return fits(o.optInt("width",0),o.optInt("height",0),(frac.first().toDoubleOrNull()?:return false)/divisor)
    }
    fun dash(o:JSONObject):List<Stream> {
        val dash=o.obj("dash")
        fun link(a:JSONObject)=a.str("baseUrl").ifEmpty{a.str("base_url")}.secure()
        val audio=dash.arr("audio").objects().filter { it.optInt("id") in setOf(30216,30232,30280) && link(it).isNotBlank() }
            .maxByOrNull{it.optInt("bandwidth")}?.let(::link)
        require(dash.arr("audio").length()==0 || audio!=null){"缺少可用音轨"}
        return dash.arr("video").objects().filter{allowed(it) && link(it).isNotBlank()}.map {
            Stream(it.optInt("id"),it.str("codecs").substringBefore("."),link(it),audio)
        }.sortedWith(compareByDescending<Stream>{it.quality}.thenBy{if(it.codec=="avc1")0 else 1})
    }
    fun pick(items:List<Stream>,target:Int)=items.firstOrNull{it.quality<=target}?:items.minByOrNull{it.quality}
    fun auto(enabled:Boolean,wifiOnly:Boolean,wifi:Boolean)=enabled && (!wifiOnly || wifi)
}
object WebQuery {
    private val order=intArrayOf(46,47,18,2,53,8,23,32,15,50,10,31,58,3,45,35,27,43,5,49,33,9,42,19,29,28,14,39,12,38,41,13)
    fun key(img:JSONObject):String {
        val source=listOf("img_url","sub_url").joinToString(""){img.str(it).substringAfterLast('/').substringBefore('.')}
        return if(source.length<64) "" else order.map{source[it]}.joinToString("")
    }
    fun query(args:Map<String,Any>,key:String="",time:Long=System.currentTimeMillis()/1000):String {
        fun enc(s:String)=URLEncoder.encode(s,"UTF-8").replace("+","%20").replace("%7E","~")
        val params=if(key.isEmpty())args else args+("wts" to time)
        val q=params.toSortedMap().entries.joinToString("&"){(k,v)->
            val raw=v.toString()
            enc(k)+"="+enc(if(key.isNotEmpty())raw.replace(Regex("[!'()*]"),"") else raw)
        }
        if(key.isEmpty())return q
        val md=MessageDigest.getInstance("MD5").digest((q+key).toByteArray())
        return q+"&w_rid="+md.joinToString(""){"%02x".format(it)}
    }
}
