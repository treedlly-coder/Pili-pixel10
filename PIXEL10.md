# Pili-pixel10 0.11.0

本版合并原定的两轮功能精简和界面改造。界面统一使用 Material 3 Expressive，保留系统动态配色、深浅色和无障碍调节。视频支持普通评论、字幕、选集和画中画。点播上限为 1080p60 SDR，直播最高为蓝光档，保留在线缓冲。应用退入后台且未进入系统画中画时暂停播放。

不再提供视频及直播弹幕、直播聊天、离线视频、听视频、后台音频模式、超分、HDR 和杜比选项。升级或导入旧设置时过滤失效选项，不清理已有下载文件。需要导出旧版缓存的用户请先在旧版处理。

本分支基于 [PiliNara](https://github.com/Starfallan/PiliNara) 和 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)。沿用上游许可证。原版构建方式保留，使用下方专用流程生成定制包。

## 安装和回退

在 [Pili-pixel10 ARM64](https://github.com/treedlly-coder/Pili-pixel10/actions/workflows/pixel10.yml) 打开成功的运行记录，下载 Artifacts 中的压缩包，解压后安装 APK。可在解压目录执行 `sha256sum --check *.sha256` 核对文件。

| 用途 | Android 应用 ID | 签名和更新 |
| --- | --- | --- |
| 预览版 | `io.github.treedllycoder.pilipixel10.preview` | 每次 CI 使用临时调试签名，只用于测试。不同构建之间可能需要先卸载预览版，卸载会清除其本地数据。 |
| 正式版 | `io.github.treedllycoder.pilipixel10` | 使用独立的固定密钥。同签名、版本号递增时支持覆盖安装。 |

两个版本都可以保留原版 PiliNara。首次启动各自使用独立数据目录，建议先保留原客户端。回退时打开原客户端即可。如更改过系统默认链接，请在 Android 应用设置中重新选择打开方式。

## 构建

推送代码到 `pixel10/dev` 会触发 ARM64 预览构建，只有 Markdown 文件变化时跳过。构建产物保存 14 天。工作流只读仓库，不会自动创建 Release。

本地构建需要与 pubspec.yaml 一致的 Flutter、JDK 17、Android SDK 37 和 PowerShell。使用独立、干净的 Flutter SDK 和项目副本，原项目的补丁脚本会重置 Flutter 仓库并修改包缓存。设置好 FLUTTER_ROOT 和 ANDROID_HOME 后在项目根目录运行以下命令。

```bash
export GITHUB_WORKSPACE="$PWD"
pwsh -File lib/scripts/patch.ps1 android
bash lib/scripts/pixel10.sh preview
```

CI 会在独立的最小 Flutter 工程中运行更新筛选、视频策略和播放器布局测试，避免 Android 构建依赖 Linux 桌面开发库。

## 正式版维护

1. 在本地安全保存并备份专用签名密钥。把密钥库的 Base64 文本存为 GitHub Actions Secret `PIXEL10_KEYSTORE_BASE64`。另将含 `storeFile=pixel10.jks`、`storePassword`、`keyAlias` 和 `keyPassword` 四行的 Java properties 文件以 Base64 编码，存为 `PIXEL10_KEY_PROPERTIES_BASE64`。不要提交文件、密钥或编码内容。
2. 核对 `lib/scripts/pixel10.sh` 中的版本，向仓库推送对应标签，例如 `pixel10-v0.11.0`。只有该流程的标签构建读取正式签名。签名缺失时构建停止。
3. 验证证书指纹、包名、真机安装和覆盖升级后，在该标签的 GitHub Release 上传 `Pili-pixel10-<版本号>-arm64-v8a.apk` 及校验文件。版本号取自该工作流的运行序号。发布新版本前确认序号高于已发布版本，避免更换工作流导致计数重置。
4. 正式版从本仓库 Releases 检查更新，按 APK 文件名中的版本号比较，忽略草稿、其他架构、预览包和校验文件。预发布版本遵循应用内设置。下载后由用户确认安装。

## Pixel 10 真机检查清单

- 长按桌面图标，确认只有搜索快捷方式，进入后打开预览版。
- 切换系统深浅色和动态配色，检查主页底栏、设置分组、搜索框和播放器菜单。外观设置中不应出现悬浮底栏、首页渐变或透明度调节选项。
- 导入旧版设置并重启。检查设置搜索、全屏布局和视频菜单，确认已删除的功能不会恢复。
- 分别播放横屏 1080p60、竖屏 1080p 和仅有低清晰度的内容。检查画质列表、字幕、普通评论时间跳转、暂停和拖动进度条。
- 播放直播，切换清晰度并进入系统画中画。确认小窗没有弹幕操作，关闭小窗后不再出声。
- 关闭自动画中画，测试返回桌面、锁屏和拔出耳机时是否暂停。开启画中画后确认系统小窗正常播放。
- 在“关于”核对版本号、提交和仓库链接。预览版点击检查更新时应提示前往 Actions。
