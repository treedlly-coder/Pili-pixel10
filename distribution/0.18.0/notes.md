适用于 Android 17（API 37）及以上的 ARM64 设备，针对 Pixel 10 和 Tensor G5 优化。构建号 2401。

**[下载签名 APK](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.18.0/PiliPixel-0.18.0-2401-arm64-v8a.apk)** · [备用 ZIP](https://github.com/treedlly-coder/Pili-pixel10/releases/download/pixel10-v0.18.0/PiliPixel-0.18.0-2401-arm64-v8a.zip)

已安装 PiliPixel 0.17 的用户可直接覆盖升级。备用 ZIP 内含同一份 APK，解压后安装。GitHub 自动生成的 Source code 为源码。

### 更新内容

- 推荐页减少重复布局和裁剪，快速滑动时延后加载封面，减速后优先显示可见卡片。
- 调整显示模式初始化与生命周期处理，减少刷新率重复采样。
- 保持 1080p60 SDR 限制，修正帧率小幅偏差引起的误判。
- 移除第三方评论检测接口及相关设置，保留内置检查。
- 加入 ARM64 原生库 16 KB 对齐检查。

APK SHA-256

`11866e5b12e982eb454af310142402479cabc275062d2d67808ebe24e3d98679`

[构建与测试记录](https://github.com/treedlly-coder/Pili-pixel10/actions/runs/51550370128) · [项目说明](https://github.com/treedlly-coder/Pili-pixel10/blob/pixel10-v0.18.0/PIXEL10.md)
