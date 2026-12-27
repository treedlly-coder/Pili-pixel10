# PiliPixel Native 0.5.0

为 Pixel 10 和 Android 17 重写的独立 Android 客户端。应用 ID 为 `io.github.treedllycoder.pilipixel.nativeapp`。可和 0.27.1 日用版同时安装，两者不共享登录、设置或历史记录。请保留稳定版。

## 开始使用

- 推荐默认来自 App 接口。若该接口受限，可在“我的”手动启用网页端推荐。搜索框也支持 BV 号或包含 BV 号的链接。
- 登录使用哔哩哔哩官方 HTTPS 网页。网页完成后可点“完成登录”检查会话。不会导入其他客户端的 Cookie。
- 首页提供推荐、热门和直播。动态只列关注视频。资料库提供本机历史、稍后再看与默认收藏夹。视频详情支持切换分集、速度、可用清晰度和编码，普通投稿可按需查看热门评论。
- 自动播放默认只在 Wi-Fi 下生效。蜂窝网络可手动点播。按返回键先退出全屏，再返回列表。进入后台暂停，不提供后台音频、画中画、下载、弹幕、无痕、WebDAV 或 AI 总结。
- 这是首个原生版本。旧客户端的复杂评论交互、私信、专栏、完整番剧功能及账户分配设置尚未迁移。第三方接口的可用性、地区、会员资格和内容权限由服务端决定。

## 构建与验证

采用 JDK 17、Gradle 9.3.1 和 Android SDK 37。可直接使用安装好的 Gradle。无需 Flutter SDK。正式包仅支持 API 37 及更高版本。

```sh
gradle :app:testDebugUnitTest :app:assembleRelease
```

CI 从版本号 50000 开始，按工作流编号和重跑次数递增。发布构建启用 R8 及资源压缩。仓库不保存生产密钥，Actions 仅输出未签名的正式包。自行签名时请使用独立的应用 ID 或自行保管密钥。

调试构建专供离线回归使用，应用 ID 后缀为 `.test`。只在该构建中加载测试卡片、本地生成的图片和六秒钟的无声分离音视频。请勿将调试包交付用户。

```sh
python3 ci/fixtures.py
gradle -PemulatorTest=1 :app:assembleDebug
```

播放器采用 Media3、SurfaceView 及 MergingMediaSource。自动化界面检查使用隔离的模拟器并关闭网络。覆盖真实解码、分集、退后台暂停和系统字号变化。网络接口与真实设备表现需要另外验证。

## 许可与来源

以 PiliPixel 0.27.1 的接口规则、画质限制和离线测试片段为基础。沿用 [PiliNara](https://github.com/Starfallan/PiliNara) 与 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) 的开源许可，见 LICENSE。非哔哩哔哩官方客户端。
