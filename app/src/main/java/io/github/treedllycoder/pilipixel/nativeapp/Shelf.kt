package io.github.treedllycoder.pilipixel.nativeapp

import android.app.Application
import android.webkit.CookieManager
import android.webkit.WebStorage
import androidx.compose.runtime.*
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.*
import org.json.JSONArray
import org.json.JSONObject

data class Grid(val list:List<Film> = emptyList(),val loading:Boolean=false,val message:String="",
                val page:Int=0,val cursor:String?=null,val done:Boolean=false)

class Shelf(app:Application):AndroidViewModel(app) {
    private val prefs=app.getSharedPreferences("native05",0)
    val api=Bili()
    var touch by mutableStateOf(prefs.getBoolean("touch",true))
    var auto by mutableStateOf(prefs.getBoolean("auto",true))
    var wifi by mutableStateOf(prefs.getBoolean("wifi",true))
    var next by mutableStateOf(prefs.getBoolean("next",true))
    var dynamic by mutableStateOf(prefs.getBoolean("dynamic",true))
    var useWeb by mutableStateOf(prefs.getBoolean("web",false))
    var quality by mutableIntStateOf(prefs.getInt("quality",116))
    fun save(){
        prefs.edit().putBoolean("touch",touch).putBoolean("wifi",wifi).putBoolean("auto",auto)
            .putBoolean("next",next).putBoolean("dynamic",dynamic).putBoolean("web",useWeb)
            .putInt("quality",quality).apply()
    }
    var selected by mutableStateOf(Channel.Feed)
    var sub by mutableStateOf<Channel?>(null)
    var mine by mutableStateOf(false)
    var login by mutableStateOf(false)
    var film by mutableStateOf<Film?>(null)
    var search by mutableStateOf("")
    private var query=""
    var account by mutableStateOf<Profile?>(null)
    var checking by mutableStateOf(false)
    var status by mutableStateOf("")
    val grids=mutableStateMapOf<Channel,Grid>()
    private val jobs=mutableMapOf<Channel,Job>()
    private var accountJob:Job?=null
    private var epoch=0
    private val recent=runCatching {
        JSONArray(prefs.getString("history","[]")).objects().map {
            Film(it.str("id"),it.str("title"),it.str("cover"),it.str("owner"),it.str("length"),it.str("stat"),it.optBoolean("live"))
        }.toMutableList()
    }.getOrDefault(mutableListOf())
    init {
        if(api.signedIn())verify()
        load(Channel.Feed)
    }
    fun verify(){
        accountJob?.cancel()
        accountJob=viewModelScope.launch {
            checking=true
            try {
                val p=api.profile()
                ensureActive()
                account=p
                status=if(p==null)"未检测到登录，请在官网完成验证" else ""
                if(p!=null){login=false;invalidate()}
            }catch(e:Exception){ensureActive();status=e.explain()}
            finally { if(isActive)checking=false }
        }
    }
    private fun invalidate(){
        epoch++
        jobs.values.forEach{it.cancel()};jobs.clear();grids.clear()
        load(Channel.Feed)
    }
    fun logout(){
        accountJob?.cancel()
        checking=true
        account=null
        film=null;sub=null
        clearRecent()
        CookieManager.getInstance().removeAllCookies{
            CookieManager.getInstance().flush()
            WebStorage.getInstance().deleteAllData()
            checking=false;status="";invalidate()
        }
    }
    fun record(f:Film) {
        recent.removeAll{it.id==f.id && it.live==f.live}
        recent.add(0,f)
        if(recent.size>100){
            val expired=recent.removeAt(recent.lastIndex)
            val edit=prefs.edit()
            prefs.all.keys.filter{it.startsWith("pos/"+expired.id+"/")}.forEach{edit.remove(it)}
            edit.apply()
        }
        prefs.edit().putString("history",JSONArray(recent.map{it.json()}).toString()).apply()
        grids[Channel.History]=Grid(recent.toList(),done=true)
    }
    fun clearRecent(){
        recent.clear()
        val edit=prefs.edit().remove("history")
        prefs.all.keys.filter{it.startsWith("pos/")}.forEach{edit.remove(it)}
        edit.apply()
        grids[Channel.History]=Grid(done=true)
    }
    fun position(id:String,cid:Long)=prefs.getLong("pos/$id/$cid",0)
    fun rememberAt(id:String,cid:Long,ms:Long){
        val fav=prefs.edit()
        if(ms<=0)fav.remove("pos/$id/$cid") else fav.putLong("pos/$id/$cid",ms)
        fav.apply()
    }
    fun searchNow(){
        query=search.trim()
        if(query.isNotBlank())load(Channel.Search)
    }
    fun open(c:Channel){
        if(c in listOf(Channel.History,Channel.Search,Channel.Stars,Channel.Later))sub=c
        else {mine=false;selected=c;sub=null}
        if(c!=Channel.Search && grids[c]==null)load(c)
    }
    fun load(c:Channel,more:Boolean=false){
        val prior=grids[c]?:Grid()
        if(c==Channel.History){grids[c]=Grid(recent.toList(),done=true);return}
        if(c==Channel.Search && query.isBlank())return
        if(more && (prior.loading||prior.done))return
        jobs[c]?.cancel()
        val start=epoch
        val page=if(more)prior.page+1 else 1
        val keep=if(more)prior.list else emptyList()
        val old=if(c==Channel.Search && !more)Grid() else prior
        grids[c]=old.copy(loading=true,message="",page=if(more)old.page else 0)
        jobs[c]=viewModelScope.launch {
            try {
                val result=Samples.list(c)?:api.list(c,page,query,if(more)prior.cursor else null,useWeb,account?.mid?:0)
                ensureActive()
                if(start!=epoch)return@launch
                val all=(keep+result.films).distinctBy{it.id}
                val done=all.size==keep.size || c==Channel.Later || (c==Channel.Search && query.contains("BV") && all.size==1)
                grids[c]=Grid(all,page=page,cursor=result.cursor,done=done)
            }catch(e:Exception){
                ensureActive()
                if(start==epoch)grids[c]=old.copy(loading=false,message=e.explain())
            }
        }
    }
}
