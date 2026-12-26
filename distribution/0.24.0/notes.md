PiliPixel 0.24.0 正式版，构建号 3801，适用于 Android 17 及以上的 ARM64 设备。沿用原签名，可从 0.23.1 直接覆盖升级。

**[下载 APK](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.24.0/PiliPixel-0.24.0-3801-arm64-v8a.apk)** · [备用 ZIP](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.24.0/PiliPixel-0.24.0-3801-arm64-v8a.zip) · [校验文件](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.24.0/SHA256SUMS.txt)

### 底栏与动效

- 底栏改为 58 dp 纯图标布局，保留安全区、未读角标、触觉反馈、长按提示、无障碍标签和重复点按操作。选中胶囊随目标移动。
- 首页分类指示器、搜索栏与底栏收放采用统一的短过渡。竖屏播放与暂停图标连续形变，进度波浪在暂停时收平。支持系统减少动画。

### 性能监控

- 到「设置 → 关于 → 本次运行性能」查看摘要，可展开详情、刷新或复制完整记录。
- 对已取到地址后再手动创建播放器的路径，单列取址耗时与手动点击后的等待时间。显示新建与复用、画质切换、码率、分辨率、帧率、预读容量判定和重试次数。无法观测的字段留空。
- 最近 20 次成功就绪仅保存在内存中。新建首帧与复用就绪分组计算，少于 10 次不报该组 P95。滚动不足 60 帧不报比例或分位数。温控、网络类型、省电、进程 RSS 和图片缓存按查看时的状态展示。
- 不新增监控 SDK，不上传性能记录，不改变自动播放、解码或缓冲上限。

### 验证范围

自动化测试、静态分析、模拟器深浅色与多字号冷启动、本地 AVC 和分轨静音 AAC、离线签名及原版证书兼容性。未在 Pixel 10 真机测量线上首帧、120 Hz 动画帧耗时与覆盖安装保留状态。

签名 APK 共 25,340,909 字节，SHA-256 为 `9c295bfbb06955ec3047825c134a150d23514c299b292fc714184ee108291d28`。

[源码](https://github.com/treedlly-coder/Pili-pixel10/tree/760f139a685c583a524391270011bdeb29ac35bc) · [相对 0.23.1 的变更](https://github.com/treedlly-coder/Pili-pixel10/compare/f0537c4a82becae752602359ea177791cf18b101...760f139a685c583a524391270011bdeb29ac35bc) · [自动验证](https://github.com/treedlly-coder/Pili-pixel10/actions/runs/51918624243)
