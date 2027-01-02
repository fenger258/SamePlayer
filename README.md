# SamePlayer · 同播

一个 iOS 视频播放器，功能对标 iPlayer 2.1.6 的同款实现：**JS 脚本引擎拉片源 + AVPlayer 播放内核 + 多屏矩阵 + 本地媒体库**。
代码全部为独立重写，不含原应用的图标、界面、协议文案与二进制文件。

- 包名：`com.sameplayer.app`
- 版本：2.0.0 (20)
- 最低系统：iOS 16.0（arm64 真机 / 模拟器均可）
- 依赖：**零第三方库**，只用系统框架（SwiftUI、AVFoundation、JavaScriptCore、StoreKit 2、MultipeerConnectivity、CommonCrypto）

## 一键构建（GitHub Actions）

仓库已配置 `.github/workflows/build.yml`，推送到 `main` 即自动执行三个作业：

| 作业 | 作用 | 产物 |
| --- | --- | --- |
| Build (unsigned) | `xcodebuild -sdk iphoneos` 出真机包 | `SamePlayer-unsigned.ipa`（未签名） |
| Compile check (simulator) | 模拟器 SDK 全量编译校验 | 编译日志 |
| Simulator smoke test | 启动模拟器、安装、运行、截图 | `shot-home.png` |

未签名 IPA 需要用 **Sideloadly / AltStore / TrollStore** 或自己的开发者证书重签后安装。

## 本地构建

```bash
brew install xcodegen
xcodegen generate
open SamePlayer.xcodeproj      # 选自己的 Team 后可直接 Run
```

命令行出未签名包：

```bash
xcodebuild -project SamePlayer.xcodeproj -scheme SamePlayer \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build
```

## 功能对照

| 能力 | 实现方式 |
| --- | --- |
| 片源脚本 | JavaScriptCore 执行 `iPlayerMain(number,index,page)`，支持远程 js / 本地编辑 / 分页 / 二级页 |
| 脚本 API | `iUI`（HUD、reloadData、alert、play、read/write/remove、copy、openURL）、`iNetwork`（get/post 回调）、`iNotify`（本地通知）、`iCrypto`（AES/HMAC） |
| 密文源 | 设置里生成 `sign` 密钥，脚本下发 `sign + 密文 data`，AES-256-CBC 解密后渲染 |
| 首页 | 1~4 列网格、封面、热度、平台、类型角标、在线/离线/检测中状态点、长按菜单、下拉重载、上拉加载更多 |
| 播放器 | AVPlayer + 自定义控制层：手势调亮度/音量/进度、双击 ±10s、长按 2×、倍速 0.5~3×、比例切换、锁定、画中画、AirPlay、播放列表、断点续播、锁屏信息与线控 |
| 截图 / 录像 | 视频输出抓帧存 PNG；`AVAssetWriter` 逐帧编码 mp4（当前只写视频轨） |
| 矩阵 | 4 路并发，1/2/4 屏，聚焦画面独享音频，内存警告自动降级 |
| 媒体库 | 文件导入、下载管理（直链断点续传 + HLS `AVAssetDownloadTask`）、截图/录像归档、收藏地址、分享/重命名/删除 |
| 同看 | 局域网 MultipeerConnectivity 房间：推送当前视频、同步播放/暂停/进度、文字聊天，不经过服务器 |
| 设置 | 18 色主题、浅色/深色、列数、后台播放、自动画中画、手势开关、在线检测间隔、剪贴板识别、iCloud 键值同步、订阅、加解密测试、诊断日志 |
| 订阅 | StoreKit 2，四档产品 ID（需在 App Store Connect 配置后生效） |

## 脚本 API 速查

```js
async function iPlayerMain(number, index, page) {
    iUI.showHUD('wait', '正在加载…');
    const res = await new Promise(r => iNetwork.get({ url, headers: {} }, (e, r2, body) => r(body)));
    iUI.clearAllHUD();
    iUI.reloadData({
        title: '片单', canPlay: true, mutableDuty: false,
        data: [{ name, plat, image, address, time, hot, type, typeInfo, typeImage, typeColor, pushNext }]
    });
}
```

详见 App 内「脚本 → 脚本 API 说明」。

## 目录

```
Sources/App          入口、AppDelegate、启动装配
Sources/Core         配置、主题、扩展、HUD/日志
Sources/Model        数据模型
Sources/Data         设置、脚本库、媒体库、下载、播放记录
Sources/Engine       JS 引擎与桥接、加解密、示例脚本
Sources/Playback     播放内核、抓帧录像、画中画
Sources/Views        首页/脚本/矩阵/媒体库/设置/播放器界面
Sources/Support      网络、弹窗、通知、剪贴板、探测、iCloud、StoreKit、同看
Resources            Assets、Info.plist
```

## 与 iPlayer 2.1.6 的差异

1. **播放内核**：HLS / mp4 / m3u8 / 本地文件仍走 AVPlayer；RTMP、RTSP（含 rtmps/rtsps）走自建的 FFmpeg 管线——FFmpeg 解封装 → H.264 交 VideoToolbox 硬解 → `AVSampleBufferDisplayLayer` 零拷贝渲染，AAC 由 FFmpeg 解出后交 AVAudioEngine 播放，结构与原版 `demux → video_dec → VideoToolbox` 一致。
   - 原版的 `video_dec.framework` / `Agoraffmpeg.framework` 是原作者与声网的商业二进制，未搬入本工程，改用开源 FFmpeg 自行交叉编译（`scripts/build-ffmpeg-ios.sh`）。
   - 真机优先用 VideoToolbox；模拟器或异常码流下 VideoToolbox 不可用时自动降级到 libavcodec 软解。
   - 已知限制：只支持 H.264 视频轨（不含 HEVC）、流模式下截图/录像/画中画/变速暂不可用。
2. **连麦**：原版用声网 AgoraRtcKit + `artc://` 房间，本工程改为局域网同看，不需要 App ID 与云端服务。
3. **录像**：只写视频轨，音轨需要额外 audio tap。
4. **订阅**：产品 ID 为占位，需在 App Store Connect 创建后才能拉起内购。
5. 界面与图标为自绘，不复用原版资源。

## 构建与流媒体自测

- 本地出未签名 IPA：`bash scripts/build-local.sh`（需 `brew install xcodegen`）。
- 本地验证 RTSP/RTMP：`bash scripts/verify-stream-local.sh`（需 `brew install ffmpeg mediamtx`），会起 mediamtx 推流、在模拟器里拉起播放器并截图到 `build-out/stream-check/`。
- GitHub Actions：`.github/workflows/build.yml`（真机 + 模拟器 + 端到端流测试），需账号具备 macOS runner 额度。
- **不需要任何苹果设备也能跑**：仓库根目录有 `codemagic.yaml`。在 codemagic.io 用 GitHub 登录、关联本仓库，然后：
  - 选 `ios-unsigned`：云端 macOS 直接产出未签名 `SamePlayer-unsigned.ipa`；
  - 选 `stream-check`：云端起 mediamtx 推流、在模拟器里播 RTSP/RTMP，产出截图与 `pxlog.txt`，并在日志里打印 PASS/FAIL。
  - 二者都在 Codemagic 免费额度内（每月 500 分钟 macOS）。

## 法律与合规

本应用是纯工具播放器：不提供、不内置、不分发任何影视内容，所有播放地址与脚本均由用户自行添加。请勿用于播放侵权或违规内容。
