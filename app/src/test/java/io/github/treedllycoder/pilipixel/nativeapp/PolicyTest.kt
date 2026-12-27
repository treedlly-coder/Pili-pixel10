package io.github.treedllycoder.pilipixel.nativeapp
import org.json.JSONObject
import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Test

class PolicyTest {
    private fun item(id:Int=116)=JSONObject().put("id",id).put("width",1920).put("height",1080)
        .put("frameRate","60000/1001").put("codecs","avc1.640032").put("baseUrl","https://unit.invalid/video")
    @Test fun cinema(){ assertTrue(Policy.allowed(item())) }
    @Test fun portrait(){ assertTrue(Policy.allowed(item().put("width",1080).put("height",1920))) }
    @Test fun tiers(){ for(id in listOf(120,125,126,127))assertFalse(Policy.allowed(item(id))) }
    @Test fun rejectHeight(){assertFalse(Policy.allowed(item().put("height",1440)))}
    @Test fun transfers(){for(x in listOf("smpte2084","16",18,"hlg"))assertFalse(Policy.allowed(item().put("transfer",x)))}
    @Test fun rejectFlags(){for(k in listOf("is_hdr","hdr","is_dolby"))assertFalse(Policy.allowed(item().put(k,true)))}
    @Test fun rates(){for(x in listOf("120","24/0","NaN","-30","5/2/4"))assertFalse(Policy.allowed(item().put("frameRate",x)))}
    @Test fun codecs(){for(c in listOf("avc1","av01","hev1","hvc1"))assertTrue(Policy.allowed(item().put("codecs",c)))}
    @Test fun dolby(){assertFalse(Policy.allowed(item().put("codecs","dvhe.05")))}
    @Test fun live(){assertTrue(Policy.allowed(JSONObject().put("current_qn",400),true));assertFalse(Policy.allowed(JSONObject().put("current_qn",10000),true))}
    @Test fun merge(){
        val d=JSONObject().put("video",JSONArray().put(item(80)).put(item(120)).put(item()))
            .put("audio",JSONArray().put(JSONObject().put("id",30280).put("base_url","http://unit.invalid/a")))
        val tracks=Policy.dash(JSONObject().put("dash",d))
        assertEquals(listOf(116,80),tracks.map{it.quality})
        assertEquals("https://unit.invalid/a",tracks.first().audio)
        assertEquals(80,Policy.pick(tracks,80)?.quality)
    }
    @Test fun wifi(){assertFalse(Policy.auto(true,true,false));assertFalse(Policy.auto(false,false,true));assertTrue(Policy.auto(true,false,false))}
    @Test fun thumb(){assertEquals("https://i0.hdslb.com/a.jpg@320h_85q.webp","//i0.hdslb.com/a.jpg".thumbnail(320))}
    @Test fun preserveSigned(){for(s in listOf("https://i0.hdslb.com/a.jpg?q=x","https://host.com/a.jpg","https://i0.hdslb.com/a.gif"))assertEquals(s,s.thumbnail(32))}
    @Test fun encoded(){assertEquals("a=1&b=%E5%A4%A9%20%E7%A9%BA",WebQuery.query(mapOf("b" to "天 空","a" to 1)))}
    @Test fun emptyImage(){assertEquals("",WebQuery.key(JSONObject()))}
    @Test fun clockText(){assertEquals("01:00:05",clock(3605));assertEquals("00:00",clock(-1))}
    @Test fun queryContract(){
        val img=JSONObject().put("img_url","https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png")
            .put("sub_url","https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png")
        val key=WebQuery.key(img)
        assertEquals(32,key.length)
        assertEquals("bar=514&baz=1919810&foo=114&wts=1702204169&w_rid="+
            "6149fdadf571698ca7e6a567265cd0ee",WebQuery.query(mapOf("foo" to 114,"bar" to 514,"baz" to 1919810),key,1702204169))
    }
}
