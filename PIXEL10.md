# PiliPixel 0.11.1

本版合并原定的两轮功能精简和界面改造。界面统一使用 Material 3 Expressive，保留系统动态配色、深浅色和无障碍调节。视频支持普通评论、字幕、选集和画中画。点播上限为 1080p60 SDR，直播最高为蓝光档，保留在线缓冲。应用退入后台且未进入系统画中画时暂停播放。

不再提供视频及直播弹幕、直播聊天、离线视频、听视频、后台音频模式、超分、HDR 和杜比选项。升级或导入旧设置时过滤失效选项，不清理已有下载文件。需要导出旧版缓存的用户请先在旧版处理。

本分支基于 [PiliNara](https://github.com/Starfallan/PiliNara) 和 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)。沿用上游许可证。原版构建方式保留，使用下方专用流程生成定制包。

## 安装与迁移

从 0.11.1 起，PiliPixel 使用固定的 Android 应用 ID `io.github.treedllycoder.pilipixel10` 和专用签名证书。后续安装较高构建号的同签名 APK 时，直接确认系统更新即可。若 Android 提示签名冲突，请保留已安装版本并先核对证书，不要先卸载。

旧版 `Pili-pixel10 预览` 的应用 ID 以 `.preview` 结尾，使用临时签名，可与 PiliPixel 并存。首次迁移请按以下步骤操作。

1. 在旧版打开「设置 → 关于 → 导入/导出所有数据 → 导出到压缩包」。压缩包包含账号信息，请仅在本机保管。
2. 在 PiliPixel 的相同位置选择「从压缩包导入」，核对来源后确认。若只想转移设置，可用「导入/导出设置」并重新登录。
3. 验证账号、设置、播放和快捷方式后，再决定是否删除旧版。WebDAV 使用新应用名建立目录，请先从旧客户端导出所需数据。

## 构建与签名

[GitHub Actions](https://github.com/treedlly-coder/Pili-pixel10/actions/workflows/pixel10.yml) 负责测试、构建和校验 ARM64 包。工作流仅有代码读取权限，不接触私钥，不自动发布。构建产物保留 14 天。`.unsigned` 文件只供维护者签名，不可直接安装。

- 保留 `pixel10.yml` 工作流和应用 ID。构建号为运行序号乘以 100 加重试序号，重试序号限定 1 至 99。不要通过重跑旧提交发布新版本。
- 新版本先更新 `lib/scripts/pixel10.sh` 中的版本名。推送至 `pixel10/dev` 会触发测试和构建，仅修改 Markdown 时跳过。本地构建需在独立 Flutter SDK 下执行 `pwsh -File lib/scripts/patch.ps1 android`，再设置递增的 `PILIPIXEL_VERSION_CODE` 并运行 `bash lib/scripts/pixel10.sh`。
- 从可信的同一次构建取回两个产物并校验摘要。在仓库外解压到 `$STAGE`。在本机私密目录 `$KEYDIR` 保管 `PiliPixel-signing.p12` 和 `PiliPixel-keystore-password.txt`，别名为 `pilipixel`。不要将密钥库或密码提交、打印或上传到 Actions。
- 在仓库根目录使用 JDK 17 或更新版本运行以下命令。`$PREVIOUS` 指向上一份实际交付的已签名 APK。签名前先检查下载文件、包名、旧包签名、证书指纹和版本号。仅首次建立签名基线时省略上一个 APK。

```bash
bash lib/scripts/sign-pilipixel.sh "$STAGE/apksig.jar" "$STAGE"/PiliPixel-*.unsigned "$KEYDIR" "$PREVIOUS"
```

签名器会复核 APK v2 和 v3 签名，生成 APK 与 SHA-256 校验文件。证书 SHA-256 必须与 `lib/scripts/pilipixel-cert.sha256` 一致。丢失密钥时停止发布并恢复备份，不可用临时密钥替代。

如需在应用内显示更新，在对应 `pixel10-vX.Y.Z` 的 GitHub Release 中提供 `PiliPixel-X.Y.Z-构建号-arm64-v8a.apk` 和校验文件。应用只推荐版本名匹配、构建号更高的 ARM64 正式文件，预发布版本遵循应用内设置，下载后由用户确认安装。

## Pixel 10 真机检查清单

- 长按桌面图标，确认只有搜索快捷方式，进入后打开 PiliPixel。
- 切换系统深浅色和动态配色，检查主页底栏、设置分组、搜索框和播放器菜单。外观设置中不应出现悬浮底栏、首页渐变或透明度调节选项。
- 导入旧版设置并重启。检查设置搜索、全屏布局和视频菜单，确认已删除的功能不会恢复。
- 分别播放横屏 1080p60、竖屏 1080p 和仅有低清晰度的内容。检查画质列表、字幕、普通评论时间跳转、暂停和拖动进度条。
- 播放直播，切换清晰度并进入系统画中画。确认小窗没有弹幕操作，关闭小窗后不再出声。
- 关闭自动画中画，测试返回桌面、锁屏和拔出耳机时是否暂停。开启画中画后确认系统小窗正常播放。
- 在“关于”核对版本号、提交和仓库链接。确认检查更新只显示更高构建号的对应安装包。
- 在已有 PiliPixel 上直接安装下一版，确认系统提示更新，账号、设置与本地记录仍然可用。
