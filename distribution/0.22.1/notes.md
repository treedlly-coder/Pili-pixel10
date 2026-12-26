PiliPixel 0.22.1 正式版适用于 Android 17 及以上的 ARM64 设备，构建号 3401。沿用 0.21.0 和 0.22.0 原签名，可直接覆盖安装，无需卸载。

**[下载签名 APK](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.22.1/PiliPixel-0.22.1-3401-arm64-v8a.apk)** · [备用 ZIP](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.22.1/PiliPixel-0.22.1-3401-arm64-v8a.zip) · [SHA-256](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.22.1/SHA256SUMS.txt)

### 0.22.1 修复

- 同一分 P 的播放信息查询失败后可以重试。地址返回时如果空播放器已经在创建，优先复用该任务，额外等待上限为 160 毫秒。
- 推荐页自动首刷为空时保留同一账号已过滤的缓存卡片。切换推荐账号会清除旧快照并阻止旧请求回写。导入的账号未指定主账号时清理旧登录状态。
- 修正普通 HTTP 封面缩略图请求和回退图的显示效果。内存命中判断覆盖回退图。
- Windows 离线签名工具可识别原签名旧包，校验文件名与内部构建号。补充空目录、多个旧包、错误构建号测试。

### 从 0.21.0 升级

单一 App 推荐源的快照有效期为 60 分钟。滚动时分批加载封面。自动播放时并行准备播放器和点播地址，不再在首页闲置预热。继续使用 1080p60 SDR 上限，保留原有音频、渲染后端和 0.22.0 的 DEX 压缩。

签名 APK 为 25,287,755 字节，SHA-256 为 `7e6ee5a19b0e4c6300f59c0011433fb7de037f16e43fdec3c26367a7f7294a49`。模拟器验证使用离线样片，Pixel 10 实机的在线播放、触感和功耗仍需实测。

[源码](https://github.com/treedlly-coder/Pili-pixel10/tree/aa59c85ea8867afdb5b449a602c31055db1329b4) · [相对 0.22.0 的变更](https://github.com/treedlly-coder/Pili-pixel10/compare/4076ebdef38facde308bc3cc1ed5be35d5055774...aa59c85ea8867afdb5b449a602c31055db1329b4) · [自动验证](https://github.com/treedlly-coder/Pili-pixel10/actions/runs/51866824083)
