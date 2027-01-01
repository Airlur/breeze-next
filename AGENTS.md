# Breeze 项目速览（Codex 记忆用）

语言规则
1. 只允许使用简体中文回答 - 所有思考、分析、解释和回答都必须使用简体中文
2. 简体中文优先 - 优先使用中文术语、表达方式和命名规范
3. 简体中文注释 - 生成的代码注释和文档都应使用简体中文
4. 中文思维 - 思考过程和逻辑分析都使用简体中文进行

互动式交流

1. 提问引导：通过提问帮助用户深入理解问题
2. 思路验证：帮助用户验证自己的思路是否正确
3. 代码审查：提供详细的代码审查和改进建议
4. 持续跟进：关注问题解决后的效果和用户反馈

## 项目初始化检查清单
- 分析项目结构和技术栈
- 理解依赖关系和配置文件
- 识别主要模块和功能
- 检查代码质量和规范
- 提供优化建议

## 当前状态
- Flutter 3.35.7；Android：AGP 8.9.1，Kotlin 2.1.0，Gradle 包：`https://mirrors.aliyun.com/macports/distfiles/gradle/gradle-8.9-all.zip`。
- 主要依赖：file_picker 8.0.0，permission_handler 12.0.1，qr_code_scanner_plus 2.0.14，device_info_plus 12.2.0，image_picker 1.2.0，camera 0.11.3，image_gallery_saver_plus 4.0.1，share_plus 12.0.1，provider 6.1.2，sqflite 2.3.3+1，shared_preferences 2.3.3，path_provider 2.1.4，mime 2.0.0，open_filex 4.4.0。
- **新增依赖 (ML Kit)**: google_mlkit_text_recognition 0.15.0 (含离线中文包 text-recognition-chinese 16.0.0), google_mlkit_barcode_scanning 0.14.1, google_mlkit_commons 0.9.0+。

## 目录速览（lib）
- main.dart：入口，直接进入 HomeScreen，初始化 Storage/DB。
- screens/home：home_screen.dart（消息列表、发送、附件）、home_controller.dart（本地消息/文件 CRUD、搜索、扫码结果处理）。
- screens/qr_scan：scan_screen.dart（**统一相机流**：扫码/识字切换、Google ML Kit 识别）、qr_screen.dart（生成/保存/分享 QR）、scan_result_screen.dart（扫码结果展示）。
- widgets/messages：text_message_item.dart、file_message_item.dart、message_action_menu.dart（长按菜单）。
- widgets/home：settings_menu.dart；widgets/common：toast/loading/dialog。
- services/local：db_service.dart（sqflite 三表：messages/files/devices）、storage_service.dart（设备信息、文件存取）。
- utils：permission_util.dart（权限封装），logger.dart，**mlkit_utils.dart** (相机图像流转 InputImage)。

## 已实现要点
- 本地消息/文件存储与展示，搜索框（文本内容）、长按菜单（复制/编辑/删除/生成二维码），消息列表默认最新在底部，发送后无跳动。
- 消息：左滑快捷二维码（松手触发）、右滑删除确认；文件消息可直接打开本地文件并提供确认；文本消息支持识别链接并保持自定义长按菜单；启动耗时日志记录。
- **智能扫码/识字**：
    - **统一相机架构**：使用 `camera` 插件底座 + `Google ML Kit` 算法，实现“扫码”与“识字”模式无缝瞬间切换（无黑屏）。
    - **二维码扫描**：后台实时流检测 (`google_mlkit_barcode_scanning`)，支持相册识别。
    - **OCR 识字**：支持**离线中文/英文识别** (`google_mlkit_text_recognition` + 中文模型包)，全屏取景，拍照后识别。
    - **交互优化**：左右滑动手势切换模式，独立的状态锁防止 UI 卡死，全屏预览（无黑边）。
- 二维码生成/保存/分享，二维码展示与保存 UI 美化。
- 权限申请封装（相机/存储/相册），withValues 避免过时 API。
- Android 桌面快捷方式：长按应用图标可直接唤起“扫一扫”页面并回传结果。
- Android 依赖：因启用 R8 + Flutter deferred components，默认引入 `com.google.android.play:core/core-ktx` 以满足 SplitCompat；**修复 Manifest 合并冲突** (tools:replace)。
- APK 体积：AGP 8.9.1 默认将 so 以未压缩方式打包，已启用 packaging.jniLibs.useLegacyPackaging = true 保持历史体积。

## 待开发/完善（由易到难，含前端/本地为主，后端待建）
1) 消息：多选批量操作/转发完善；文件消息 UI（图片/视频预览、普通文件气泡优化）；真实网络下载与进度、二维码内容改为下载链接；附件选择器需进一步支持分类与预览。
2) 设备/文件管理（本地）：设备列表与删除；清空消息；文件管理入口及列表。
3) 登录认证（本地占位）：主密码登录页、设备初始化与记录；后端建好后接入验证。
4) UI/提示：文件发送/下载进度；网络/权限/同步等关键错误提示与日志；启动耗时、关键流程性能日志细化。
5) 后端/同步（待 Cloudflare/Supabase 项目）：登录/设备/消息同步、WebSocket、文件云存储，提供 API 规范后接入。
6) 其他：退出登录、运行日志扩展（网络/文件/DB/扫码失败等）。

## 近期变更
- **重构扫码模块**：移除 `mobile_scanner`，统一使用 `camera` + `ML Kit`。
- **OCR 增强**：修复中文乱码（引入 `text-recognition-chinese`），实现离线中文识别；修复点击拍照无限 Loading 问题（分离流与拍照状态）。
- **体验优化**：扫码页左右滑动切换模式；修复相机预览比例导致的黑边问题。
- **Android 构建修复**：解决 `AndroidManifest` 中权限声明冲突与 SDK 版本合并错误。
- 消息列表默认展示最新消息在底部（ListView reverse），长按文本编辑能正确更新提示。
- 消息：左滑快捷二维码（松手触发）、右滑删除确认；文件消息支持本地打开；文本链接可点击且菜单保持。

## 运行/调试提示
- 常用命令：`flutter clean`、`flutter pub get`、`flutter run -v`。
- 本地真机权限需重新安装应用测试；Gradle 包使用阿里镜像。
- **注意**：修改了原生依赖（Manifest/Gradle），需 Stop 后重新 Run，热重载无效。

## 约定
- 异步后使用 `context.mounted` 再操作 UI/Navigator。
- UI 透明度用 `withValues(alpha: …)`，避免过时 API。
- 消息列表按时间升序存储，展示时反转 + reverse，默认停留最新。***
- 在完成一个较为完整的任务之后，给出git commit的信息，使用中文信息，内容简洁涵盖本次修改的主要信息，参考以往git提交的记录格式，选取不同的类型：如 fix/feat/build/ci/pref等：xxx。同时继续对AGENTS.md文档进行修改更新，确保记忆正确。

## 文档规范
- 代码注释使用简体中文
- API 文档用简体中文编写
- 技术文档用简体中文撰写
- 用户指南用简体中文说明
## breeze-next 第一阶段（2026-12-30）
- 包名 com.airlur.breeze_next，应用名 Breeze，版本 0.1.0-beta.1+1；pubspec name 保留 breeze 减少 import 风险。
- 主题四套+跟随系统（config/theme.dart + services/local/app_settings.dart 持久化）；登录为本地模拟校验，默认服务器 https://breeze.example.com。
- 主界面/消息/输入/设置重写：screens/home、screens/login、screens/settings、widgets/messages/message_bubble.dart；扫码/OCR/QR（screens/qr_scan）原样保留。
- DB v2：messages.target_device_id、devices.is_online，onUpgrade 容错迁移；模拟设备种子 sim-*，在线/云端用量/改密码/清云端为模拟并在 UI 标注。
- 语音：record ^6.1.1 + audioplayers ^6.5.0；右滑二维码、左滑删除撤销。
- CI：.github/workflows/build.yml（push main/workflow_dispatch，Flutter 3.35.7，release+debug 签名回退，artifact+Release），已删除需 keystore secrets 的旧 workflow 与过期 pubspec.lock。
- 界面清单块1 视觉基础（2026-12-30）：顶栏悬浮玻璃胶囊（config/theme.dart GlassCard 共用顶栏/输入胶囊，非玻璃主题退化实色）、扫描图标 center_focus_weak、气泡统一灰底（玻璃主题沿用半透明卡片色）、输入三按钮收进胶囊内部、玻璃背景收敛蓝灰单色系。
- 界面清单块2 附件 TG 式+文件格式图标（2026-12-30）：点加号底部弹层（widgets/attach/attachment_sheet.dart，DraggableScrollableSheet 上滑展开/下滑关闭、底部胶囊分类栏相册/文件/视频/音频、相册网格预览多选序号角标、文件页最近文件+内部存储多选、选中逐个 sendFileMessage 落库）；新增依赖 photo_manager ^3.6.0（相册读取，权限拒绝/部分授权有提示）与 flutter_svg ^2.0.10；文件格式图标 12 个自制 SVG（assets/file_icons，TG 折角彩色，widgets/common/file_type_icon.dart 按后缀映射），文件气泡与文件管理列表共用。
- 界面清单块3 @与弹层（2026-12-30）：@ 标签进输入胶囊内（设备头像+@名+✕，发送后清除）、输入 @/长按消息头像在输入框上方浮出设备列表（可筛选/高亮）、设备切换与三点菜单改顶栏下方锚点浮层（原型 top:76）、长按菜单锚定气泡上方三列网格+箭头；全部弹层（设备/@/三点/长按/附件/转发/对话框/设置底弹层）玻璃主题走 config/theme.dart GlassSurface/GlassAlertDialog 毛玻璃半透明浓底，非玻璃实色，dialog/bottomSheet/popupMenu 主题兜底。
- 界面清单块4 设置与确认（2026-12-30）：设置页对原型 v3（线性图标盒 .sic、文案/行尾值、通知频道服务器告警/价格监控/备份结果、云端存储/导出数据/导入数据/清除本地缓存/清除某台设备记录/清除云端全部数据、退出登录并入清除组）；同名同图标（设备管理 devices_outlined、文件管理 folder_outlined、导出 file_upload_outlined 与三点菜单一致，导入 file_download_outlined 成对，扫码 center_focus_weak，复制 content_copy_outlined，分享 share_outlined）；清除设备记录改选设备逐台清消息记录（DB clearDeviceRecords 按 sender/target）；导出先确认弹窗（条数+文件名）→ backup_日期_流水号.json（流水号按日持久化递增）→ App 内分享面板（widgets/common/share_sheet.dart 预览卡+保存到文件/复制路径/分享到其他应用，玻璃毛玻璃；多选文本/文件管理/二维码分享同走面板）；删除类二次确认共用 widgets/common/confirm_dialog.dart 危险按钮红色（设备移除/文件删除/云端大文件/清缓存/清记录/清云端/退出/多选删除/清日志），单条与多选删消息保留撤销 Toast（多选快照可恢复）。原型 Logo 样式行未实现（无 Logo 切换系统）；Toast 样式/语音/图片查看/云端布局留后续块。
- 界面清单块5 Toast 与语音图片（2026-12-30）：Toast 按 BreezeUI.html 提示示例改柔和浅底+同色边框/图标/字（成功绿/错误红/警告黄/普通灰蓝，深色同色系深底），顶部胶囊滑入，撤销按钮同色实心胶囊大触摸区、带操作至少 5 秒。麦克风 Muse 式：点按进录音状态（胶囊内 ✕ 取消+红点+真实振幅波形+计时+发送），长按麦克风/长按空输入框按住说话（松开发送、上滑取消）；语音气泡波形+秒数（DB v3 files.duration_seconds 落库，旧语音播放器探测）、宽度随时长、播放进度点亮、暂停续播；转文字仅预留 services/local/voice_transcription.dart 接口。图片 App 内查看页 widgets/messages/image_viewer_screen.dart（黑底沉浸、双指/双击缩放、下滑关闭、单击切顶底栏，底部保存相册/分享面板/删除二次确认；主页删除走撤销 Toast，文件管理图片同走查看页）。展开输入恢复原版 breeze-src message_input（底部上滑面板、拖拽条、右侧收起箭头+底部发送、视觉行>3 显示 keyboard_arrow_up、实时同步回主框）。模拟设备种子消息一次性（sim-msg-*，标注【模拟消息】，删后不复活）测多设备瀑布流。云端存储布局未动（块6）。
- 界面清单块6 云端存储 TG 式+beta 打包（2026-12-30）：云端存储详情重写（screens/settings/cloud_storage_screen.dart，总量环形图按分类分段+分段占比条、已用/10GB 模拟配额标注+剩余+文件数、分类占比图片/视频/音频/文件/其他彩色图标盒+个数+大小+占已用百分比条、大文件按大小排序列表带格式图标/类型/大小/上传时间/来源设备（设备表映射、本机标注）/删除二次确认、默认前 20 可展开全部、清理大文件入口按钮滚动定位、查看全部文件跳文件管理）；版本号 0.1.0-beta.1+1（设置页显示 0.1.0-beta.1），workflow Release tag 改 v{display_version}（不带 +build）且版本含 - 自动 prerelease 预发布。
- beta.7（2027-01-01）：按住说话浮层按用户确认的 v9 原型/QQ 图重做为白面板渐变+同圆心环带弧区（内端圆头、黑体倾斜字、底部浅蓝弧线同曲率），手指进弧区触发、滑入弹跳放大高亮；输入展开箭头移至右上角发送按钮上方。版本 0.1.0-beta.7+7。
- beta.8（2027-01-02）：按住说话按 v11 原型整体下移（胶囊中心约屏高 76%）、胶囊字不加粗、滑入胶囊消失字变红/蓝、气泡固定只变形状、红蓝调亮（FF4D4F/1AADFF，含消息左右滑）；转文字页 × 下移气泡上方、去垃圾桶。版本 0.1.0-beta.8+8。
