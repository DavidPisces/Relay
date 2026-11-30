<p align="center">
  <img src="assets/brand/relay-icon.png" width="112" alt="Relay" />
</p>

<h1 align="center">Relay</h1>

<p align="center">
  <b>光有来处，影有归途</b><br />
  <sub>Sony DLNA · Nikon PTP/IP · Flutter · iOS / Android</sub>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-1.4.0-7FD1A0?style=for-the-badge" alt="version" />
  <img src="https://img.shields.io/badge/iOS-15%2B-000000?style=for-the-badge&amp;logo=apple&amp;logoColor=white" alt="iOS" />
  <img src="https://img.shields.io/badge/Android-7.0%2B-3DDC84?style=for-the-badge&amp;logo=android&amp;logoColor=white" alt="Android" />
  <img src="https://img.shields.io/badge/cameras-Sony%20%C2%B7%20Nikon-F2B95C?style=for-the-badge" alt="cameras" />
  <img src="https://img.shields.io/badge/protocol-DLNA%20%2F%20PTP%2FIP-8B5CF6?style=for-the-badge" alt="protocol" />
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.47%2B-02569B?style=for-the-badge&amp;logo=flutter&amp;logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-3.13%2B-0175C2?style=for-the-badge&amp;logo=dart&amp;logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/tests-36-2EA44F?style=for-the-badge" alt="tests" />
  <a href="https://github.com/DavidPisces/Relay"><img src="https://img.shields.io/badge/GitHub-DavidPisces%2FRelay-181717?style=for-the-badge&amp;logo=github&amp;logoColor=white" alt="GitHub" /></a>
  <img src="https://img.shields.io/badge/license-GPL--3.0--only-2EA44F?style=for-the-badge" alt="license" />
</p>

> 插上读卡器再拷照片，是摄影里最没有必要的十秒钟。
>
> Relay 让手机直接走进相机：连上相机的 Wi-Fi，看见今天的照片，挑几张，传回系统相册。
> 没有账号，没有云端，也没有一次传输会离开这台手机。

<p align="center">
  <a href="#why">🌑 为什么</a> ·
  <a href="#preview">📱 界面</a> ·
  <a href="#features">🚀 特性</a> ·
  <a href="#cameras">📷 相机</a> ·
  <a href="#platforms">🧷 平台</a> ·
  <a href="#start">⚡ 快速开始</a> ·
  <a href="#build">📦 构建</a> ·
  <a href="#design">🎨 设计</a> ·
  <a href="#tests">✅ 测试</a> ·
  <a href="#limits">⚠️ 限制</a> ·
  <a href="#docs">📚 文档</a>
</p>

<a name="why"></a>

## 🌑 为什么是 Relay

相机厂商的 App 往往要求登录账号、先上传云端、或者只服务某一代机型。Relay 换了一条更短的路：
**用相机自己的公开协议，直连相机。**

| 常见做法 | Relay 的做法 |
| --- | --- |
| 注册账号、绑定云服务 | 不需要账号，打开即用 |
| 照片先上传，再下载到手机 | 相机 → 手机直连，局域网内完成 |
| 只支持一个品牌 | Sony DLNA 与 Nikon PTP/IP 双协议 |
| 相册是一个文件列表 | 按日期分节的「暗房」相册，照片是唯一的颜色 |

> **项目状态**：个人项目。Sony A6000 与 Nikon Z 30 已覆盖主要流程的真机验证；
> Nikon 的机型适配仍在继续。iOS 的 NFC 与 Wi-Fi capability 需要按自己的签名配置开启。

<a name="preview"></a>

## 📱 界面预览

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/poster.jpg" width="260" alt="海报首页" /><br />
      <sub><b>海报</b> · 连接即影展</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/album.jpg" width="260" alt="相机相册" /><br />
      <sub><b>相册</b> · 按拍摄日期分节</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/viewer.jpg" width="260" alt="全屏预览" /><br />
      <sub><b>预览</b> · 先看小图，放大才取原图</sub>
    </td>
  </tr>
  <tr>
    <td align="center">
      <img src="docs/screenshots/select.jpg" width="260" alt="相册多选" /><br />
      <sub><b>多选</b> · 按住拖动连续刷选</sub>
    </td>
    <td align="center">
      <img src="docs/screenshots/transfer.jpg" width="260" alt="下载队列" /><br />
      <sub><b>传输</b> · 实时速度与总进度</sub>
    </td>
    <td align="center">
      <img src="docs/screenshots/settings.jpg" width="260" alt="设置" /><br />
      <sub><b>设置</b> · 传输质量、并发与设备管理</sub>
    </td>
  </tr>
</table>

<a name="features"></a>

## 🚀 核心特性

- 🖼 **一屏海报** — 连接成功后，最新一张照片占满 2/3 屏幕：日期用衬线体填上从照片里取出的
  颜色，镜头与曝光参数贴着底边排开，缩略条就是轮播索引。首张照片解码完成后才「显影」入场。
- 🗂 **按日期浏览** — 自动遍历相机里的日期桶，倒序分节加载；首屏只读最新 3 个桶，滚到底再续读。
  日历按钮可以只看某一天，慢网络下不必等整张卡读完。
- 🔍 **分级预览** — 网格缓存的 `JPEG_SM` 先顶上，随后加载 `JPEG_LRG`；只有真正放大时才在后台
  取 `ORG` 原图。所有层级共用一份磁盘缓存，再次打开不再走 Wi-Fi。
- ⚡ **多路传输** — 1–8 路并行（默认 3），每张照片跑在独立 isolate；支持暂停、继续、单张重试、
  批量管理。完成后直接写入系统相册：Android 的 `Pictures/Relay`，iOS 的「照片」。
- 📡 **连接自愈** — 空闲时每 10 秒轻量探测，连续两次失败立即判定掉线并给出「重新连接」；
  传输期间停止心跳，避免把并行传输误判成掉线。
- 📶 **NFC 与多设备** — 支持 Sony NFC 标签（含 `application/x-sony-pmm` 二进制）与手动输入；
  多台相机各自保存凭据，密码只进 Keystore / Keychain。
- 🔔 **系统级进度** — iOS 用后台 `URLSession` 继续传输，并把进度做成锁屏卡片与灵动岛；
  Android 在通知栏显示同步进度，熄屏后仍由前台服务保活。
- 🎞 **尼康 PTP/IP** — 图库索引一次取回整机对象，1 MiB 分块读取，支持断点续传与会话保活；
  RAW（NEF/NRW）保存到应用目录，JPEG 直接进相册。

<a name="cameras"></a>

## 📷 相机与协议

| 能力 | Sony（DLNA / UPnP） | Nikon（PTP/IP） |
| --- | --- | --- |
| 连接 | 相机 Wi-Fi + HTTP 设备描述 | 相机 Wi-Fi + TCP `15740` |
| 浏览 | `ContentDirectory` Browse + DIDL-Lite | 图库索引 `0x9434`，回退逐对象遍历 |
| 缩略图 | `JPEG_SM`，按 `objectId\|profile` 缓存 | 机内预览 / 缩略图 |
| 原图 | `ORG` / `JPEG_LRG` | `GetPartialObject 0x101B`，回退 `0x9431` |
| 续传 | — | `.part` 断点续传，三天后清理 |

已验证机型：**Sony ILCE-6000（A6000）**、**Nikon Z 30**。其他机型未逐台测试，
但协议实现按公开规范编写，遇到问题欢迎带传输日志反馈。

<a name="platforms"></a>

## 🧷 平台能力

| 能力 | Android | iOS |
| --- | :---: | :---: |
| 浏览与下载 | ✅ | ✅ |
| 自动加入相机 Wi-Fi | ✅ `WifiNetworkSpecifier` | ⚠️ 需在系统设置手动连接 |
| 后台传输 | ✅ 前台服务 + WakeLock | ✅ 后台 `URLSession` |
| 锁屏 / 通知进度 | ✅ 通知栏 | ✅ Live Activity（16.1+） |
| NFC 配对 | ✅ | ✅ 需自行开启 capability |

<a name="stack"></a>

## 🧩 技术栈

| 层 | 实现 |
| --- | --- |
| UI | Flutter 3.47，自绘图标与组件，`ProgressiveBlur`，海报滑动使用 fragment shader |
| 状态 | `CameraController` + `ChangeNotifier`，相册、设置与下载队列各自建模 |
| 协议 | 纯 Dart 实现的 DLNA/UPnP 与 PTP/IP，条件导入让桌面 / Web 预览可编译 |
| 平台 | 原生桥接：Kotlin 负责 Wi-Fi / NFC / 前台服务 / 通知；Swift 负责后台下载 / ActivityKit / CoreNFC / Keychain |
| 存储 | `settings.json` + 平台安全存储 + 200 MB 缩略图磁盘缓存 |
| 构建 | Flutter 标准构建（`flutter build apk` / `flutter build ipa`），版本号只改 `pubspec.yaml` |

<details>
<summary><b>目录结构</b>（点击展开）</summary>

```text
lib/
├── app/          设计令牌、主题、图标、路由、动效曲线
├── core/
│   ├── dlna/     Sony DLNA / UPnP：DD、DIDL、SOAP Browse
│   ├── ptp/      Nikon PTP/IP：常量、客户端、传输诊断
│   ├── images/   缩略图池、EXIF、RAW 识别
│   ├── storage/  下载、相册写入、iOS 后台下载、设置
│   ├── pairing/  NFC / NDEF / Wi-Fi 配对与平台通道
│   └── …         Wi-Fi 名称、通知、构建信息
├── state/        控制器、相册视图模型、下载队列
├── features/     连接 / 相册 / 预览 / 下载 / 设置 / 关于
└── widgets/      悬浮底栏、按钮、弹层、动效组件

ios/              URLSession 后台下载、Live Activity、NFC、相册写入
android/          Wi-Fi、NFC、前台服务、进度通知
docs/             实现笔记、README 截图
```

</details>

<a name="start"></a>

## ⚡ 快速开始

需要 **Flutter 3.47+ / Dart 3.13+**：

```bash
git clone https://github.com/DavidPisces/Relay.git
cd Relay

flutter pub get
flutter analyze
flutter test

# 手机连上相机 Wi-Fi 后运行
flutter run -d <device-id>
```

首次启动按引导添加相机：在相机菜单打开「发送到智能手机」，记下 `DIRECT-XXXX` 与 8 位密码，
用 NFC 或手动输入保存。**添加只保存凭据**，点「连接相机」时才会加入相机 Wi-Fi。

没有相机也可以做 UI 预览（不会写入设置）：

```bash
flutter run -d macos \
  --dart-define=IEM_DD_URL=http://127.0.0.1:8099/DmsDesc.xml \
  --dart-define=IEM_AUTO_CONNECT=true \
  --dart-define=IEM_WIFI_NAME=DIRECT-7A2B:ILCE-6000
```

> GPU 受限的设备可加 `--dart-define=RELAY_LOW_POWER_UI=true` 关闭玻璃与离焦滤镜，
> 保留色调和层级。系统开启「减少动态效果」时，位移动画会自动退化为淡入淡出。

<a name="build"></a>

## 📦 构建与发布

版本号只改 `pubspec.yaml` 的 `version`（当前 `1.4.0+6`），版本名与构建号一起递增。

```bash
# Android：APK / Play AAB；--split-per-abi 分 ABI 产物
flutter build apk --release
flutter build appbundle --release
flutter build apk --release --split-per-abi

# iOS：App Store IPA；只验证编译用 --no-codesign
flutter build ipa --release
flutter build ios --release --no-codesign

# macOS（可选）
flutter build macos --release
```

打包前建议先跑 `flutter analyze` 与 `flutter test`。
Android 的 release keystore 配置在 `android/key.properties`（已忽略），缺失时回退 debug 签名，
只适合内测。iOS 主 App 与 Live Activity 扩展必须使用同一个 Team 签名。

<a name="design"></a>

## 🎨 设计系统：Darkroom

> **像取景器一样组织界面**：焦点所在的层清晰，离焦点越远越模糊；层级靠景深与明度区分，
> 而不是靠边框；切换界面像镜头变焦，从哪里来就回到哪里去。

- **照片是唯一的饱和色**。界面底色是暖黑 `#151311`，状态色只出现在点、环和短词上。
- **衬线是声音**。一级标题、海报日期与镜头行使用 Didot → Prata（内置）→ serif；
  中文走 `Relay Song` SemiBold → Noto Serif SC。其余一律无衬线。
- **没有边框**。分组的边界靠明度与留白；只有焦点环、照片上的选择圈和增强对比度例外。
- **所有运动都有质量和加速度**。`Motion.settle` 240ms 入场，`Motion.glide` 带轻微回弹；
  进度与跟手拖动保持线性；系统减弱动态时只保留淡入淡出。

| Token | 值 | 用途 |
| --- | --- | --- |
| `canvas` | `#151311` | 全应用画布 |
| `raised` / `raised2` | `#1F1C19` / `#2A2622` | 分组表面、浮层 |
| `paper` | `#F3EEE8` | 纸色文字与填充 |
| `live` | `#7FD1A0` | 已连接 |
| `warn` | `#F2B95C` | 提示与警告 |
| `danger` | `#FF7B6E` | 错误与失败 |

完整的设计令牌定义在 `lib/app/app_theme.dart`，动效时长与曲线在 `lib/app/motion.dart`。

<a name="tests"></a>

## ✅ 测试

```bash
flutter test       # 36 组测试
flutter analyze
```

`test/` 覆盖协议层（DD / DIDL / SOAP、PTP/IP 假服务器与分块降级）、传输管线（真实 HTTP +
isolate、断点续传、相册写入失败清理）、EXIF、NFC 解析与多设备迁移、批量操作、
海报与相册的几何和动效，以及 Android 通知 / iOS Live Activity 的参数快照。

<a name="limits"></a>

## ⚠️ 边界与已知限制

- 只做**图片传输**：没有取景、快门、录像、删除，也不做 SnapBridge BLE 配对或 FTP 收件箱。
- Sony A6000 的 Wi-Fi DLNA 只提供 JPEG；RAW 需要 USB / 读卡器。相机 HTTP 服务不支持 Range，
  单张照片走一条连接，靠多张并行提升吞吐。
- Nikon 索引一次最多 5000 个对象，不分页；一次选择超过 20 张时默认只取最新 20 张（可切全部）。
- iOS 不能自动加入相机 Wi-Fi，需要用户从系统设置连接；PTP 传输期间要求 App 在前台。
- 后台下载的静音音频保活适用于直接安装的构建，App Store 审核对其有额外要求（2.5.4）。
- macOS / Web 只是开发预览，不能管理 Wi-Fi、不能写入相册。

<a name="docs"></a>

## 📚 文档

| 文档 | 内容 |
| --- | --- |
| [实现笔记](docs/IMPLEMENTATION.md) | 逐屏决策、协议细节、平台差异与踩坑记录 |

<a name="credits"></a>

## 🙏 致谢

- [Flutter](https://flutter.dev) — 一套代码，两个平台，还有桌面预览。
- [liquid_glass_widgets](https://pub.dev/packages/liquid_glass_widgets) — `ProgressiveBlur` 与玻璃材质。
- [Prata](https://fonts.google.com/specimen/Prata)（Cyreal）与
  [Noto Serif SC](https://fonts.google.com/noto/specimen/Noto+Serif+SC)，均以 OFL 授权，字体文件随包分发。
- [Shields.io](https://shields.io) — README 上的徽章。
- 尼康 PTP/IP 的行为记录来自对那台 Z 30 的实测。

<a name="license"></a>

## 📄 许可证

Relay 采用 **GNU General Public License v3.0**，SPDX 标识为 **`GPL-3.0-only`**（仅 GPL-3.0，
不包含「或更高版本」）。

你可以自由使用、修改和分发 Relay，包括商业用途；但**任何衍生版本都必须继续以 GPL-3.0 发布**：
分发时需保留原始版权声明与许可证文本，并以 GPL-3.0 提供完整的对应源码。完整条款见 [LICENSE](LICENSE)。

本项目不提供任何担保；使用即表示你已阅读并同意 GPL-3.0 的全部条款。

---

<p align="center">
  <sub>如果 Relay 让「相机 → 手机」少了一步，欢迎点一个 ⭐</sub>
</p>
