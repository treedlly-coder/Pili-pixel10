PiliPixel 0.23.1 正式版，构建号 3701，适用于 Android 17 及以上的 ARM64 设备。沿用原签名，可从 0.23.0 直接覆盖升级。

**[下载 APK](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.23.1/PiliPixel-0.23.1-3701-arm64-v8a.apk)** · [备用 ZIP](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.23.1/PiliPixel-0.23.1-3701-arm64-v8a.zip) · [校验文件](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.23.1/SHA256SUMS.txt)

### 点播与缓冲

- 修复全屏升档和重试的预读策略。打开满足扩容条件的点播流前复核网络，仅确认 Wi-Fi 时允许自动扩大前向上限，最高 8 MiB。网络检测失败时不自动升级全屏画质，也不覆盖网络对应的画质设置。
- 沿用已保存的手动缓冲参数。需要恢复自动时，进入视频设置，点“缓冲大小”或“缓冲时长”，选择“恢复自动”。该操作同时移除两项点播覆盖。未改动默认值直接确认也能保持自动。
- 前 10 秒缓存暂停统计新增采样状态、次数和估算时长。暂停、拖动、重试或换源会提前结束已开始的采样。采样可能遗漏很短的停顿。

### 界面与体积

恢复 Material 3 Expressive 填充按钮的按压形变，补齐实际使用的 material_ui 预测性返回补丁，移除旧加载图。保留 1080p60 SDR 上限，依赖版本不变。

### 核验范围

已核对自动化测试、模拟器本地 AVC 与分离静音 AAC 播放、缓冲设置恢复、应用 ID 和签名兼容性。未在 Pixel 10 真机上实测在线起播、切网流量、手势或覆盖安装后的账号状态。

签名 APK 共 25,316,333 字节，SHA-256 为 `35009584c9bfe1ed19559072df86cda967980e7bffd1fef3d57a03ff1667c800`。

[源码](https://github.com/treedlly-coder/Pili-pixel10/tree/f0537c4a82becae752602359ea177791cf18b101) · [相对 0.23.0 的变更](https://github.com/treedlly-coder/Pili-pixel10/compare/e5f6f2670b200db6dd67225cbbac321a5affcf7d...f0537c4a82becae752602359ea177791cf18b101) · [自动验证](https://github.com/treedlly-coder/Pili-pixel10/actions/runs/51909160786)
