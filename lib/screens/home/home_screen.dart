import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import '../../config/theme.dart';
import '../../models/device.dart';
import '../../models/file.dart';
import '../../models/message.dart';
import '../../services/local/app_settings.dart';
import '../../utils/shortcut_handler.dart';
import '../../widgets/attach/attachment_sheet.dart';
import '../../widgets/common/confirm_dialog.dart';
import '../../widgets/common/export_flow.dart';
import '../../widgets/common/share_sheet.dart';
import '../../widgets/common/toast.dart';
import '../../widgets/messages/message_bubble.dart';
import '../qr_scan/qr_screen.dart';
import '../qr_scan/scan_screen.dart';
import '../settings/device_management_screen.dart';
import '../settings/file_management_screen.dart';
import '../settings/settings_screen.dart';
import 'home_controller.dart';

/// 主界面：顶栏、消息列表、输入区
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _inputController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final AudioRecorder _recorder = AudioRecorder();

  bool _searchOpen = false;
  bool _recording = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;
  String? _recordPath;
  /// @ 设备列表浮层是否打开（输入框上方，原型 .mentionpop）
  bool _mentionPopOpen = false;

  /// 长按消息头像打开 @ 列表时高亮的那台设备
  String? _mentionHighlightId;

  /// 长按打开的 @ 列表钉住显示（打字不收起，点选/再次长按/发附件时关闭）
  bool _mentionPinned = false;

  /// 设备切换浮层 / 三点菜单是否打开（顶栏下方锚点浮层，原型 .pop/.menu）
  bool _devicePopOpen = false;
  bool _menuOpen = false;

  /// @ 选择的临时目标（优先于顶栏当前目标），标签在输入框内可取消，
  /// 发送后清除（原型 setMention(null)）
  Device? _mentionDevice;

  final Set<String> _selected = {};
  bool get _multiMode => _selected.isNotEmpty || _multiModeFlag;
  bool _multiModeFlag = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<HomeController>().init();
      ShortcutHandler.instance.init(() {
        if (mounted) _openScan();
      });
    });
    _inputController.addListener(_onInputChanged);
  }

  @override
  void dispose() {
    _inputController.removeListener(_onInputChanged);
    _inputController.dispose();
    _searchController.dispose();
    _inputFocus.dispose();
    _recordTimer?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  /// 末尾 @ 查询（原型 /@[^@\s]*$/），无则 null
  String? get _mentionQuery {
    final RegExpMatch? m =
        RegExp(r'@([^@\s]*)$').firstMatch(_inputController.text);
    return m?.group(1);
  }

  void _onInputChanged() {
    // 输入 @（可带筛选字）在输入框上方浮出设备列表，删掉 @ 即收起
    final bool show = _mentionQuery != null || _mentionPinned;
    _mentionPopOpen = show;
    if (!show) _mentionHighlightId = null;
    if (mounted) setState(() {});
  }

  /// 选中 @ 设备：去掉末尾 @查询，输入框内出现带头像的标签
  void _selectMention(Device device) {
    final String current = _inputController.text;
    final String stripped = current.replaceFirst(RegExp(r'@[^@\s]*$'), '');
    if (stripped != current) {
      _inputController.text = stripped;
      _inputController.selection =
          TextSelection.collapsed(offset: stripped.length);
    }
    setState(() {
      _mentionDevice = device;
      _mentionPopOpen = false;
      _mentionPinned = false;
      _mentionHighlightId = null;
    });
    _inputFocus.requestFocus();
  }

  String? get _effectiveTargetId =>
      _mentionDevice?.deviceId ?? context.read<AppSettings>().targetDeviceId;

  String _targetLabel(HomeController controller, AppSettings settings) {
    if (_mentionDevice != null) return '@ ${_mentionDevice!.deviceName}';
    final Device? d = controller.deviceById(settings.targetDeviceId);
    return d?.deviceName ?? '全部设备';
  }

  // ---------- 顶栏动作 ----------
  Future<void> _openScan() async {
    final dynamic result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ScanScreen()),
    );
    if (!mounted) return;
    if (result is String && result.isNotEmpty) {
      await context.read<HomeController>().handleScanResult(result, context);
    }
  }

  /// 设备头像底色（原型各设备彩色 devav，按类型/ id 稳定取色）
  Color _deviceColor(Device device) {
    switch (device.deviceType) {
      case 'windows':
        return const Color(0xFF0EA5E9);
      case 'macos':
        return const Color(0xFF6366F1);
      case 'ios':
        return const Color(0xFF111827);
      case 'android':
        return device.deviceId.startsWith('sim-')
            ? const Color(0xFFA855F7)
            : const Color(0xFF111827);
      default:
        return const Color(0xFF22C55E);
    }
  }

  IconData _deviceIcon(Device device) {
    switch (device.deviceType) {
      case 'windows':
        return Icons.laptop_windows_outlined;
      case 'macos':
        return Icons.laptop_mac_outlined;
      case 'ios':
        return Icons.phone_iphone_outlined;
      case 'android':
        return Icons.phone_android_outlined;
      default:
        return Icons.devices_outlined;
    }
  }

  /// 设备行（原型 .devrow）：彩色头像、名称、在线点+副标题、选中蓝底+勾
  Widget _deviceRow(
    HomeController controller, {
    required Device? device,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color subColor = dark ? Colors.white60 : const Color(0xFF475467);
    final bool isSelf =
        device != null && device.deviceId == controller.selfDeviceId;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected
                ? const Color(0xFF3B82F6).withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: device == null
                      ? const Color(0xFF3B82F6)
                      : _deviceColor(device),
                  borderRadius: BorderRadius.circular(
                      context.read<AppSettings>().avatarCircle ? 20 : 13),
                ),
                child: Icon(
                  device == null
                      ? Icons.devices_outlined
                      : _deviceIcon(device),
                  color: Colors.white,
                  size: 21,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      device == null
                          ? '全部设备'
                          : (isSelf
                              ? '${device.deviceName}（本机）'
                              : device.deviceName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 1),
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: device == null || device.isOnline
                                ? const Color(0xFF22C55E)
                                : const Color(0xFF9CA3AF),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            device == null
                                ? '统一瀑布流'
                                : (device.isOnline
                                    ? '在线（模拟）'
                                    : '离线（模拟）'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: subColor),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (selected)
                const Icon(Icons.check,
                    color: Color(0xFF3B82F6), size: 20),
            ],
          ),
        ),
      ),
    );
  }

  /// 转发选设备：原型为底部弹层（openSheet），玻璃主题毛玻璃面
  Future<Device?> _pickDevice({required String title}) async {
    final controller = context.read<HomeController>();
    return showModalBottomSheet<Device>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GlassSurface(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 26),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(
                    color: const Color(0xFF7F8CB4).withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 14, 6, 12),
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w600)),
              ),
              for (final device in controller.devices)
                _deviceRow(
                  controller,
                  device: device,
                  selected: false,
                  onTap: () => Navigator.pop(ctx, device),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 点顶栏标题 / 长按顶栏头像：顶栏下方浮层切换发送目标
  /// （原型 .pop top:76 left/right:14，不再是底部弹层）
  void _switchTargetDevice() {
    setState(() {
      _devicePopOpen = !_devicePopOpen;
      _menuOpen = false;
      _mentionPopOpen = false;
      _mentionPinned = false;
    });
  }

  Future<void> _selectTargetDevice(Device? device) async {
    final settings = context.read<AppSettings>();
    setState(() => _devicePopOpen = false);
    await settings.setTargetDevice(device?.deviceId);
    if (!mounted) return;
    setState(() => _mentionDevice = null);
    Toast.info(context, '发送到：${device?.deviceName ?? '全部设备'}');
  }

  // ---------- 发送 ----------
  Future<void> _sendText() async {
    final String text = _inputController.text.trim();
    if (text.isEmpty) return;
    final String? target = _effectiveTargetId;
    _inputController.clear();
    if (_mentionDevice != null) setState(() => _mentionDevice = null);
    await context
        .read<HomeController>()
        .sendTextMessage(text, targetDeviceId: target);
  }

  /// 点加号打开 TG 式附件弹层（块2），选中后逐个真实落库发送
  Future<void> _openAttachmentSheet() async {
    setState(() {
      _mentionPopOpen = false;
      _mentionPinned = false;
      _devicePopOpen = false;
      _menuOpen = false;
    });
    _inputFocus.unfocus();
    final List<PickedAttachment>? picked =
        await showAttachmentSheet(context);
    if (!mounted || picked == null || picked.isEmpty) return;
    final controller = context.read<HomeController>();
    final String? target = _effectiveTargetId;
    int sent = 0;
    for (final PickedAttachment item in picked) {
      try {
        await controller.sendFileMessage(
          item.path,
          targetDeviceId: target,
          displayName: item.name,
        );
        sent++;
      } catch (e) {
        if (mounted) Toast.error(context, '发送失败：${item.name}');
      }
    }
    if (mounted && sent > 0) {
      if (_mentionDevice != null) setState(() => _mentionDevice = null);
      Toast.success(context, sent == 1 ? '文件已发送（本地）' : '已发送 $sent 个文件（本地）');
    }
  }

  // ---------- 录音 ----------
  Future<void> _toggleRecord() async {
    if (_recording) {
      await _stopAndSendRecord();
      return;
    }
    final PermissionStatus status = await Permission.microphone.request();
    if (!mounted) return;
    if (!status.isGranted) {
      Toast.warning(context, '需要麦克风权限才能录音');
      return;
    }
    try {
      if (!await _recorder.hasPermission()) {
        if (mounted) Toast.warning(context, '需要麦克风权限才能录音');
        return;
      }
      final Directory docs = await getApplicationDocumentsDirectory();
      _recordPath =
          '${docs.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        RecordConfig(encoder: AudioEncoder.aacLc),
        path: _recordPath!,
      );
      if (!mounted) return;
      setState(() {
        _recording = true;
        _recordSeconds = 0;
      });
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _recordSeconds++);
      });
    } catch (e) {
      if (mounted) Toast.error(context, '录音启动失败：$e');
    }
  }

  Future<void> _stopAndSendRecord() async {
    _recordTimer?.cancel();
    final String? path = await _recorder.stop();
    if (!mounted) return;
    setState(() => _recording = false);
    final String? sendPath = path ?? _recordPath;
    if (sendPath == null || !File(sendPath).existsSync()) {
      Toast.warning(context, '录音文件不存在');
      return;
    }
    if (_recordSeconds < 1) {
      Toast.warning(context, '录音太短');
      return;
    }
    await context.read<HomeController>().sendFileMessage(
          sendPath,
          targetDeviceId: _effectiveTargetId,
          type: 'voice',
          displayName:
              '语音_${DateTime.now().millisecondsSinceEpoch}.m4a',
        );
    if (!mounted) return;
    if (_mentionDevice != null) setState(() => _mentionDevice = null);
    Toast.success(context, '语音已发送（本地）');
  }

  Future<void> _cancelRecord() async {
    _recordTimer?.cancel();
    await _recorder.stop();
    if (!mounted) return;
    setState(() => _recording = false);
    Toast.info(context, '录音已取消');
  }

  // ---------- 消息动作 ----------
  Future<void> _deleteWithUndo(Message message) async {
    final controller = context.read<HomeController>();
    final DeletedSnapshot? snapshot = await controller.deleteMessage(message.id);
    if (!mounted || snapshot == null) return;
    Toast.show(
      context,
      '消息已删除',
      type: ToastType.info,
      icon: Icons.delete_outline,
      duration: const Duration(seconds: 4),
      actionLabel: '撤销',
      onAction: () => controller.restoreMessage(snapshot),
    );
  }

  void _openQr(Message message, HomeController controller) {
    String content;
    if (message.isText) {
      content = message.content;
    } else {
      final FileModel? f = controller.fileCache[message.content];
      content = f != null ? '文件：${f.filename}（${f.formattedSize}）' : message.toQrData();
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => QrScreen(content: content)),
    );
  }

  Future<void> _forward(List<String> ids) async {
    final Device? device = await _pickDevice(title: '转发到');
    if (!mounted) return;
    // 取消选择时不转发；选择设备后转发
    if (device == null) return;
    await context
        .read<HomeController>()
        .forwardMessages(ids, device.deviceId);
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _multiModeFlag = false;
    });
    Toast.success(context, '已转发到 ${device.deviceName}（本地）');
  }

  Future<void> _editMessage(Message message) async {
    final textController = TextEditingController(text: message.content);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassAlertDialog(
        title: const Text('编辑消息'),
        content: TextField(
          controller: textController,
          autofocus: true,
          maxLines: 5,
          minLines: 1,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存')),
        ],
      ),
    );
    if (ok == true && textController.text.trim().isNotEmpty && mounted) {
      await context
          .read<HomeController>()
          .editTextMessage(message.id, textController.text);
      if (mounted) Toast.success(context, '已编辑');
    }
    textController.dispose();
  }

  /// 长按浮动菜单（原型 .bubble-menu）：锚定长按位置上方，
  /// 246 宽三列网格 + 小箭头，顶部空间不够时翻到下方；毛玻璃面。
  Future<void> _showActionMenu(
      Message message, HomeController controller, Offset anchor) async {
    final bool isFile = message.isFile;
    final List<(IconData, String, String)> items = isFile
        ? [
            (Icons.forward_outlined, '转发', 'forward'),
            (Icons.check_circle_outline, '多选', 'multi'),
            (Icons.download_outlined, '下载/打开', 'open'),
            (Icons.qr_code_2_outlined, '二维码', 'qr'),
            (Icons.delete_outline, '删除', 'delete'),
          ]
        : [
            (Icons.content_copy_outlined, '复制', 'copy'),
            (Icons.edit_outlined, '编辑', 'edit'),
            (Icons.forward_outlined, '转发', 'forward'),
            (Icons.check_circle_outline, '多选', 'multi'),
            (Icons.qr_code_2_outlined, '二维码', 'qr'),
            (Icons.delete_outline, '删除', 'delete'),
          ];

    const double menuW = 246;
    // 每行约 62（图标21+间距5+字12+上下内边距18），两行 + 面内边距 14
    const double menuH = 138;
    final Size screen = MediaQuery.sizeOf(context);
    final double topInset = MediaQuery.viewPaddingOf(context).top;
    final double left =
        math.max(10, math.min(screen.width - menuW - 10, anchor.dx - menuW / 2));
    double top = anchor.dy - menuH - 18;
    bool below = false;
    if (top < topInset + 86) {
      top = anchor.dy + 18;
      below = true;
    }
    final double arrowX =
        math.max(26, math.min(menuW - 26, anchor.dx - left));

    final String? action = await showDialog<String>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (ctx) {
        final bool dark = Theme.of(ctx).brightness == Brightness.dark;
        final Color arrowColor = AppGlass.of(ctx)
            ? (dark
                ? const Color(0xFF22243C).withValues(alpha: 0.78)
                : Colors.white.withValues(alpha: 0.72))
            : (dark ? const Color(0xFF1C1C1E) : Colors.white);
        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: menuW,
              child: Material(
                type: MaterialType.transparency,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    GlassSurface(
                      borderRadius: BorderRadius.circular(20),
                      padding: const EdgeInsets.all(7),
                      child: GridView.count(
                        crossAxisCount: 3,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 4,
                        crossAxisSpacing: 4,
                        childAspectRatio: 1.28,
                        children: [
                          for (final item in items)
                            InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => Navigator.pop(ctx, item.$3),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(item.$1,
                                      size: 21,
                                      color: item.$3 == 'delete'
                                          ? const Color(0xFFE5484D)
                                          : null),
                                  const SizedBox(height: 5),
                                  Text(item.$2,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: item.$3 == 'delete'
                                            ? const Color(0xFFE5484D)
                                            : null,
                                      )),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: arrowX - 6,
                      top: below ? -6 : null,
                      bottom: below ? null : -6,
                      child: Transform.rotate(
                        angle: math.pi / 4,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: arrowColor,
                            border: Border(
                              right: below
                                  ? BorderSide.none
                                  : BorderSide(
                                      color: dark
                                          ? Colors.white
                                              .withValues(alpha: 0.34)
                                          : Colors.white
                                              .withValues(alpha: 0.75)),
                              bottom: below
                                  ? BorderSide.none
                                  : BorderSide(
                                      color: dark
                                          ? Colors.white
                                              .withValues(alpha: 0.34)
                                          : Colors.white
                                              .withValues(alpha: 0.75)),
                              left: below
                                  ? BorderSide(
                                      color: dark
                                          ? Colors.white
                                              .withValues(alpha: 0.34)
                                          : Colors.white
                                              .withValues(alpha: 0.75))
                                  : BorderSide.none,
                              top: below
                                  ? BorderSide(
                                      color: dark
                                          ? Colors.white
                                              .withValues(alpha: 0.34)
                                          : Colors.white
                                              .withValues(alpha: 0.75))
                                  : BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: message.content));
        if (mounted) Toast.success(context, '已复制');
      case 'edit':
        await _editMessage(message);
      case 'forward':
        await _forward([message.id]);
      case 'multi':
        setState(() {
          _multiModeFlag = true;
          _selected.add(message.id);
        });
      case 'qr':
        _openQr(message, controller);
      case 'open':
        final FileModel? f = controller.fileCache[message.content];
        if (f != null && File(f.url).existsSync()) {
          final result = await OpenFilex.open(f.url);
          if (!mounted) return;
          if (result.type != ResultType.done) {
            Toast.error(context, '打开失败：${result.message}');
          }
        } else {
          Toast.warning(context, '本地文件不存在');
        }
      case 'delete':
        await _deleteWithUndo(message);
    }
  }

  Future<void> _expandInput() async {
    final textController =
        TextEditingController(text: _inputController.text);
    final bool? send = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(ctx, false),
            ),
            title: const Text('编辑消息'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('发送'),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: textController,
              autofocus: true,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              decoration: const InputDecoration(
                hintText: '输入消息…',
                border: InputBorder.none,
                filled: false,
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted) {
      textController.dispose();
      return;
    }
    _inputController.text = textController.text;
    _inputController.selection =
        TextSelection.collapsed(offset: _inputController.text.length);
    textController.dispose();
    if (send == true) await _sendText();
  }

  // ---------- 构建 ----------
  @override
  Widget build(BuildContext context) {
    final controller = context.watch<HomeController>();
    final settings = context.watch<AppSettings>();
    final List<Message> messages = controller.messages;
    final String initial = settings.account.isNotEmpty
        ? settings.account.substring(0, 1).toUpperCase()
        : 'B';

    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                _topBar(controller, settings, initial),
          Expanded(
            child: controller.isLoading
                ? const Center(child: CircularProgressIndicator())
                : messages.isEmpty
                    ? _emptyState(controller)
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: messages.length,
                        itemBuilder: (context, index) {
                          final Message message =
                              messages[messages.length - 1 - index];
                          return _messageRow(
                              context, controller, settings, message);
                        },
                      ),
          ),
                if (_multiMode)
                  _multiBar(controller)
                else
                  _inputArea(controller, settings),
              ],
            ),
          ),
          // 设备切换 / 三点菜单打开时点任意处关闭（原型 closePops）
          if (_devicePopOpen || _menuOpen)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _devicePopOpen = false;
                  _menuOpen = false;
                }),
              ),
            ),
          if (_devicePopOpen) _devicePop(controller, settings),
          if (_menuOpen) _mainMenu(controller),
          if (_mentionPopOpen && !_multiMode) _mentionPop(controller),
        ],
      ),
    );
  }

  /// 设备切换浮层（原型 .pop：top:76、左右 14、圆角24、内边距8）
  Widget _devicePop(HomeController controller, AppSettings settings) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return Positioned(
      top: MediaQuery.viewPaddingOf(context).top + 76,
      left: 14,
      right: 14,
      child: GlassSurface(
        borderRadius: BorderRadius.circular(24),
        padding: const EdgeInsets.all(8),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                child: Text(
                  '切换发送目标（长按头像也可打开）',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: dark ? Colors.white60 : const Color(0xFF475467),
                  ),
                ),
              ),
              _deviceRow(
                controller,
                device: null,
                selected: settings.targetDeviceId == null,
                onTap: () => _selectTargetDevice(null),
              ),
              for (final device in controller.devices)
                _deviceRow(
                  controller,
                  device: device,
                  selected: settings.targetDeviceId == device.deviceId,
                  onTap: () => _selectTargetDevice(device),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 三点菜单（原型 .menu：top:76、右14、宽208、圆角22、内边距6；
  /// 行高 padding 11/12、图标19、字15、圆角14）
  Widget _mainMenu(HomeController controller) {
    final List<(IconData, String, String)> items = [
      (Icons.devices_outlined, '设备管理', 'devices'),
      (Icons.folder_outlined, '文件管理', 'files'),
      (Icons.file_upload_outlined, '导出数据', 'export'),
      (Icons.palette_outlined, '设置', 'settings'),
    ];
    return Positioned(
      top: MediaQuery.viewPaddingOf(context).top + 76,
      right: 14,
      width: 208,
      child: GlassSurface(
        borderRadius: BorderRadius.circular(22),
        padding: const EdgeInsets.all(6),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in items)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _onMenuSelected(item.$3, controller),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    child: Row(
                      children: [
                        Icon(item.$1, size: 19),
                        const SizedBox(width: 10),
                        Text(item.$2, style: const TextStyle(fontSize: 15)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _onMenuSelected(
      String value, HomeController controller) async {
    setState(() => _menuOpen = false);
    switch (value) {
      case 'devices':
        await Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => const DeviceManagementScreen()),
        );
      case 'files':
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const FileManagementScreen()),
        );
      case 'export':
        await runExportFlow(context);
      case 'settings':
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const SettingsScreen()),
        );
    }
    if (mounted) await controller.reload();
  }

  /// @ 设备列表浮层（原型 .mentionpop：输入框上方、左右14、圆角22、内边距8）
  Widget _mentionPop(HomeController controller) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final String query = (_mentionQuery ?? '').toLowerCase();
    final List<Device> devices = controller.devices
        .where((d) =>
            query.isEmpty || d.deviceName.toLowerCase().contains(query))
        .toList();
    return Positioned(
      // 输入区高度（提示行+胶囊+边距）之上，键盘弹起时随 body 上移
      bottom: MediaQuery.viewPaddingOf(context).bottom + 92,
      left: 14,
      right: 14,
      child: GlassSurface(
        borderRadius: BorderRadius.circular(22),
        padding: const EdgeInsets.all(8),
        child: Material(
          type: MaterialType.transparency,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 7, 10, 3),
                    child: Text(
                      '选择要 @ 的设备',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color:
                            dark ? Colors.white60 : const Color(0xFF475467),
                      ),
                    ),
                  ),
                  if (devices.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                      child: Text(
                        '没有匹配的设备',
                        style: TextStyle(
                          fontSize: 13,
                          color:
                              dark ? Colors.white60 : const Color(0xFF475467),
                        ),
                      ),
                    ),
                  for (final device in devices)
                    _deviceRow(
                      controller,
                      device: device,
                      selected: device.deviceId == _mentionHighlightId ||
                          device.deviceId == _mentionDevice?.deviceId,
                      onTap: () => _selectMention(device),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 悬浮玻璃胶囊顶栏（原型 v3）：左头像、Breeze+小箭头、
  /// 绿色在线点+「发送到：…」副标题、搜索、圆圈扫描（原 App 图标）、三点菜单。
  /// 搜索态下胶囊内切换为搜索框（头像保留，其余图标隐藏）。
  Widget _topBar(
      HomeController controller, AppSettings settings, String initial) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color subColor = dark ? Colors.white60 : const Color(0xFF475467);
    final Widget avatar = GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SettingsScreen()),
      ),
      onLongPress: _switchTargetDevice,
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF111111), Color(0xFF444444)],
          ),
          borderRadius:
              BorderRadius.circular(settings.avatarCircle ? 21 : 13),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: 0.8),
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: Text(
          initial,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: GlassCard(
        glass: settings.themeMode.isGlass,
        radius: 26,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: _searchOpen
            ? Row(
                children: [
                  avatar,
                  const SizedBox(width: 9),
                  Icon(Icons.search_outlined, size: 19, color: subColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      autofocus: true,
                      onChanged: controller.setSearch,
                      style: TextStyle(
                        fontSize: 15,
                        color: dark ? Colors.white : const Color(0xFF101828),
                      ),
                      decoration: InputDecoration(
                        hintText: '搜索消息或文件名',
                        hintStyle: TextStyle(fontSize: 15, color: subColor),
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                  _topIconButton(
                    icon: Icons.close,
                    tooltip: '关闭搜索',
                    onPressed: () {
                      _searchController.clear();
                      controller.setSearch('');
                      setState(() => _searchOpen = false);
                    },
                  ),
                ],
              )
            : Row(
                children: [
                  avatar,
                  const SizedBox(width: 9),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _switchTargetDevice,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Breeze',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: dark
                                      ? Colors.white
                                      : const Color(0xFF101828),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.keyboard_arrow_down,
                                size: 16,
                                color: dark ? Colors.white38 : Colors.black38,
                              ),
                            ],
                          ),
                          const SizedBox(height: 1),
                          Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color(0xFF22C55E),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  '发送到：${_targetLabel(controller, settings)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      TextStyle(fontSize: 12, color: subColor),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  _topIconButton(
                    icon: Icons.search_outlined,
                    tooltip: '搜索',
                    onPressed: () => setState(() => _searchOpen = true),
                  ),
                  // 扫描图标换回原 App 的圆圈扫描式
                  _topIconButton(
                    icon: Icons.center_focus_weak,
                    tooltip: '扫一扫',
                    onPressed: _openScan,
                  ),
                  _topIconButton(
                    icon: Icons.more_vert,
                    tooltip: '更多',
                    onPressed: () => setState(() {
                      _menuOpen = !_menuOpen;
                      _devicePopOpen = false;
                      _mentionPopOpen = false;
                      _mentionPinned = false;
                    }),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _topIconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: 38,
      height: 38,
      child: IconButton(
        icon: Icon(icon, size: 21),
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        onPressed: onPressed,
      ),
    );
  }

  Widget _emptyState(HomeController controller) {
    final bool searching = controller.searchQuery.trim().isNotEmpty;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            searching ? Icons.search_off_outlined : Icons.chat_bubble_outline,
            size: 56,
            color: Colors.grey,
          ),
          const SizedBox(height: 12),
          Text(searching ? '没有找到相关消息' : '暂无消息，发一条试试吧',
              style: const TextStyle(color: Colors.grey)),
        ],
      ),
    );
  }

  Widget _messageRow(
    BuildContext context,
    HomeController controller,
    AppSettings settings,
    Message message,
  ) {
    final bool isSelf = message.senderDeviceId == controller.selfDeviceId;
    final Device? sender = controller.deviceById(message.senderDeviceId);
    final Widget bubble = MessageBubble(
      message: message,
      isSelf: isSelf,
      deviceName: controller.deviceNameOf(message.senderDeviceId),
      targetName: message.targetDeviceId == null
          ? null
          : controller.deviceNameOf(message.targetDeviceId!),
      avatarCircle: settings.avatarCircle,
      file: message.isFile ? controller.fileCache[message.content] : null,
      multiMode: _multiMode,
      selected: _selected.contains(message.id),
      onTap: _multiMode
          ? () => setState(() {
                if (_selected.contains(message.id)) {
                  _selected.remove(message.id);
                  if (_selected.isEmpty) _multiModeFlag = false;
                } else {
                  _selected.add(message.id);
                }
              })
          : null,
      onLongPressStart: _multiMode
          ? null
          : (details) =>
              _showActionMenu(message, controller, details.globalPosition),
      onAvatarDoubleTap: () async {
        if (sender == null) return;
        await settings.setTargetDevice(sender.deviceId);
        if (!mounted) return;
        setState(() => _mentionDevice = null);
        Toast.info(context, '发送到：${sender.deviceName}');
      },
      // 长按消息头像：在输入框上方浮出 @ 设备列表并高亮该设备，点选后成标签
      onAvatarLongPress: () {
        if (sender == null) return;
        setState(() {
          final bool reopen = !(_mentionPinned &&
              _mentionHighlightId == sender.deviceId);
          _mentionPopOpen = reopen;
          _mentionPinned = reopen;
          _mentionHighlightId = reopen ? sender.deviceId : null;
          _devicePopOpen = false;
          _menuOpen = false;
        });
        _inputFocus.requestFocus();
      },
    );

    if (_multiMode) return bubble;

    // 滑动：右滑（向右）蓝色二维码，左滑红色删除，全高实心色块
    return Dismissible(
      key: ValueKey('msg_${message.id}'),
      direction: DismissDirection.horizontal,
      background: Container(
        color: const Color(0xFF2F7DE1),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 20),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.qr_code_2, color: Colors.white),
            SizedBox(width: 8),
            Text('二维码', style: TextStyle(color: Colors.white)),
          ],
        ),
      ),
      secondaryBackground: Container(
        color: const Color(0xFFE53935),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('删除', style: TextStyle(color: Colors.white)),
            SizedBox(width: 8),
            Icon(Icons.delete_outline, color: Colors.white),
          ],
        ),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          _openQr(message, controller);
        } else if (direction == DismissDirection.endToStart) {
          await _deleteWithUndo(message);
        }
        return false; // 不真正移除，由数据层控制列表
      },
      child: bubble,
    );
  }

  Widget _multiBar(HomeController controller) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            TextButton(
              onPressed: () => setState(() {
                _selected.clear();
                _multiModeFlag = false;
              }),
              child: const Text('取消'),
            ),
            Expanded(child: Text('已选 ${_selected.length} 条')),
            IconButton(
              icon: const Icon(Icons.forward_outlined),
              tooltip: '转发',
              onPressed:
                  _selected.isEmpty ? null : () => _forward(_selected.toList()),
            ),
            IconButton(
              icon: const Icon(Icons.share_outlined),
              tooltip: '分享文本',
              onPressed: _selected.isEmpty
                  ? null
                  : () async {
                      final texts = controller.allMessages
                          .where((m) => _selected.contains(m.id) && m.isText)
                          .map((m) => m.content)
                          .join('\n');
                      if (texts.isEmpty) {
                        Toast.warning(context, '所选消息无文本可分享');
                        return;
                      }
                      await showShareSheet(context,
                          title: '分享文本', text: texts);
                    },
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              tooltip: '删除',
              onPressed: _selected.isEmpty
                  ? null
                  : () async {
                      final int count = _selected.length;
                      final bool ok = await showConfirmDialog(
                        context,
                        title: '删除消息',
                        content: '确定删除选中的 $count 条消息吗？',
                        confirmText: '删除',
                      );
                      if (!ok || !mounted) return;
                      final snapshots = await controller
                          .deleteMessages(_selected.toList());
                      if (!mounted) return;
                      setState(() {
                        _selected.clear();
                        _multiModeFlag = false;
                      });
                      Toast.show(
                        context,
                        '已删除 $count 条消息',
                        type: ToastType.info,
                        icon: Icons.delete_outline,
                        duration: const Duration(seconds: 4),
                        actionLabel: '撤销',
                        onAction: () =>
                            controller.restoreMessages(snapshots),
                      );
                    },
            ),
          ],
        ),
      ),
    );
  }

  /// 输入框内 @ 标签（原型 .mentiontag）：设备头像 + @名称 + ✕ 取消，
  /// 蓝色半透明底/边框，胶囊内不占整行
  Widget _mentionTag(AppSettings settings) {
    final Device device = _mentionDevice!;
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
      decoration: BoxDecoration(
        color: const Color(0xFF3B82F6).withValues(alpha: 0.16),
        border:
            Border.all(color: const Color(0xFF3B82F6).withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: _deviceColor(device),
              borderRadius:
                  BorderRadius.circular(settings.avatarCircle ? 11 : 7),
            ),
            child: Icon(_deviceIcon(device), color: Colors.white, size: 13),
          ),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 110),
            child: Text(
              '@${device.deviceName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: dark ? Colors.white : const Color(0xFF101828),
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() => _mentionDevice = null);
              _inputFocus.requestFocus();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Icon(Icons.close,
                  size: 14,
                  color: dark ? Colors.white60 : const Color(0xFF475467)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _inputArea(HomeController controller, AppSettings settings) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final int lineCount = '\n'.allMatches(_inputController.text).length + 1;
    final bool showExpand =
        lineCount > 3 || _inputController.text.length > 140;

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 发送目标小字提示（原型 .target），@ 时标注定向；不再有底部整行标签
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _mentionDevice != null
                    ? '发送到：${_mentionDevice!.deviceName}（@ 定向）'
                    : '发送到：${_targetLabel(controller, settings)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: dark ? Colors.white60 : const Color(0xFF475467),
                ),
              ),
            ),
          ),
          if (_recording)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  const Icon(Icons.fiber_manual_record,
                      color: Colors.red, size: 14),
                  const SizedBox(width: 8),
                  Text('录音中 ${_recordSeconds}s，点麦克风发送'),
                  const Spacer(),
                  TextButton(
                      onPressed: _cancelRecord, child: const Text('取消')),
                ],
              ),
            ),
          // 输入胶囊：加号 / 语音 / 发送收进胶囊内部（Muse 式）
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: GlassCard(
              glass: settings.themeMode.isGlass,
              radius: 30,
              padding: const EdgeInsets.all(7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SizedBox(
                    width: 38,
                    height: 40,
                    child: IconButton(
                      icon: const Icon(Icons.add, size: 24),
                      tooltip: '附件',
                      padding: EdgeInsets.zero,
                      onPressed: _openAttachmentSheet,
                    ),
                  ),
                  if (_mentionDevice != null) ...[
                    _mentionTag(settings),
                    const SizedBox(width: 2),
                  ],
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      focusNode: _inputFocus,
                      minLines: 1,
                      maxLines: 4,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.35,
                        color:
                            dark ? Colors.white : const Color(0xFF101828),
                      ),
                      decoration: InputDecoration(
                        hintText: '随手记点什么…（输入 @ 定向设备）',
                        hintStyle: TextStyle(
                          fontSize: 15,
                          color: dark
                              ? Colors.white60
                              : const Color(0xFF5B6472),
                        ),
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        contentPadding:
                            const EdgeInsets.fromLTRB(4, 10, 4, 10),
                      ),
                    ),
                  ),
                  if (showExpand)
                    SizedBox(
                      width: 34,
                      height: 40,
                      child: IconButton(
                        icon: const Icon(Icons.open_in_full, size: 18),
                        tooltip: '全屏输入',
                        padding: EdgeInsets.zero,
                        onPressed: _expandInput,
                      ),
                    ),
                  SizedBox(
                    width: 38,
                    height: 40,
                    child: IconButton(
                      icon: Icon(
                        _recording
                            ? Icons.stop_circle_outlined
                            : Icons.mic_outlined,
                        size: 22,
                        color: _recording ? Colors.red : null,
                      ),
                      tooltip: _recording ? '停止并发送语音' : '语音',
                      padding: EdgeInsets.zero,
                      onPressed: _toggleRecord,
                    ),
                  ),
                  GestureDetector(
                    onTap: _sendText,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dark ? Colors.white : Colors.black,
                      ),
                      child: Icon(
                        Icons.arrow_upward,
                        color: dark ? Colors.black : Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
