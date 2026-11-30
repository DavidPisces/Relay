# Relay · 实现笔记

> 本文是 Relay 的详细实现说明，记录每个界面决策、协议细节、平台差异和踩过的坑。
> 它偏「怎么做、为什么这样做」；项目概览与快速开始见 [README](../README.md)。

Relay 是一个 Sony DLNA / Nikon PTP/IP 相机浏览与照片导入 App，界面分为「连接 / 相册 / 设置」
三个 Tab，同时保留并接入了真实的 DLNA 协议逻辑。

## 功能

- **连接与设备列表**：顶部标题在未连接时显示「连接」，连接成功后显示相机的 `friendlyName`；相册和
  设置页显示对应 Tab 名称。三个 Tab 共用一个 Material `Scaffold` + 自绘标题栏 + 自绘悬浮底栏：
标题、副标题和相册加载进度在同一个 64dp 标题栏里，标题栏背后是 `ProgressiveBlur` 渐进模糊；
标题和右侧操作按钮使用与页面内容相同的 20dp 左右边距。底部是自研的悬浮胶囊底栏
（`AppFloatingTabBar`，磨砂玻璃 + 滑动选中块，按压只缩放、没有水波纹），
图标仍是自绘 glyph。全应用统一使用「暗房」深色设计系统（见下文「设计系统」），没有浅色页。
连接页默认连接 Sony A6000 的
  `http://10.0.0.1:64321/DmsDesc.xml`。连接成功后，标题栏标题就是相机名（DD 的
  `friendlyName`，回退到型号），副标题是「● 已连接 · Wi-Fi <SSID>」，右上角「⋯」打开设备
  面板，里面是切换设备、重新连接、重新配对、断开、忘记和复制 Wi-Fi 名。原来那张设备卡片已经
  撤掉：海报上的照片本身就是「现在连着哪台相机」的证明，只有断开或还没连上时，页面才回到连接
  面板和设备信息。当前设备名称
  来自已保存的设备记录（型号或 SSID），不会把手机当前连接的 Wi-Fi 名称当成相机。地址可在
  「设置 → 连接」中修改，并跟随当前设备保存。连接期间每 10 秒会轻量探测一次相机，连续两次
  失败（或相册/下载请求报出网络错误）会立即判定连接已断开：连接页状态变为「连接已断开，请重新
  连接」，并在当前页面弹出带「重新连接」按钮的提示，直接重新加入相机 Wi-Fi 并继续连接。
- **海报页**：连上相机、相册落地之后，连接页变成一整屏的海报：最新一张照片占窗口高度的 2/3，
  按 2:3 重新取景（不像铺满整页那样被放大裁切），**画面的重心留在上三分之二**；剩下 1/3 不是
  白底也不是纯黑，而是**从照片底边取色得到的渐变纸面**——标题、日期、缩略条都落在上面。照片
  底部并不是在 2/3 处切断：它往下多跑 `kPosterTail`（90dp）作为尾巴，这段一边渐变模糊、
  一边淡出到纸面的颜色，所以视觉上照片是“糊掉”而不是“断掉”。纸面在尾巴走完之前保持
  取到的颜色不变，淡出的终点必须正好等于这个颜色，接缝才不会露出来；暗度固定压到 0.62，保证
  白字有足够对比。缩略条的当前选中框是 78% 白 + 内侧 1px 暗线，不用蓝色：海报页里唯一的彩色
  应该来自照片本身。顶部加暗渐变，撑住标题和状态栏。顶部和尾部的磨砂都直接采样照片预生成的
  模糊纹理，不读取页面背景，因此横滑缩略条不会反复触发海报模糊。纸面颜色随拖动连续插值（相邻两张照片的取色之间），
  首张照片在**解码完成后**才「显影」入场（1.05→1 缩放 + 亮度/饱和度上升，700ms），随后日期、
  镜头与参数行、导入胶囊、「最近拍摄」标题和各张缩略图依次错开升入（`_Entrance`，带轻微回弹的
  `Motion.glide` 曲线，约 1.5s 全部落定）；照片超过 1.2s 仍未到达时，文字先行出现（`kPosterRevealPatience`）。海报是轮播（`PageView`），下面的
  缩略条是它的索引：点缩略图翻页，翻页时缩略条自动对齐并高亮当前张；单独滑动缩略条时海报不翻页。
  底部胶囊使用半透明填充；海报页的栏后是平滑渐变，因此跳过 `BackdropFilter`，其他页面仍保留实时磨砂。日期用 58pt 衬线体，字面填的是同一张照片「先模糊、再提亮加饱和、再掺白」的切片
  （`ImageShader` 采样，合成分辨率封顶 480px）——只掺白的话字会变成一片灰粉，看不出是照片的
  颜色；把 `posterDateFrosted` 置为 false 就退回「白字 + overlay」的低成本版本。衬线走
  `Didot → PosterSerif → serif`：Apple 平台用系统 Didot，Android 没有 Didot，落到打包的
  Prata（`assets/fonts/Prata-Regular.ttf`，单字重静态 400，日期和镜头行共用；cap 高 0.80em，
  比 Didot 的 0.721em 大 11%，同字号下 Android 会明显更大）。
  **不要往这条链里再加 `Georgia`**——Android 的 `fonts.xml` 把它别名到 `serif`，会静默变成
  Noto Serif，打包字体永远轮不到（这曾让 Android 上的日期明显变粗）。日期下面是
  **镜头行**，沿用同一套衬线体和同一份磨砂填充（日期和镜头共享一次离屏合成，翻页只换 shader），
  例如 `E PZ 16-50mm F3.5-5.6 OSS`；再下面是**相机参数行**，用 11pt 无衬线体显示
  `21:19 ISO400 F5.6 1/80 50mm`（时间 ISO 光圈 快门 焦距）。相机没有写镜头型号时，
  **镜头行改显曝光组合** `ISO400 1/80 F5.6`（ISO、快门、光圈），参数行只留时间 `21:19`，
  不再重复曝光值。参数从海报已经在下载/缓存的
  `JPEG_SM` 预览的 EXIF 里读取（`lib/core/exif`），不额外请求相机；相机没写 EXIF 或读取
  失败时，镜头行和参数行留空。日期、镜头、参数三行在左列，导入胶囊在
  右侧：胶囊底边与参数行底边对齐，参数行贴着这条底边，镜头行与参数行之间只留 8dp；因为
  胶囊占掉了右侧宽度，较长的镜头名会在左列里等比缩小（`FittedBox`）而不是以省略号收尾。
  胶囊是磨砂玻璃，文案是「导入」，只导入当前海报显示的照片。
  海报按 `kPosterDecodeWidth`（1280）解码，和网格共用同一份磁盘缓存。
- **设备列表与相机配对**：首次使用、还没有设备时，连接页在相机面板下方展示「添加相机」指引，
  说明在相机上打开「发送到智能手机」、找到 `DIRECT-XXXX` 名称和 8 位密码，并提供两条入口：
  - **NFC 添加**（需要手机和相机都有 NFC）：把手机靠近相机的 NFC 标记，原生 NFC reader
    读取标签后由 Dart 解析 `DIRECT-...`、密码和 DD 地址并保存为设备。Android 13+ 会按需请求
    附近设备权限。iOS 的 NFC capability 默认不启用（避免签名失败），`Info.plist` 里的
    `IEMNFCPairingEnabled` 也默认为 `false`；开启 capability 并把该键改为 `true` 后即可读取
    标签，未启用时自动回退到手动添加。
  - **手动添加**：在底部弹层里输入 SSID 和密码，交互与 NFC 共用同一套凭据模型。设备不支持 NFC
    时只显示「手动输入」，不再放一个禁用的 NFC 按钮；NFC 等待时显示扩散的波纹。
  - 添加设备只负责记忆：SSID、Wi-Fi 密码、DD 地址、来源和配对时间会保存下来，不会改动手机
    当前连接的 Wi-Fi，也不会立刻连接相机。相机 Wi-Fi 密码只写入平台安全存储（Android
    Keystore AES/GCM、iOS Keychain），`settings.json` 只保存 SSID、地址、来源和配对时间。
  - 点「连接相机」时才使用当前设备保存的 SSID 和密码加入对应 Wi-Fi，确认 DD 后加载相册。
    加入失败会按「未找到相机 Wi-Fi」「密码可能不正确」「权限不足」「Wi-Fi 已关闭」「VPN」
    等错误给出可操作文案。
  - 设备列表支持多台相机：点按切换当前设备，连接按钮始终使用当前设备保存的 Wi-Fi 和地址；
    每台设备可以单独重新配对或忘记。忘记设备会删除对应密码。
  - iOS 使用 CoreNFC 读取标签，但 `NEHotspotConfiguration` 需要额外 entitlement，所以 App
    不能自动加入 Wi-Fi。点「连接」时先直接探测相机，手机已在相机网络上就一步连上；否则连接卡片
    列出网络名和密码（可复制）以及「设置 › 无线局域网」的路径，回到 App 时自动探测并连接。
    iOS 没有打开 Wi-Fi 列表的公开链接（`App-Prefs:` 私有链接在新系统上会落到「App」页），所以
    主按钮「前往设置」会先复制密码，再打开「设置」主界面（未公开的 `App-prefs:` 根链接，不带路径），
    用户从那里进入「无线局域网」；系统拒绝该链接时只提示从主屏幕打开「设置」，不会退回到「App」页。
    NFC capability 默认关闭以保证不配置该能力的证书也能直接签名；需要时在 Xcode 中开启
    “Near Field Communication Tag Reading”，并把 entitlement 加回 `Runner.entitlements`。
- **相机照片**：「最近拍摄」首批显示 6 张，横滑到末尾时再加载下一批，直至相册读完。点击缩略图
  切换当前主图，「导入」只下载这一张。右上角的下载按钮空闲时只显示图标，有待下载照片时显示张数；
  导入或下载开始后就在同一个按钮上显示进度。点击它即可打开统一的下载页。
- **相册**：自动遍历 `0 → PhotoRoot → Date → 日期桶`，按日期倒序加载照片。相册首屏只读最新的
  3 个日期桶，滚到接近底部（或内容不足一屏）时再按 3 个桶一组续读，相机里的日期再多也不必
  等 27 次 Browse 才看到第一屏；首个内容距标题栏 24dp，比设置页更紧凑。
  相册在所有状态下都是同一块深色画布（`AppColors.canvas`，#151311），不再在有/无照片之间
  切换深浅；切换日期时网格淡出、回到顶部再淡入。网格是三列方形缩略图（间距 4dp、圆角 4dp），
  首次加载时逐张「显影」，加载中显示微光骨架。**不再显示
  文件名和大小**——这些在原图预览里；RAW 照片在缩略图左下角叠一个 10pt 的「Raw」小标签，
  和右上角的选择标记分开。照片按相机日期桶分节，每节以海报同一套衬线体的
  `月/日`（34pt，Didot → `PosterSerif` → serif）开头，后面跟 12pt 无衬线的「周几 · N 张」，
  年份只在和上一节（首节则和今年）不同时出现一次。相册页不使用强调色：选中的照片向内收缩并
  带纸色对勾，未选中的照片不再压暗；多选时标题变成滚动计数「已选择 N」，底栏胶囊变成
  「取消 · 全选 · 下载 N 张」操作栏。日期过滤条和警告条是纸面上的半透明条，警告用琥珀色文字。缩略图到达时
  淡入。磨砂填字、2/3 大图和 EXIF 镜头行仍只属于首页海报。缩略图使用 `JPEG_SM`，
  按 `objectId|profile` 落盘缓存（上限 200 MB，超出按写入时间清理），同一张照片再次进入相册、
  来回滚动都不再走 Wi-Fi，同时把相机 HTTP 服务的并发限制在 3 路以内；加载进度收在标题栏
  副标题下方的一条小进度条里，不占列表空间。扫描完成后的标题不再写「最近拍摄」，而是显示
  「已索引 N 张照片」——相机日期桶的顺序并不保证那就是最近拍摄的照片。下拉刷新不会清空当前
  网格，旧照片在原位保留直到新数据到达；支持长按或右上角选择按钮多选、全选/取消全选。
  长按后不松手继续拖动，可以在网格上连续刷选（按经过的缩略图逐个选中；按在已选中的照片上
  再拖则连续取消），拖到可视区顶部/底部边缘会自动滚动继续刷选。
- **按日期查看**：标题栏右上角的日历按钮打开日期选择面板，列出相机里读到的日期文件夹；
  选择的日期会过滤相册网格，标题栏同时显示该日期的照片数，可随时切换或恢复「全部日期」。
  单个日期在首次打开时会按需读取，不必等整个相册加载完。若首屏加载超过 10 秒，
  会弹出一次「照片不全？试试按日期搜索」提示，点提示里的按钮直接打开日期面板。
  日期面板里尚未读取的日期显示「尚未读取」，点按即读。
- **分级预览**：点击照片进入全屏预览，先用网格已缓存的 `JPEG_SM` 占位，随即加载相机的
  `JPEG_LRG` 大图并写入同一块磁盘缓存——再次打开不再走 Wi-Fi；只有用户做出放大手势
  （双指、双击、滚轮或键盘）时，才在后台加载 `ORG` 原图并在到达后替换；大图失败会退回
  原图。没有 `JPEG_LRG` 的相机仍以原图作为首屏，PTP 的 RAW 使用机内嵌 JPEG。支持缩放和
  失败重试；顶部标题条使用
  `ProgressiveBlur` 渐变模糊，不遮挡画面又保持文件名和下载按钮可读。
- **下载队列**：确认后按「传输质量」选择 `ORG / JPEG_LRG / JPEG_SM` 下载，并直接保存到
  当前系统平台的相册：Android 通过 MediaStore 写入 `Pictures/Relay`，iOS 通过 PHPhotoLibrary
  写入「照片」App。支持并行下载，可在设置中调整 1–8 路并发；每张照片运行在独立的
  isolate（工作线程）中，互不阻塞。「下载」页上方显示待确认的选片，可逐张移除、清除已选或批量下载；
  同一页显示排队中、下载中、已暂停、已完成、失败和已取消的任务，支持单张重试与清理记录。
  两部分共用照片卡片和缩略图缓存。下载确认与错误提示均为浮动弹窗。
  标题下的状态行在传输时显示实时下载速度（如「下载速度 1.2 MB/s」），队列为空时显示
  「暂无下载任务」。传输进行中不发送 10 秒心跳探测：相机用单条连接服务 DLNA，四路并发时
  ping 超时并不代表掉线，误判会直接掐掉整批下载；真正的掉线仍由传输错误和空闲时的心跳发现。
  「下载」页以共享轴转场进入，使用同一套自绘标题栏和 `ProgressiveBlur` 顶带；列表顶部是
  汇总卡（滚动的已完成数、总进度条、速度和剩余大小），「清除已结束」会让已结束的行依次收起。
- **下载批量管理**：下载页点「管理」进入选择模式，可勾选任务或使用「全选 / 全不选」；
  底部操作栏支持批量重试（失败/已取消，继续暂停中的任务）、批量暂停（排队中/下载中）和批量取消（进行中/已暂停）。
  暂停会中止正在传输的 isolate 或 iOS 后台任务，任务保留进度并可继续；取消的任务保留为
  「已取消」记录，可再次重试或移除。批量操作不会影响已完成任务。
- **同步通知（Android 16+）**：下载队列启动后，通知栏用 `Notification.ProgressStyle` 显示实时
  进度条；折叠态通过 short critical text 显示总进度百分比，正文显示照片张数与百分比。全部完成、
  部分失败或中断后会保留一条可点击的总结通知。首次使用会请求通知权限。
- **实时活动（iOS 16.1+）**：iOS 端改用 `URLSessionConfiguration.background` 执行照片下载，
  App 被挂起后传输仍由系统继续。下载开始时启动 Live Activity：锁屏卡片沿用**关于页海报**的
  构图——暖色渐变底 + 预模糊的 Relay 图标融在右上角，`Relay` 字样用无衬线，标题行是
  「同步中 · 12 / 48」，下面是**正在传输的照片名**（不显示缩略图），底部是**总进度**与
  **实时速度**；灵动岛展开态左上角是状态词、右上角是张数，照片名、进度条与「总进度 / 速度」
  排在摄像头下方，底部行额外内缩以避开圆角。完成后卡片换成
  「全部完成 / N 张失败 / 已停止」并**保留在锁屏上**，直到用户清除或下一批开始。
- **底部导航**：自研的 `AppFloatingTabBar` 悬浮胶囊（`lib/widgets/app_floating_tab_bar.dart`），
  不再使用玻璃控件库的 TabBar；页面内容延伸到栏后方并从其下方滚过。
- **设置**：传输质量（原画质 / 标准画质 / 快速预览）、并行下载数、相机设备（一个「设备管理」
  入口，复用连接页的设备面板，不再重复设备详情和逐设备操作）、当前相机地址、外观
  （显示/隐藏底栏名称）、关于页；偏好持久化到应用支持目录的 `settings.json`。
  原图传输开关已合并进「原画质」选项，传输质量是分段控件。底部弹层、确认对话框和日期选择面板
  都是深色浮层（`raised`/`raised2`）。
- **错误状态**：未连接、连接失败、相册读取失败、部分日期读取失败、下载失败、相册权限被拒绝
  均有对应 UI。

> 说明：A6000 的 Wi-Fi DLNA 只提供 JPEG，RAW 需走 USB/读卡器；相机 HTTP 服务不支持
> Range 分片（返回 406），因此单张照片使用一条连接，由多张照片的并行工作线程提升总吞吐。

## Wi-Fi 状态与权限

App 只把当前 Wi-Fi 名称用于判断「手机是否已经连在这台设备的相机 Wi-Fi 上」，不会再用它识别
相机、预填配对表单或自动生成设备记录。设备名称来自已添加的设备记录；连接成功后来自相机 DD
的 `friendlyName`。

- **Android 10+**：读取 SSID 需要位置权限，首次启动会请求；拒绝后无法提前判断当前网络，
  点「连接相机」时会直接请求加入设备保存的相机 Wi-Fi。系统定位服务也需要开启。
- **iOS**：需要位置权限和 `Access WiFi Information` entitlement
  （[Runner.entitlements](../ios/Runner/Runner.entitlements)）。个人开发团队不支持该 capability，
  如需用个人团队签名，可移除该 entitlement；此时仍可在系统设置手动连接相机 Wi-Fi，再回「连接页」
  点「我已连接」。
- **Web / macOS 预览**：浏览器和桌面无法读取或加入 Wi-Fi，保存设备后可直接连接配置的 DD 地址；
  也可用 `--dart-define=IEM_WIFI_NAME=...` 注入当前 SSID，仅用于「是否已在相机 Wi-Fi」判断。

## 相机设备与 NFC

添加设备和连接相机是两个独立步骤：添加时只保存 Wi-Fi 名称、密码和 DD 地址；点「连接相机」
时才加入当前设备对应的 Wi-Fi 并确认 DLNA 服务。多台相机各自保存记录，当前设备由设备列表切换，
选择结果会持久化。

| 平台 | 自动加入相机 Wi-Fi | NFC 读标签 | 密码保存 |
|---|---|---|---|
| Android 10+ | `WifiNetworkSpecifier` + `bindProcessToNetwork`（系统会弹确认框） | 支持（reader mode + NDEF） | Android Keystore AES/GCM |
| Android 9 及以下 | `WifiConfiguration` + `bindProcessToNetwork` | 支持 | Android Keystore |
| iOS | 不支持（`NEHotspotConfiguration` 需要额外 entitlement），保存后引导到系统设置 | 可选（CoreNFC；需同时开启 NFC capability 与 `IEMNFCPairingEnabled`） | Keychain |
| macOS / Web 预览 | 不支持，保留手动输入与普通连接 | 不支持 | 仅内存 |

- Android 清单声明 `NFC` 权限和 `android.hardware.nfc`（`required=false`）；Wi-Fi 相关权限沿用
  `ACCESS_FINE_LOCATION` / `NEARBY_WIFI_DEVICES`。`NEARBY_WIFI_DEVICES` 在 Android 13+ 首次
  配对时按需申请，拒绝后会显示可读的权限提示。
- 清单还声明普通权限 `CHANGE_NETWORK_STATE`：Android 17 起
  `ConnectivityManager.requestNetwork()` 会强制检查它，缺少时即使附近设备和位置权限都已授予，
  系统也会抛出 `SecurityException`。该权限在安装时自动授予，不需要运行时弹窗；旧安装包如果
  仍提示「需要附近设备或位置权限」，更新安装包即可。原生侧现在会区分缺少
  `CHANGE_NETWORK_STATE`、定位服务关闭、只有模糊位置、附近设备未授权等不同原因。
- iOS 的 `Info.plist` 保留了 `NFCReaderUsageDescription`，但 `Runner.entitlements` **默认不
  申请** `com.apple.developer.nfc.readersession.formats`，并且 `IEMNFCPairingEnabled` 默认为
  `false`：默认 provisioning profile 没有该 capability，带上它会直接导致真机签名失败。
  此时 iOS 连接页只显示手动配对，不展示不可用的 NFC 入口。如需 iOS NFC，按
  [Runner.entitlements](../ios/Runner/Runner.entitlements) 注释里的 4 步开启 capability、加回
  entitlement、把 `IEMNFCPairingEnabled` 改为 `true`，再重新签名。
- NDEF 解析兼容 well-known text / URI、JSON，以及 Sony `application/x-sony-pmm` 二进制
  payload：原生侧除了可打印文本，还会把 PMM 记录的原始字节以 hex 返回；Dart 端优先按
  Sony TLV（字段 ID + 两位十进制长度）精确取出 SSID、密码和 DLNA 地址，失败时回退到
  文本正则。全角标点归一化和错误提示也在 `pairing_parser.dart` 的 Dart 实现里，便于测试
  与跨平台复用。
- 没有 NFC 或用户拒绝 NFC 时，连接页引导手动输入 SSID 和密码；保存后会出现在「我的设备」
  列表中，点「连接相机」才加入对应 Wi-Fi。设备记录以 SSID 为稳定标识，`settings.json` 的
  `cameras` 数组保存全部设备，`activeCameraSsid` 记住当前选择；旧版本的单条 `pairedCamera`
  会在读取设置时自动迁移。连接失败会保留设备记录，并针对「未找到相机 Wi-Fi」「密码可能不正确」
  「权限不足」「Wi-Fi 已关闭」「VPN」等错误给出可操作文案。

## 尼康 PTP/IP 照片导入

「添加相机」里现在有独立的 **Sony / Nikon** 品牌选择。选 Nikon 后填：

- 相机 Wi-Fi 名称与密码；
- 相机 PTP/IP 地址，例如 `ptp://192.168.1.1:15740`。

相机菜单需开启「连接至计算机」或「无线遥控 / PTP‑IP」；「连接至计算机」通常要先用
Nikon Wireless Transmitter Utility 配对一次。

协议行为以一台 Z 30 的实测为准，和 PTP 文本规范有几处重要差别：

- **枚举**：优先尼康图库索引 `0x9434`，一次调用拿到整机所有对象的 `handle/size/name`。
  SnapBridge 模式下 `GetObjectInfo` 只回 `0x2001` 且没有数据阶段，逐对象遍历是拿不到照片的。
  索引不可用时才回退 `GetObjectHandles` + `GetObjectInfo` 递归遍历（DCIM 关联对象）。
- **相册形状**：索引不返回拍摄时间，所以尼康相册是一个「相机存储卡」容器，按文件名排序，
  没有日期分桶；索引也不按存储槽拆分，因此不会因为多张卡重复显示同一批照片。
- **原图读取**：`GetPartialObject(0x101B)` 三个参数 `[handle, offset, maxBytes]`、1 MiB 分块
  （往返一次约 40–70 ms，64 KiB 会把大 NEF 拖成几分钟）。相机用 `0x200F` 拒绝时切到尼康私有
  分块读 `0x9431`（五参数、64 位偏移）；两者都不可用时回退 `0x1009` 整包读。
- **保活**：空闲约一分钟机身会回收会话，客户端每 15 s 发一次 `GetStorageIDs`；**传输期间暂停**，
  因为无关操作插进对象读取序列会让相机永久静默（不报错、不断连、就是不再回应）。
- **串行传输**：一次只跑一个 PTP 下载；缩略图和预览请求在传输期间排队，结束后继续。
- **续传**：传输失败会重连一次并从 `.part` 续传；暂停/取消保留 `.part`，三天后清理。
- **传输层**：命令 socket 申请 4 MiB 接收缓冲区，写入有上限，超时会拆掉会话而不是永久挂起。
- **熄屏/后台传输（Android）**：下载队列启动 `dataSync` 前台服务，持有 `PARTIAL_WAKE_LOCK`
  和高性能 Wi-Fi 锁（`WIFI_MODE_FULL_HIGH_PERF`），队列排空即释放；通知复用同一条同步进度
  通知，不会多一条常驻通知。服务最长运行 4 小时，避免泄漏。
- **Wi-Fi 绑定保活**：传输期间每 20 s 检查一次 `boundNetworkForProcess`，**只有绑定真的丢了**
  才重新 `bindProcessToNetwork`——相机 AP 的 specifier 被频繁重评估反而会掉线。Wi-Fi 锁则防止
  系统在相机 AP 没有外网时让 radio 进入省电。
- **批量上限**：一次选择超过 20 张时，确认页默认「最新 20 张」，可切成「全部 N 张」；大卡不会
  因为误点把整张卡压进队列。
- **诊断日志**：设置 → 诊断 →「复制传输日志」，记录连接、索引、分块降级与重连；文件 512 KiB
  轮转，只保留最近 400 行供复制。

JPEG 保存到系统相册；NEF/NRW 保存到「应用文件/Nikon」，RAW 预览用相机内嵌 JPEG 缩略图。
尼康对象只有一个可下载资源（原图），`JPEG_SM` 是机内预览而不是文件，所以画质设置对尼康
等价于「原图」；`AlbumPhoto.importResFor` 会强制选 `ORG`，避免把预览的前几百 KB 存成照片。

当前边界：只做图片传输；不做取景/快门/录像/删除、SnapBridge BLE 配对或 FTP 收件箱。
Android 通过前台服务支持熄屏传输，iOS 的 PTP 传输仍要求应用在前台；相机热点必须先由用户
或相机端开启（Relay 还没有 BLE 唤醒）。索引一次返回整机最多 5000 个对象，没有分页；
更大的卡会截断。真机验证仍在进行中。

## 照片保存位置与权限

下载完成的照片不再留在 App 沙盒，而是发布到系统相册：

| 平台 | 保存位置 | 权限 |
|---|---|---|
| Android 10+ | MediaStore `Pictures/Relay` | 无需存储权限 |
| Android 9 及以下 | 公共 `Pictures/Relay` + MediaScanner | 首次下载时请求 `WRITE_EXTERNAL_STORAGE`（仅 `maxSdkVersion=28`） |
| iOS | 「照片」App（系统照片图库） | 首次下载时请求「仅添加照片」权限，`NSPhotoLibraryAddUsageDescription` |
| macOS（开发预览） | `~/Pictures/Relay` | Release 沙盒使用 `com.apple.security.files.pictures.read-write` |
| Web | 不支持，下载入口会提示当前平台不支持 | — |

照片先下载到应用缓存中的独立临时目录，成功写入相册后立即删除临时文件；写入失败（例如
用户拒绝相册权限）时也会清理临时文件，并在下载进度页显示可重试的错误。

## 代码结构

```
lib/
├── main.dart                    应用入口、主题、控制器生命周期
├── app/
│   ├── app_theme.dart           设计令牌（颜色/圆角/间距）与 ThemeData
│   ├── app_glyphs.dart         统一线稿图标集（24 网格、1.8 描边，替代 Material 图标）
│   ├── app_icons.dart          相机/相册线稿图标（CustomPainter）
│   ├── app_surface.dart        手机全屏 / 宽屏居中相框
│   └── home_shell.dart         动态 Tab 标题栏、左上角设备切换、三 Tab、底部导航
├── core/
│   ├── app_config.dart         默认地址、版本、预览用 dart-define
│   ├── format.dart             日期/字节格式化
│   ├── dlna/                   DD、DIDL、SOAP Browse（原有协议层）
│   ├── cache/                  缩略图磁盘缓存（条件导入，web 为 no-op）
│   ├── images/                 带磁盘缓存的缩略图 ImageProvider + 3 路并发池
│   ├── storage/                设置持久化、isolate 下载 + iOS 后台下载 + 系统相册保存
│   │                           （条件导入，支持 web 预览）
│   ├── pairing/                配对模型、NDEF/OCR 文本解析、平台 Wi-Fi/NFC 通道
│   │                           （条件导入，web/桌面为 UnsupportedPairingService）
│   └── wifi/                   系统 Wi-Fi SSID 读取（条件导入 + 权限处理）
├── state/
│   ├── album_photo.dart        照片 + 日期桶视图模型
│   ├── app_settings.dart       偏好模型、多设备列表与旧单设备迁移、导入 profile 选择
│   ├── download_task.dart       下载队列任务模型
│   └── camera_controller.dart  设备添加/切换/忘记、Wi-Fi 密码缓存、连接状态、相册加载、下载队列
├── features/
│   ├── connect/connect_page.dart  添加相机引导、当前设备卡片、连接面板
│   ├── device/device_switcher_sheet.dart  我的设备列表、切换/添加/重新配对/忘记
│   ├── pair/pair_sheet.dart       手动添加与重新配对弹层
│   ├── album/
│   │   ├── album_page.dart      相册网格、多选栏、日期过滤条
│   │   ├── date_search_sheet.dart  按日期查看面板
│   │   ├── photo_preview_page.dart  全屏分级预览（JPEG_LRG → ORG）
│   │   └── download_flow.dart   下载确认浮层与启动流程
│   ├── download/download_page.dart  待下载、下载进度与批量管理
│   └── settings/settings_page.dart
├── widgets/
│   ├── app_widgets.dart         分组列表、按钮、开关、分段控件、底部弹层、对话框、Toast
│   ├── motion_widgets.dart      显影、滚动数字、对焦框、状态点、NFC 波纹等动效组件
│   ├── transfer_pill.dart       右上角的下载入口和进度胶囊
│   └── poster_style.dart        海报与相册共用的衬线字体链、白色选中环
```

### iOS 后台下载与 Live Activity

iOS 的下载入口把**整条队列**交给原生 `BackgroundDownloadManager`，而不是逐张转交：

- Dart 侧 `IosBackgroundPhotoDownloader.primeQueue` 把当前批次里所有还在排队的照片
  （`taskId / url / fileName / profile`）一次性交给原生；原生按并行下载数自己
  调度，**Flutter isolate 被挂起也不会停**。原生用同一个 `taskId` 记住已经启动/已完成的任务，
  Dart 稍后 `download()` 时只是挂上一个 future，不会重复下载。
- `URLSessionConfiguration.background(withIdentifier: "com.reiraku.relay.photo-sync")`，
  `sessionSendsLaunchEvents = true`、`isDiscretionary = false`，用户主动发起的下载不会被系统
  推迟；后台 session 只使用 `downloadTask`。
- **后台保护（三层）**：
  1. **静音音频保活**（`BackgroundAudioKeepAlive`，`UIBackgroundModes = audio`）。系统只让
     后台 `URLSession` 继续传字节，而保存到相册、启动下一张、刷新实时活动都是**代理回调**，
     需要进程拿到 CPU。批次一开始就激活 `.playback` 音频会话，循环播放一段 −90 dBFS、
     22 kHz 的不可听样本（`mixWithOthers`，不打断用户的音乐，也不产生 Now Playing 条目），
     批次结束立刻停止，所以只在真正同步照片时持有保活。这是 iOS 上唯一能让进程长期被调度的
     背景模式；App Store 审核对「非音频用途的后台音频」有意见（2.5.4），直接安装的构建不受影响。
  2. **后台断言**：每完成一张、每次进度回调都会续一次 `beginBackgroundTask`，保存到相册另有
     自己的断言。
  3. **重试**：相机 Wi-Fi 抖动造成的瞬时错误（超时、连接丢失、DNS 失败等）按 1.5s / 4s 退避
     重试，最多 3 次，只有真正失败才落到「N 张失败」。
- 系统在 App 挂起后继续传输，完成时通过
  `application(_:handleEventsForBackgroundURLSession:completionHandler:)` 唤醒 App。原生把
  临时文件写入「照片」App，再调用保存的 completionHandler；批次计数同时写进 App 的
  Application Support（`PhotoSyncBatchStore`），App 被系统回收后重新启动时，Live Activity
  仍能显示正确的分母。
- `PhotoSyncActivityManager` 在第一批照片入队时请求 Live Activity（ActivityKit 要求 App 在前台），
  之后每秒最多更新一次锁屏卡片和灵动岛（带尾沿补发）；进度、速度与当前照片名都在原生侧采样，
  不依赖 Flutter 是否在运行。批次结束后卡片以结论态保留在锁屏上，下一批开始时让位；组件读取
  `isStale`，app 意外消失超过 120s 的卡片变暗并显示「已暂停更新」。
- 暂停/取消批量操作会调用原生 `cancel`，取消 `URLSessionDownloadTask`，并把该照片从原生的
  待办队列里剔除；Dart 侧的待完成 future 以 `DownloadCanceledException` 结束，队列保留
  可恢复状态。
- **用户在后台多任务里上滑强杀 App 会取消传输**，这是 iOS 的系统行为；首次「本地网络」权限
  弹窗也必须在 App 前台完成，否则后台任务会失败。
- 有静音保活时进程不会被挂起，进度、保存和实时活动的更新连续；若用户手动取消保活用的音频
  会话，`URLSession` 的进度回调会随挂起暂停，实时活动保留最后一次进度，并在系统唤醒 App 交付
  完成事件时更新为完成/失败状态。

相关文件：

```
ios/
├── Shared/
│   └── PhotoSyncActivityAttributes.swift      锁屏/灵动岛共用的 ActivityAttributes
├── Runner/
│   ├── BackgroundDownloadManager.swift        URLSession background + 队列调度/重试/进度
│   ├── BackgroundAudioKeepAlive.swift         批次期间用不可听音频保持进程被调度
│   ├── PhotoSyncBatchStore.swift              批次快照（重启后恢复分母）
│   ├── PhotoSyncActivityManager.swift         Live Activity 生命周期
│   ├── PhotoLibraryWriter.swift               相册写入（前后台共用）
│   ├── PairingChannel.swift                   Keychain + CoreNFC 配对通道
│   └── AppDelegate.swift                      通道注册、后台 session 事件
└── PhotoSyncWidget/
    ├── PhotoSyncWidgetBundle.swift             Widget Extension 入口
    ├── PhotoSyncLiveActivity.swift             锁屏与灵动岛布局
    ├── RelayLiveActivityDesign.swift           海报底、标记块、进度条与实时活动状态表
    ├── Assets.xcassets/                        RelayMark / RelayDefocus（预模糊的品牌标记）
    └── Info.plist                              com.apple.widgetkit-extension
```

Widget Extension 目标需要与主 App 相同的开发团队签名；个人团队请确认
`PhotoSyncWidget` 的 Bundle Identifier 已生成并参与签名。Live Activity 只在 iOS 16.1+
可用，最低部署版本较低的设备仍会正常执行后台下载，只是不显示实时活动。
实时活动不需要 App Group：卡片只显示照片名，两边都不申请额外能力，重签名也不会影响显示。

### 液态玻璃与渐进模糊

现在只有两类液态玻璃效果保留：

- `ProgressiveBlur`：三个主 Tab 的标题带（`HeaderBackdrop`）和原图预览顶部。

设置页开关现在是自绘的 `AppSwitch`（51×31，纸色轨道）。

其余导航壳、卡片、按钮、输入框、底部弹层、确认对话框和 SnackBar 全部改为自研/Material：

- `Scaffold` + 自绘标题栏：标题、副标题、加载进度和右侧操作按钮都使用
  `AppSizes.pageHorizontalPadding`（20dp），与页面内容左右边缘对齐；
- `AppCard`：`raised` 底色 + 20dp 圆角的分组列表，行间是内缩的细线；
- `PrimaryButton` / `AppTextButton` / `CircleIconButton`：Material 实色按钮/圆形按钮，
  无水波纹，圆形按钮按压只缩放；
- `AppFloatingTabBar`：磨砂自绘 64dp 悬浮胶囊（`BackdropFilter` + 半透明填充）、滑动选中块
  和安全区留白；多选时同一个胶囊承载操作栏；
- `FocusPullRoute` 连接下载、关于与入口控件；照片查看器保留共享图片转场，下拉时后方页面同步回焦；
- `showAppSheet` / `showAppDialog`：后方页面先离焦，面板本身只叠着色；非模态 Toast 不改变页面焦点；
- 页面和面板标题有宋体回退字库；文本输入用填充亮度和错误着色表达焦点与校验状态。

`liquid_glass_widgets` 依赖仍保留，但仅用于 `ProgressiveBlur` 以及
`LiquidGlassWidgets.initialize()/wrap()`。`GlassSwitch`、`GlassIconButton`、`GlassTabBar`、
`GlassScaffold`、`GlassAppBar`、`GlassContainer`、`GlassButton`、`GlassTextField` 等均已从
业务代码移除。

布局约定：`contentTopInset` 为状态栏 + 8dp 留白 + 64dp 标题行；浮动底栏不占布局，由 `bottomNavInset`
预留空间。底栏高 64dp（隐藏标签时 56dp），左右各留 20dp，距底部安全区 10dp。相册标题带底部显示
2dp 扫描进度条（`header-album-progress`）。

`main()` 调用 `LiquidGlassWidgets.initialize()` 预加载剩余玻璃/模糊 shader，并用
`LiquidGlassWidgets.wrap(brightnessResolver: Theme.maybeBrightnessOf)` 让开关跟随应用主题。
除开关外不再有需要玻璃主题的控件，`MaterialApp.builder` 只保留文本缩放上限。

## 运行

```bash
flutter pub get
flutter analyze
flutter test
flutter run -d <device-id>      # 真机可用 NFC / 手动配对，或先手动连相机 DIRECT-xxxx Wi-Fi
```

平台配置已包含：

- iOS：本地网络权限、位置权限说明、相册「仅添加照片」权限说明、`NFCReaderUsageDescription`、
  文件共享；`Runner.entitlements` 默认保持为空，不申请 Wi-Fi Info 和 NFC capability，以保证
  默认 provisioning profile 能直接签名（需要时按文件内注释手动开启）；
- Android：网络权限、`CHANGE_NETWORK_STATE`（Android 17 的 `requestNetwork()` 需要）、
  `usesCleartextTraffic`、Wi-Fi 与位置权限、`NFC` 权限和 `android.hardware.nfc`
  （`required=false`）、Android 16+ 实时进度通知的 `POST_NOTIFICATIONS` /
  `POST_PROMOTED_NOTIFICATIONS`，以及仅用于 Android 9 及以下的
  `WRITE_EXTERNAL_STORAGE`（`maxSdkVersion=28`）。

## 打包 Release

发版时只更新 `pubspec.yaml` 的 `version`（当前为 `1.4.0+6`）。版本名按 `major.minor.patch` 递增，
每次发包也应递增 `+` 后的整数构建号。iOS 主 App 和 Live Activity 扩展的安装包使用数字版本 `1.4.0`；版本名带 `-preview` 之类的后缀时，iOS 只取连字符前的数字部分，Android 保留完整后缀。
关于页直接读取当前安装包的版本和构建号，因此传给 Flutter 的 `--build-name` / `--build-number` 覆盖也会反映到页面。

需要在 GPU 受限的设备上复测时，可用 `--dart-define=RELAY_LOW_POWER_UI=true` 关闭玻璃和离焦滤镜，保留色调与层级。系统的「减少动态效果」也会切换为淡入淡出。

Android 和 iOS 构建自动记录当前 Git 提交 SHA，工作区有改动时加上 `-dirty`。关于页显示缩短的哈希，点按可复制完整值。
从源码归档出包时，打包脚本可通过环境变量 `RELAY_BUILD_HASH` 接收提交 SHA，直接调用 Flutter 时可传入
`--dart-define=RELAY_BUILD_HASH=<commit-sha>`。无法获取提交 SHA 时，页面显示「未注入」。

### Android

```bash
flutter build appbundle --release   # Google Play
flutter build apk --release         # 内测/直接安装
```

产物：

- `build/app/outputs/bundle/release/app-release.aab`
- `build/app/outputs/flutter-apk/app-release.apk`

`android/app/build.gradle.kts` 在没有 `android/key.properties` 时会回退到 debug 签名，只适合
内测；上架前先配置 release keystore：

1. 生成并备份 keystore（丢失后无法再更新已上架应用）：

   ```bash
   keytool -genkey -v -keystore ~/relay-release.jks \
     -keyalg RSA -keysize 2048 -validity 10000 -alias relay
   ```

2. 新建 `android/key.properties`（已在 `.gitignore` 中，不会进仓库）：

   ```properties
   storeFile=/Users/<you>/relay-release.jks
   storePassword=...
   keyAlias=relay
   keyPassword=...
   ```

3. `android/app/build.gradle.kts` 会读取该文件：存在时用 release 签名，否则回退 debug 签名。

4. `applicationId` 是 `com.reiraku.relay`（与 iOS Bundle ID 同名）；上架后再改会被商店当成
   一个新应用。

### iOS

```bash
flutter build ipa --release
```

产物在 `build/ios/ipa/`，用 Xcode Organizer 或 Transporter 上传 App Store Connect。需要：

- Mac 上装有 Apple Distribution 证书和 App Store 描述文件（只有 Apple Development 证书时
  无法导出 App Store 包）；
- 主 App（`com.reiraku.relay`）和 Live Activity 扩展（`com.reiraku.relay.PhotoSyncWidget`）
  使用同一个 Team（`L55J6QN6VX`）；
- App Store Connect 已创建该 Bundle ID 的 App，版本与 `pubspec.yaml` 中 `+` 前的版本名一致。

只验证 release 编译、不签名：

```bash
flutter build ios --release --no-codesign
```

IPA 输出到 `build/ios/ipa/`，签名构建的 `.xcarchive` 保留在 `build/ios/archive/`，
导出失败时可用 Xcode Organizer 手动导出。

### macOS（可选）

```bash
flutter build macos --release
```

产物是 `build/macos/Build/Products/Release/Relay.app`；对外分发还需要 Developer ID 签名和公证。

### 构建环境

- Flutter 3.47+ / Dart 3.13+
- Android：JDK 17+、Android SDK（`ANDROID_HOME` 或 `android/local.properties` 指向），
  以及 `cmdline-tools`（`flutter build appbundle` 的最后一步用 `apkanalyzer` 校验
  native 符号是否已剥离；缺少时 AAB 已生成但命令会以失败退出）
- iOS：Xcode（项目使用 Swift Package Manager，不需要 CocoaPods）

## 开发预览

可以用编译期参数指向本地 mock DLNA 服务进行 UI 预览（正常构建不受影响）：

```bash
flutter run -d macos \
  --dart-define=IEM_DD_URL=http://127.0.0.1:8099/DmsDesc.xml \
  --dart-define=IEM_AUTO_CONNECT=true \
  --dart-define=IEM_WIFI_NAME=DIRECT-7A2B:ILCE-6000
```

在 Web 预览时还可通过 `?tab=connect|album|settings` 指定初始 Tab。
`IEM_DD_URL` 只覆盖本次运行的连接地址，不写入设置；`IEM_WIFI_NAME` 只影响「手机是否已在相机 Wi-Fi」的判断，不再作为设备名。

## 测试

- `test/camera_controller_test.dart`：mock DD + ContentDirectory，验证连接、日期桶发现、
  排序、日期过滤与按需读取、慢加载提示状态、多选、并行下载队列、批量暂停/继续/取消/重试、
  并发数偏好、错误映射、偏好持久化、总进度通知快照；
- `test/widget_test.dart`：动态 Tab 标题、标题/内容边距对齐、自研浮动底栏（含磨砂、无波纹、名称隐藏）、页面顶部/底部留白、按日期
  过滤与慢加载提示、相册深色纸面与标题/底栏配色、三列网格与衬线日期分节、白环选中态、连接状态、添加相机引导与手动添加、左上角设备列表与切换、保存设备后再连接、
  当前 Wi-Fi 不作为设备名、最近拍摄按需分页与导入当前照片、镜头行与 EXIF 参数行、原图预览、多选与滑动刷选、下载确认浮层、
  下载进度页、设置与并发数；
- `test/download_page_test.dart`：下载进度页的排队/下载中/完成状态与并行并发数；
- `test/download_notifier_test.dart`：Android 实时通知通道的进度/完成/取消参数，以及缺少
  原生实现时的降级；
- `test/background_photo_downloader_test.dart`：iOS 后台下载通道的 enqueue、原生进度/结果
  事件、错误映射与缺少原生实现时的 isolate 降级；
- `test/download_page_test.dart` 中的批量管理用例：管理模式、全选/全不选、批量取消的按钮
  可用状态与任务状态变化；
- `test/photo_downloader_io_test.dart`：真实 HTTP 服务 + isolate worker，验证进度、文件
  完整性、并行下载、取消中止、相册写入失败的错误映射与临时目录清理；
- `test/exif_test.dart`：真实 `JPEG_SM` 夹具的 EXIF 解析（时间/ISO/光圈/快门/焦距/镜头）、
  截断与无 EXIF 的降级、镜头行/参数行拆分与快门格式化；
- `test/settings_and_photo_test.dart`：profile 选择、JSON 兼容、并发数范围、日期/
  字节格式、文件名清洗、Wi-Fi 名称归一化；
- `test/pairing_test.dart`：NFC 文本/二进制/JSON 解析、全角标点、多设备 JSON 持久化与旧
  `pairedCamera` 迁移、添加设备只保存不联网、按当前设备加入对应 Wi-Fi、切换/忘记设备、NFC
  添加、Wi-Fi 加入失败文案、当前 Wi-Fi 不会自动变成相机；
- `test/ptp_ip_test.dart`：PTP/IP 假服务器（真实的 EndData=11、三参数 `0x101B`、`0x9434`
  索引、`0x9431` 私有分块读）验证握手、相册枚举、索引与遍历回退、分块下载、断点续传与
  `GetObject` 回退；
- `test/ptp_downloader_test.dart`：尼康下载落盘策略——JPEG 进相册、NEF 进应用目录、
  `.part` 续传、完整 `.part` 直接发布；
- `test/download_batch_limit_test.dart`：大批量默认「最新 20 张」、可切换为全部；
- `test/foreground_transfer_test.dart`：前台服务随下载队列启动/释放，以及阻塞下载时的生命周期；
- `test/ptp_diagnostics_test.dart`：传输日志追加、读取、清空与 512 KiB 轮转；
- `test/client_test.dart` / `didl_test.dart` / `dd_test.dart`：协议层回归。

## 设计系统

界面遵循「暗房（Darkroom）」设计系统：

- **颜色、圆角、字号**：`lib/app/app_theme.dart`（`AppColors`、`AppRadius`、`AppSizes`、`AppText`）。
  照片是屏幕上唯一的饱和色；状态色（`live` / `warn` / `danger`）只出现在点、环、图标和短词上。
- **图标**：`lib/app/app_glyphs.dart` 是唯一的图标集（`GlyphIcon(AppGlyph.xxx)`），按 24 网格、
  1.8 描边绘制；业务代码不再使用 Material `Icons`。
- **动效**：`lib/app/motion.dart` 定义全部时长与曲线（`Motion.settle`、`Motion.emph` 等）；入场
  （`Motion.enter` / `enterMove` / `enterShared`）比对应的退场慢约四分之一，
  `lib/widgets/motion_widgets.dart` 提供可复用的动效组件。系统开启「减弱动态效果」时，位移动画
  退化为 150ms 以内的淡入淡出，循环动画停止。
