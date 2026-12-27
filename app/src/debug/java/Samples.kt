package io.github.treedllycoder.pilipixel.nativeapp
object Samples {
    fun list(channel:Channel):Page?=Page((1..8).map{Film("$it",listOf("青山与海 · 夏日旅行手记","从一张地图读懂汉代交通","城市漫游 · 清晨的街巷","夜空中最亮的星")[(it-1)%4],"file:///android_asset/c$it.png","离线测试","00:06","2.6万")})
    fun detail(f:Film):Detail?=Detail(f,"仅供模拟器验收",listOf(Part(1,"第一集"),Part(2,"第二集")))
    fun sources():List<Stream>?=listOf(Stream(80,"avc1","asset:///sample.mp4","asset:///silence.m4a"))
}
