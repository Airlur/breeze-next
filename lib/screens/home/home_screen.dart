import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import '../../config/theme.dart';
import '../../models/device.dart';
import '../../models/file.dart';
import '../../models/message.dart';
import '../../services/local/app_settings.dart';
import '../../services/local/data_service.dart';
import '../../utils/shortcut_handler.dart';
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
  bool _attachOpen = false;
  bool _recording = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;
  String? _recordPath;
  bool _mentionSheetOpen = false;

  /// @ 选择的临时目标（优先于顶栏当前目标），发送后保留可取消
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

  void _onInputChanged() {
    final String text = _inputController.text;
    // 输入 @ 弹出设备列表
    if (text.endsWith('@') && !_mentionSheetOpen) {
      _mentionSheetOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final Device? device = await _pickDevice(title: '选择要 @ 的设备');
        _mentionSheetOpen = false;
        if (!mounted) return;
        if (device != null) {
          // 去掉末尾的 @，改为标签
          final String current = _inputController.text;
          if (current.endsWith('@')) {
            _inputController.text = current.substring(0, current.length - 1);
            _inputController.selection = TextSelection.collapsed(
                offset: _inputController.text.length);
          }
          setState(() => _mentionDevice = device);
          _inputFocus.requestFocus();
        }
      });
    }
    setState(() {});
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

  Future<Device?> _pickDevice({required String title, bool allowAll = false}) async {
    final controller = context.read<HomeController>();
    final settings = context.read<AppSettings>();
    return showModalBottomSheet<Device>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            if (allowAll)
              ListTile(
                leading: const Icon(Icons.devices_outlined),
                title: const Text('全部设备'),
                trailing: settings.targetDeviceId == null
                    ? const Icon(Icons.check)
                    : null,
                onTap: () async {
                  await settings.setTargetDevice(null);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
            for (final device in controller.devices)
              ListTile(
                leading: Stack(
                  children: [
                    const Icon(Icons.phone_android_outlined, size: 28),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: device.isOnline ? Colors.green : Colors.grey,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                      ),
                    ),
                  ],
                ),
                title: Text(device.deviceId == controller.selfDeviceId
                    ? '${device.deviceName}（本机）'
                    : device.deviceName),
                subtitle: Text(device.isOnline ? '在线（模拟）' : '离线（模拟）'),
                trailing: settings.targetDeviceId == device.deviceId
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(ctx, device),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _switchTargetDevice() async {
    final settings = context.read<AppSettings>();
    final Device? device =
        await _pickDevice(title: '切换发送目标', allowAll: true);
    if (!mounted || device == null) return;
    await settings.setTargetDevice(device.deviceId);
    if (!mounted) return;
    setState(() => _mentionDevice = null);
    Toast.info(context, '发送到：${device.deviceName}');
  }

  // ---------- 发送 ----------
  Future<void> _sendText() async {
    final String text = _inputController.text.trim();
    if (text.isEmpty) return;
    final String? target = _effectiveTargetId;
    _inputController.clear();
    setState(() => _attachOpen = false);
    await context
        .read<HomeController>()
        .sendTextMessage(text, targetDeviceId: target);
  }

  Future<void> _pickAttachment(String kind) async {
    setState(() => _attachOpen = false);
    final controller = context.read<HomeController>();
    final String? target = _effectiveTargetId;
    try {
      String? path;
      if (kind == 'image') {
        final XFile? f =
            await ImagePicker().pickImage(source: ImageSource.gallery);
        path = f?.path;
      } else if (kind == 'video') {
        final XFile? f =
            await ImagePicker().pickVideo(source: ImageSource.gallery);
        path = f?.path;
      } else if (kind == 'audio') {
        final FilePickerResult? r = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['mp3', 'm4a', 'aac', 'wav', 'ogg', 'flac'],
        );
        path = r?.files.first.path;
      } else {
        final FilePickerResult? r =
            await FilePicker.platform.pickFiles(type: FileType.any);
        path = r?.files.first.path;
      }
      if (path == null || !mounted) return;
      await controller.sendFileMessage(path, targetDeviceId: target);
      if (mounted) Toast.success(context, '文件已发送（本地）');
    } catch (e) {
      if (mounted) Toast.error(context, '选择文件失败：$e');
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
    if (mounted) Toast.success(context, '语音已发送（本地）');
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
      builder: (ctx) => AlertDialog(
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

  /// 长按浮动图标菜单
  Future<void> _showActionMenu(Message message, HomeController controller) async {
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

    final String? action = await showDialog<String>(
      context: context,
      barrierColor: Colors.black26,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            runSpacing: 8,
            children: [
              for (final item in items)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.pop(ctx, item.$3),
                  child: SizedBox(
                    width: 72,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: item.$3 == 'delete'
                                ? Colors.red.withValues(alpha: 0.10)
                                : Colors.black.withValues(alpha: 0.05),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(item.$1,
                              color: item.$3 == 'delete' ? Colors.red : null),
                        ),
                        const SizedBox(height: 6),
                        Text(item.$2, style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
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
      body: SafeArea(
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
                  SizedBox(
                    width: 38,
                    height: 38,
                    child: PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert, size: 21),
                      tooltip: '更多',
                      padding: EdgeInsets.zero,
                      onSelected: (value) async {
                        switch (value) {
                          case 'devices':
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      const DeviceManagementScreen()),
                            );
                          case 'files':
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      const FileManagementScreen()),
                            );
                          case 'export':
                            try {
                              await DataService().exportJson();
                              if (context.mounted) {
                                Toast.success(context, '导出完成');
                              }
                            } catch (e) {
                              if (context.mounted) {
                                Toast.error(context, '导出失败：$e');
                              }
                            }
                          case 'settings':
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const SettingsScreen()),
                            );
                        }
                        if (mounted) await controller.reload();
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'devices',
                          child: ListTile(
                            leading: Icon(Icons.devices_outlined),
                            title: Text('设备管理'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'files',
                          child: ListTile(
                            leading: Icon(Icons.folder_outlined),
                            title: Text('文件管理'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'export',
                          child: ListTile(
                            leading: Icon(Icons.upload_file_outlined),
                            title: Text('导出数据'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'settings',
                          child: ListTile(
                            leading: Icon(Icons.settings_outlined),
                            title: Text('设置'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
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
      onLongPress: _multiMode
          ? null
          : () => _showActionMenu(message, controller),
      onAvatarDoubleTap: () async {
        if (sender == null) return;
        await settings.setTargetDevice(sender.deviceId);
        if (!mounted) return;
        setState(() => _mentionDevice = null);
        Toast.info(context, '发送到：${sender.deviceName}');
      },
      onAvatarLongPress: () {
        if (sender == null) return;
        setState(() => _mentionDevice = sender);
        Toast.info(context, '@ ${sender.deviceName}');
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
                      await SharePlus.instance
                          .share(ShareParams(text: texts));
                    },
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              tooltip: '删除',
              onPressed: _selected.isEmpty
                  ? null
                  : () async {
                      final int count = _selected.length;
                      await controller.deleteMessages(_selected.toList());
                      if (!mounted) return;
                      setState(() {
                        _selected.clear();
                        _multiModeFlag = false;
                      });
                      Toast.success(context, '已删除 $count 条消息');
                    },
            ),
          ],
        ),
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
          if (_attachOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _attachItem(Icons.image_outlined, '图片', 'image'),
                  _attachItem(Icons.insert_drive_file_outlined, '文件', 'file'),
                  _attachItem(Icons.movie_outlined, '视频', 'video'),
                  _attachItem(Icons.audiotrack_outlined, '音频', 'audio'),
                ],
              ),
            ),
          if (_mentionDevice != null || settings.targetDeviceId != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Chip(
                    avatar: const Icon(Icons.alternate_email, size: 16),
                    label: Text('发送到：${_targetLabel(controller, settings)}'),
                    deleteIcon: const Icon(Icons.close, size: 16),
                    onDeleted: () async {
                      if (_mentionDevice != null) {
                        setState(() => _mentionDevice = null);
                      } else {
                        await settings.setTargetDevice(null);
                      }
                    },
                    visualDensity: VisualDensity.compact,
                  ),
                ],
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
                      icon: Icon(
                        _attachOpen ? Icons.close : Icons.add,
                        size: 24,
                      ),
                      tooltip: '附件',
                      padding: EdgeInsets.zero,
                      onPressed: () =>
                          setState(() => _attachOpen = !_attachOpen),
                    ),
                  ),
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
                        hintText: '输入消息…',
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

  Widget _attachItem(IconData icon, String label, String kind) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _pickAttachment(kind),
      child: SizedBox(
        width: 72,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, size: 26),
            ),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
