PiliPixel 0.23.0 正式版，构建号 3601，适用于 Android 17 及以上的 ARM64 设备。沿用原签名，可从 0.22.1 直接覆盖升级。

**[下载 APK](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.23.0/PiliPixel-0.23.0-3601-arm64-v8a.apk)** · [备用 ZIP](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.23.0/PiliPixel-0.23.0-3601-arm64-v8a.zip) · [校验文件](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.23.0/SHA256SUMS.txt)

### 界面

升级 Material UI 至 1.14.0。启用 Material 3 Expressive 排版与按钮风格，保留自定义字号、动态色与纯黑主题。播放器使用新加载指示器，系统要求减少动画时显示静态图标。

### 点播

- 在允许自动播放且未要求仅 Wi-Fi 自动播放时，把地址查询与空播放器准备提前，与网络类型检查并行。仍按网络选择画质并核对播放进度。
- 对确认 Wi-Fi 的自动点播 HTTPS m4s 视频，按码率与起播倍速估算 6 秒前向缓存，默认上限按需从 4 MiB 提高至最多 8 MiB。可能增加内存和流量，用户保存的缓冲偏好和直播缓冲保持不变。
- 性能报告增加请求到首帧或复用就绪耗时、前向缓存上限、前 10 秒缓存暂停事件采样。启动缓冲信号包含非网络等待。

### 核验范围

已检查自动化测试、模拟器本地 AVC 与分离静音 AAC 样片、应用 ID 及签名兼容性。未实测 Pixel 10 在线首帧、弱网重缓冲及实际安装体验。保留 Flutter 3.47.9、定制 media-kit 和原播放内核。

签名 APK 共 25,341,003 字节，SHA-256 为 `dc584e544d3c7b1c506a8b00933a4c31ca286fee70921061937248c6e43ed493`。

[源码](https://github.com/treedlly-coder/Pili-pixel10/tree/e5f6f2670b200db6dd67225cbbac321a5affcf7d) · [相对 0.22.1 的变更](https://github.com/treedlly-coder/Pili-pixel10/compare/aa59c85ea8867afdb5b449a602c31055db1329b4...e5f6f2670b200db6dd67225cbbac321a5affcf7d) · [自动验证](https://github.com/treedlly-coder/Pili-pixel10/actions/runs/51881709862)
