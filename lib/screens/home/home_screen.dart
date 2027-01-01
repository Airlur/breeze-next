import 'dart:async';
import '../../config/app_route.dart';
import '../../platform/io_shim.dart';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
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
import 'package:breeze/widgets/common/device_avatar.dart';
import '../../widgets/common/confirm_dialog.dart';
import '../../widgets/common/export_flow.dart';
import '../../widgets/common/press_scale.dart';
import '../../widgets/common/share_sheet.dart';
import '../../widgets/common/toast.dart';
import '../../widgets/messages/image_viewer_screen.dart';
import '../../widgets/messages/message_bubble.dart';
import '../qr_scan/qr_screen.dart';
import '../qr_scan/scan_screen.dart';
import '../settings/device_management_screen.dart';
import '../settings/file_management_screen.dart';
import '../settings/settings_screen.dart';
import 'home_controller.dart';
import 'voice_transcribe_screen.dart';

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
  // 录音（块5 Muse 式）：点麦克风进录音状态（波形+计时，可取消/停止发送）；
  // 长按麦克风或长按空输入框为按住说话，松开发送、左滑取消、右滑转文字。
  bool _recording = false;
  bool _holdRecording = false;
  bool _holdActive = false;
  bool _holdCancelArmed = false;
  bool _holdTranscribeArmed = false;
  // 按住说话手指的全局坐标：取消/转文字按手指是否进入底部弧区判断，
  // 不再用横向位移阈值；_holdOrigin 为长按起点，气泡跟手用相对位移
  Offset? _holdFinger;
  Offset? _holdOrigin;
  double get _holdDx => (_holdFinger != null && _holdOrigin != null)
      ? _holdFinger!.dx - _holdOrigin!.dx
      : 0;
  // 停止录音后的待发送语音（不假装转文字，确认后再发送）
  bool _recordPending = false;
  String? _pendingRecordPath;
  int _pendingRecordSeconds = 0;
  // 双击头像进入的设备视图过滤（仅本页状态，不改 controller）
  Device? _deviceFilter;
  // 每条气泡的 GlobalKey：长按菜单按气泡 RenderBox 对齐，不用手指位置
  final Map<String, GlobalKey> _bubbleKeys = {};
  int _recordSeconds = 0;
  Timer? _recordTimer;
  DateTime? _recordStartedAt;
  String? _recordPath;
  StreamSubscription<Amplitude>? _ampSub;
  List<double> _waveLevels = List<double>.filled(17, 0.05);

  /// @ 设备列表浮层是否打开（输入框上方，原型 .mentionpop）
  bool _mentionPopOpen = false;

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
    _ampSub?.cancel();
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
    _mentionPopOpen = _mentionQuery != null;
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
    });
    _focusInput();
  }

  /// 可靠获焦并弹出系统键盘：发送后用户主动关掉输入法时焦点往往还在，
  /// 此时 requestFocus() 是空操作、键盘不会再弹，必须显式通知系统显示；
  /// 未获焦时先 requestFocus，再在下一帧补发显示（等输入连接建好）。
  void _focusInput() {
    if (_inputFocus.hasFocus) {
      // 焦点还在、只是键盘被主动关掉：直接通知系统重新显示
      SystemChannels.textInput.invokeMethod('TextInput.show');
      return;
    }
    _inputFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _inputFocus.hasFocus) {
        SystemChannels.textInput.invokeMethod('TextInput.show');
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  String? get _effectiveTargetId =>
      _mentionDevice?.deviceId ?? context.read<AppSettings>().targetDeviceId;

  String _targetLabel(HomeController controller, AppSettings settings) {
    if (_mentionDevice != null) return '@ ${_mentionDevice!.deviceName}';
    final Device? d = controller.deviceById(settings.targetDeviceId);
    return d?.deviceName ?? '全部设备';
  }

  /// 选字菜单中文化：剪切/复制/粘贴/全选（保留系统按钮的可用性与动作）
  Widget _chineseContextMenu(
      BuildContext context, EditableTextState editableTextState) {
    const Map<ContextMenuButtonType, String> labels = {
      ContextMenuButtonType.cut: '剪切',
      ContextMenuButtonType.copy: '复制',
      ContextMenuButtonType.paste: '粘贴',
      ContextMenuButtonType.selectAll: '全选',
      ContextMenuButtonType.delete: '删除',
      ContextMenuButtonType.lookUp: '查询',
      ContextMenuButtonType.searchWeb: '搜索',
      ContextMenuButtonType.share: '分享',
      ContextMenuButtonType.liveTextInput: '实况文本',
    };
    final List<ContextMenuButtonItem> items =
        editableTextState.contextMenuButtonItems
            .where((item) => labels.containsKey(item.type))
            .map((item) => ContextMenuButtonItem(
                  onPressed: item.onPressed,
                  type: item.type,
                  label: labels[item.type],
                ))
            .toList();
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: editableTextState.contextMenuAnchors,
      buttonItems: items,
    );
  }

  /// 关闭搜索框：有搜索词时保留过滤，顶栏留可清除 chip；无词直接关闭
  void _closeSearch(HomeController controller) {
    if (_searchController.text.trim().isEmpty) {
      _searchController.clear();
      controller.setSearch('');
    }
    setState(() => _searchOpen = false);
    _inputFocus.unfocus();
  }

  void _clearSearchFilter(HomeController controller) {
    _searchController.clear();
    controller.setSearch('');
    setState(() => _searchOpen = false);
  }

  // ---------- 顶栏动作 ----------
  Future<void> _openScan() async {
    final dynamic result = await Navigator.push(
      context,
      AppPageRoute(builder: (_) => const ScanScreen()),
    );
    if (!mounted) return;
    if (result is String && result.isNotEmpty) {
      await context.read<HomeController>().handleScanResult(result, context);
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
              if (device != null)
                DeviceAvatar(
                    device: device,
                    size: 40,
                    circle: context.read<AppSettings>().avatarCircle)
              else
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFF3B82F6),
                    borderRadius: BorderRadius.circular(
                        context.read<AppSettings>().avatarCircle ? 20 : 13),
                  ),
                  child: const Icon(Icons.devices_outlined,
                      color: Colors.white, size: 21),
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
                                : (device.isOnline ? '在线' : '离线'),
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
                const Icon(Icons.check, color: Color(0xFF3B82F6), size: 20),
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
      _devicePopOpen = false;
      _menuOpen = false;
    });
    _inputFocus.unfocus();
    final List<PickedAttachment>? picked = await showAttachmentSheet(context);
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

  // ---------- 录音（块5） ----------
  /// 点麦克风：进录音状态 / 录音中点发送按钮结束（见输入胶囊）
  Future<void> _toggleRecord() async {
    if (_recordPending) {
      await _sendPendingRecord();
      return;
    }
    if (_recording) {
      await _stopAndSendRecord();
      return;
    }
    await _startRecord(hold: false);
  }

  /// 点停止：结束录音进入待发送（保留波形/时长，不假装转文字）
  Future<void> _stopRecordPending() async {
    if (!_recording) return;
    final int seconds = _recordStartedAt == null
        ? _recordSeconds
        : DateTime.now().difference(_recordStartedAt!).inSeconds;
    final String? path = await _recorder.stop();
    _teardownRecordUi();
    if (!mounted) return;
    final String? pendingPath = path ?? _recordPath;
    if (pendingPath == null || !File(pendingPath).existsSync()) {
      Toast.warning(context, '录音文件不存在');
      return;
    }
    if (seconds < 1) {
      Toast.warning(context, '录音太短');
      try {
        await File(pendingPath).delete();
      } catch (_) {}
      return;
    }
    setState(() {
      _recordPending = true;
      _pendingRecordPath = pendingPath;
      _pendingRecordSeconds = seconds;
    });
  }

  Future<void> _sendPendingRecord() async {
    final String? path = _pendingRecordPath;
    final int seconds = _pendingRecordSeconds;
    if (path == null || !File(path).existsSync()) {
      setState(() {
        _recordPending = false;
        _pendingRecordPath = null;
      });
      Toast.warning(context, '录音文件不存在');
      return;
    }
    setState(() {
      _recordPending = false;
      _pendingRecordPath = null;
    });
    await context.read<HomeController>().sendFileMessage(
          path,
          targetDeviceId: _effectiveTargetId,
          type: 'voice',
          displayName: '语音_${DateTime.now().millisecondsSinceEpoch}.m4a',
          durationSeconds: seconds,
        );
    if (!mounted) return;
    if (_mentionDevice != null) setState(() => _mentionDevice = null);
    Toast.success(context, '语音已发送（本地）');
  }

  Future<void> _cancelPendingRecord() async {
    final String? path = _pendingRecordPath;
    setState(() {
      _recordPending = false;
      _pendingRecordPath = null;
      _pendingRecordSeconds = 0;
    });
    if (path != null) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
    if (mounted) Toast.info(context, '录音已取消');
  }

  Future<void> _startRecord({required bool hold}) async {
    if (_recording) return;
    if (kIsWeb) {
      // record 的路径式录音在 Web 不可用，预览降级提示
      Toast.warning(context, 'Web 预览暂不支持录音');
      if (mounted) setState(() => _holdActive = false);
      return;
    }
    final PermissionStatus status = await Permission.microphone.request();
    if (!mounted) return;
    if (!status.isGranted) {
      Toast.warning(context, '需要麦克风权限才能录音');
      if (mounted) setState(() => _holdActive = false);
      return;
    }
    try {
      if (!await _recorder.hasPermission()) {
        if (mounted) Toast.warning(context, '需要麦克风权限才能录音');
        if (mounted) setState(() => _holdActive = false);
        return;
      }
      _recordPath =
          '${await appDocumentsPath()}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: _recordPath!,
      );
      if (!mounted) return;
      _inputFocus.unfocus();
      setState(() {
        _recording = true;
        _holdRecording = hold;
        if (!hold) {
          _holdCancelArmed = false;
          _holdTranscribeArmed = false;
          _holdFinger = null;
          _holdOrigin = null;
        }
        _recordSeconds = 0;
        _recordStartedAt = DateTime.now();
        _waveLevels = List<double>.filled(17, 0.05);
      });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (!mounted || _recordStartedAt == null) return;
        final int sec = DateTime.now().difference(_recordStartedAt!).inSeconds;
        if (sec != _recordSeconds) setState(() => _recordSeconds = sec);
      });
      // 真实振幅驱动波形（dBFS 约 -60~0）：先归一化再平方，
      // 静音时接近最低、说话时明显起伏，避免静音也满高
      _ampSub?.cancel();
      _ampSub = _recorder
          .onAmplitudeChanged(const Duration(milliseconds: 120))
          .listen((amp) {
        if (!mounted) return;
        final double raw =
            ((amp.current + 60) / 55).clamp(0.0, 1.0).toDouble();
        final double level = 0.04 + 0.96 * raw * raw;
        setState(() {
          _waveLevels = [..._waveLevels.skip(1), level];
        });
      });
      // 按住说话时手指已松开（权限弹窗等拖慢启动）：立即按松手意图收尾
      if (hold && !_holdActive) {
        if (_holdCancelArmed) {
          await _cancelRecord();
        } else if (_holdTranscribeArmed) {
          await _finishHoldTranscribe();
        } else {
          await _stopAndSendRecord();
        }
      }
    } catch (e) {
      _holdActive = false;
      if (mounted) Toast.error(context, '录音启动失败：$e');
    }
  }

  void _teardownRecordUi() {
    _recordTimer?.cancel();
    _ampSub?.cancel();
    _ampSub = null;
    if (mounted) {
      setState(() {
        _recording = false;
        _holdRecording = false;
        _holdCancelArmed = false;
        _holdTranscribeArmed = false;
        _holdFinger = null;
        _holdOrigin = null;
      });
    }
  }

  Future<void> _stopAndSendRecord() async {
    if (!_recording) return;
    final int seconds = _recordStartedAt == null
        ? _recordSeconds
        : DateTime.now().difference(_recordStartedAt!).inSeconds;
    final String? path = await _recorder.stop();
    _teardownRecordUi();
    if (!mounted) return;
    final String? sendPath = path ?? _recordPath;
    if (sendPath == null || !File(sendPath).existsSync()) {
      Toast.warning(context, '录音文件不存在');
      return;
    }
    if (seconds < 1) {
      Toast.warning(context, '录音太短');
      try {
        await File(sendPath).delete();
      } catch (_) {}
      return;
    }
    await context.read<HomeController>().sendFileMessage(
          sendPath,
          targetDeviceId: _effectiveTargetId,
          type: 'voice',
          displayName: '语音_${DateTime.now().millisecondsSinceEpoch}.m4a',
          durationSeconds: seconds,
        );
    if (!mounted) return;
    if (_mentionDevice != null) setState(() => _mentionDevice = null);
    Toast.success(context, '语音已发送（本地）');
  }

  Future<void> _cancelRecord() async {
    if (!_recording) return;
    final String? path = await _recorder.stop();
    _teardownRecordUi();
    final String? deletePath = path ?? _recordPath;
    if (deletePath != null) {
      try {
        await File(deletePath).delete();
      } catch (_) {}
    }
    if (mounted) Toast.info(context, '录音已取消');
  }

  // 按住说话（微信结构浮层、蓝色气泡）：长按空输入框/长按麦克风触发，
  // 按下即收键盘并全屏暗化，松手发语音、左滑取消（气泡变红缩小）、
  // 右滑转文字（气泡展开宽条，松手进编辑页）。
  // 点按麦克风仍是 Muse 式录音条，不受影响。
  /// 收键盘：先失焦再通知系统隐藏输入法，避免长按时键盘残留/选字弹窗
  void _dismissKeyboard() {
    _inputFocus.unfocus();
    SystemChannels.textInput.invokeMethod('TextInput.hide');
  }

  void _holdStart(Offset globalPosition) {
    if (_recording || _recordPending) return;
    HapticFeedback.mediumImpact();
    _dismissKeyboard(); // 长按开始先收键盘，再进按住说话
    setState(() {
      _holdActive = true;
      _holdCancelArmed = false;
      _holdTranscribeArmed = false;
      _holdFinger = globalPosition;
      _holdOrigin = globalPosition;
      _mentionPopOpen = false;
      _devicePopOpen = false;
      _menuOpen = false;
    });
    _startRecord(hold: true);
  }

  /// QQ/v9 原型几何：同圆心环带。圆心在屏下方，左右弧区为同一圆环
  /// 两段，厚度一致、内端圆头、外端伸出屏幕；底部浅蓝弧线与弧带
  /// 下边同圆心同曲率。绘制与手指命中共用 _holdZonePath。
  _HoldGeometry _holdGeometry(Size screen) => _HoldGeometry(screen);

  Path _holdZonePath(_HoldGeometry geo,
      {required bool isLeft, bool armed = false}) {
    final Path path = geo.zonePath(isLeft: isLeft);
    if (!armed) return path;
    final Offset pivot = geo.innerCenter(isLeft: isLeft);
    final Matrix4 m = Matrix4.identity()
      ..translateByDouble(pivot.dx, pivot.dy, 0, 1)
      ..scaleByDouble(1.07, 1.07, 1, 1)
      ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1);
    return path.transform(m.storage);
  }

  void _holdMove(Offset globalPosition) {
    if (!_holdActive) return;
    final Size screen = MediaQuery.sizeOf(context);
    final geo = _holdGeometry(screen);
    // 手指全局坐标进入哪块弧区就触发哪块，不用横向位移阈值
    final bool cancel = _holdZonePath(geo,
            isLeft: true, armed: _holdCancelArmed)
        .contains(globalPosition);
    final bool transcribe = !cancel &&
        _holdZonePath(geo, isLeft: false, armed: _holdTranscribeArmed)
            .contains(globalPosition);
    if (cancel != _holdCancelArmed || transcribe != _holdTranscribeArmed) {
      // 进入/退出取消、转文字区时震一下，和微信一样给明确反馈
      HapticFeedback.selectionClick();
    }
    if (mounted &&
        (cancel != _holdCancelArmed ||
            transcribe != _holdTranscribeArmed ||
            _holdFinger == null ||
            (globalPosition - _holdFinger!).distance > 2)) {
      setState(() {
        _holdFinger = globalPosition;
        _holdCancelArmed = cancel;
        _holdTranscribeArmed = transcribe;
      });
    }
  }

  void _holdEnd() {
    final bool wasActive = _holdActive;
    if (mounted) {
      setState(() {
        _holdActive = false;
        _holdFinger = null;
        _holdOrigin = null;
      });
    } else {
      _holdActive = false;
      _holdFinger = null;
      _holdOrigin = null;
    }
    if (!wasActive || !_recording) return;
    if (_holdCancelArmed) {
      _cancelRecord();
    } else if (_holdTranscribeArmed) {
      _finishHoldTranscribe();
    } else {
      _stopAndSendRecord();
    }
  }

  /// 右滑转文字松手：停录音保留原语音，进编辑页
  /// （发送原语音 / 手动输入后发送 / 删除 / 返回保留待发送）。
  Future<void> _finishHoldTranscribe() async {
    await _stopRecordPending();
    if (!mounted || !_recordPending || _pendingRecordPath == null) return;
    final VoiceTranscribeResult? result =
        await Navigator.push<VoiceTranscribeResult>(
      context,
      AppPageRoute(
        builder: (_) => VoiceTranscribeScreen(
          voicePath: _pendingRecordPath!,
          seconds: _pendingRecordSeconds,
          waveLevels: List<double>.of(_waveLevels),
        ),
      ),
    );
    if (!mounted || result == null) return; // 返回：语音保留待发送
    switch (result.action) {
      case VoiceTranscribeAction.sendVoice:
        await _sendPendingRecord();
      case VoiceTranscribeAction.delete:
        await _cancelPendingRecord();
      case VoiceTranscribeAction.sendText:
        // 发手动输入的文字，原语音文件随之删除，不假装是识别结果
        final String? path = _pendingRecordPath;
        final String? target = _effectiveTargetId;
        setState(() {
          _recordPending = false;
          _pendingRecordPath = null;
          _pendingRecordSeconds = 0;
        });
        if (path != null) {
          try {
            await File(path).delete();
          } catch (_) {}
        }
        if (!mounted) return;
        await context
            .read<HomeController>()
            .sendTextMessage(result.text, targetDeviceId: target);
        if (!mounted) return;
        if (_mentionDevice != null) setState(() => _mentionDevice = null);
        Toast.success(context, '已发送（本地）');
    }
  }

  // ---------- 消息动作 ----------
  Future<void> _deleteWithUndo(Message message) async {
    final controller = context.read<HomeController>();
    final DeletedSnapshot? snapshot =
        await controller.deleteMessage(message.id);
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
      content = f != null
          ? '文件：${f.filename}（${f.formattedSize}）'
          : message.toQrData();
    }
    Navigator.push(
      context,
      AppPageRoute(builder: (_) => QrScreen(content: content)),
    );
  }

  Future<void> _forward(List<String> ids) async {
    final Device? device = await _pickDevice(title: '转发到');
    if (!mounted) return;
    // 取消选择时不转发；选择设备后转发
    if (device == null) return;
    await context.read<HomeController>().forwardMessages(ids, device.deviceId);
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
          contextMenuBuilder: _chineseContextMenu,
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

  /// 长按浮动菜单：底边对齐气泡顶边（气泡 RenderBox 的 Rect，
  /// 不用手指位置，避免菜单压进气泡）；顶部不够时翻到气泡下方。
  Future<void> _showActionMenu(
      Message message, HomeController controller, Rect bubbleRect) async {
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
    // 网格：内宽 232、列间距 4，单格宽 74.7 / 高 58.3（宽高比 1.28）
    final int rows = (items.length / 3).ceil();
    final double menuH = 14 + rows * 58.3 + (rows - 1) * 4;
    final Size screen = MediaQuery.sizeOf(context);
    final double topInset = MediaQuery.viewPaddingOf(context).top;
    final double left = math.max(10,
        math.min(screen.width - menuW - 10, bubbleRect.center.dx - menuW / 2));
    // 菜单底边 = 气泡顶边 - 12（箭头+间隙），不压气泡
    double top = bubbleRect.top - menuH - 12;
    bool below = false;
    if (top < topInset + 86) {
      top = bubbleRect.bottom + 12;
      below = true;
    }
    final double arrowX =
        math.max(26, math.min(menuW - 26, bubbleRect.center.dx - left));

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
                                          ? Colors.white.withValues(alpha: 0.34)
                                          : Colors.white
                                              .withValues(alpha: 0.75)),
                              bottom: below
                                  ? BorderSide.none
                                  : BorderSide(
                                      color: dark
                                          ? Colors.white.withValues(alpha: 0.34)
                                          : Colors.white
                                              .withValues(alpha: 0.75)),
                              left: below
                                  ? BorderSide(
                                      color: dark
                                          ? Colors.white.withValues(alpha: 0.34)
                                          : Colors.white
                                              .withValues(alpha: 0.75))
                                  : BorderSide.none,
                              top: below
                                  ? BorderSide(
                                      color: dark
                                          ? Colors.white.withValues(alpha: 0.34)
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
          if (kIsWeb) {
            await showShareSheet(context, title: f.filename, filePath: f.url);
            return;
          }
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

  /// 超行展开（块5 恢复原版 breeze-src message_input 样式）：
  /// 底部上滑面板（顶部留状态栏+导航栏高）、顶部拖拽条、大输入区，
  /// 右侧栏顶部收起箭头（keyboard_arrow_down）、底部发送；
  /// 发送按钮与主输入胶囊一致（黑/白圆 + 上箭头），面板面走玻璃/实色主题。
  /// 编辑内容实时同步回主输入框，收起不丢字。
  Future<void> _expandInput() async {
    final textController = TextEditingController(text: _inputController.text);
    textController.selection =
        TextSelection.collapsed(offset: textController.text.length);
    bool canSend = textController.text.trim().isNotEmpty;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final bool dark = Theme.of(ctx).brightness == Brightness.dark;
        return Padding(
          padding: EdgeInsets.only(
            top: MediaQuery.of(ctx).padding.top + kToolbarHeight,
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: GlassSurface(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
            child: StatefulBuilder(
              builder: (ctx, setSheetState) {
                return Column(
                  children: [
                    // 顶部拖拽条（原版）
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: dark ? Colors.white24 : Colors.grey[300],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: textController,
                              contextMenuBuilder: _chineseContextMenu,
                              maxLines: null,
                              expands: true,
                              autofocus: true,
                              textAlignVertical: TextAlignVertical.top,
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.35,
                                color: dark
                                    ? Colors.white
                                    : const Color(0xFF101828),
                              ),
                              decoration: InputDecoration(
                                hintText: '输入消息…',
                                hintStyle: TextStyle(
                                  fontSize: 15,
                                  color: dark
                                      ? Colors.white60
                                      : const Color(0xFF5B6472),
                                ),
                                border: InputBorder.none,
                                filled: false,
                              ),
                              onChanged: (text) {
                                // 实时同步回主输入框（原版 onSyncBack）
                                _inputController.text = text;
                                _inputController.selection =
                                    TextSelection.collapsed(
                                        offset: text.length);
                                setSheetState(
                                    () => canSend = text.trim().isNotEmpty);
                              },
                            ),
                          ),
                          // 右侧按钮栏：顶部收起、底部发送（原版布局）
                          Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              IconButton(
                                icon: Icon(Icons.keyboard_arrow_down,
                                    color:
                                        dark ? Colors.white : Colors.black87),
                                tooltip: '收起',
                                iconSize: 28,
                                onPressed: () => Navigator.pop(ctx),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: PressScale(
                                  child: GestureDetector(
                                    onTap: canSend
                                        ? () async {
                                            Navigator.pop(ctx);
                                            await _sendText();
                                          }
                                        : null,
                                    child: Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: canSend
                                            ? (dark
                                                ? Colors.white
                                                : Colors.black)
                                            : (dark
                                                ? Colors.white24
                                                : Colors.black12),
                                      ),
                                      child: Icon(
                                        Icons.arrow_upward,
                                        color: canSend
                                            ? (dark
                                                ? Colors.black
                                                : Colors.white)
                                            : Colors.grey,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
    textController.dispose();
    if (mounted) _focusInput();
  }

  /// 返回键：先关浮层/搜索/多选/设备视图，都没有时退到后台保活
  /// （moveTaskToBack，不销毁 Activity，进程与状态保留）。
  static const MethodChannel _appChannel = MethodChannel('breeze/app');

  Future<void> _handleBack() async {
    if (_devicePopOpen || _menuOpen || _mentionPopOpen) {
      setState(() {
        _devicePopOpen = false;
        _menuOpen = false;
        _mentionPopOpen = false;
      });
      return;
    }
    if (_searchOpen) {
      _closeSearch(context.read<HomeController>());
      return;
    }
    if (_multiMode) {
      setState(() {
        _selected.clear();
        _multiModeFlag = false;
      });
      return;
    }
    if (_deviceFilter != null) {
      setState(() => _deviceFilter = null);
      return;
    }
    try {
      await _appChannel.invokeMethod<bool>('moveTaskToBack');
    } on MissingPluginException {
      // 非 Android 平台无此通道，忽略（不退出）
    } on PlatformException {
      // 原生侧失败时不退出，避免误杀进程
    }
  }

  // ---------- 构建 ----------
  @override
  Widget build(BuildContext context) {
    final controller = context.watch<HomeController>();
    final settings = context.watch<AppSettings>();
    // 设备视图过滤：该设备发出或定向给该设备的消息（本页状态）
    final List<Message> messages = _deviceFilter == null
        ? controller.messages
        : controller.messages
            .where((m) =>
                m.senderDeviceId == _deviceFilter!.deviceId ||
                m.targetDeviceId == _deviceFilter!.deviceId)
            .toList();
    final String initial = settings.account.isNotEmpty
        ? settings.account.substring(0, 1).toUpperCase()
        : 'B';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        body: Stack(
          children: [
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _topBar(controller, settings, initial),
                  Expanded(
                    // 点消息区空白关闭搜索（气泡自身有 onTap 抢占，
                    // 点气泡不会误关；有搜索词时保留过滤+chip）
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap:
                          _searchOpen ? () => _closeSearch(controller) : null,
                      child: controller.isLoading
                          ? const Center(child: CircularProgressIndicator())
                          : messages.isEmpty
                              ? _emptyState(controller)
                              : ListView.builder(
                                  reverse: true,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  itemCount: messages.length,
                                  itemBuilder: (context, index) {
                                    final Message message =
                                        messages[messages.length - 1 - index];
                                    return _messageRow(
                                        context, controller, settings, message);
                                  },
                                ),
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
            if (_holdActive) _holdVoiceOverlay(),
          ],
        ),
      ),
    );
  }

  /// QQ 结构按住说话浮层（v9 原型，用户已确认胶囊）：
  /// 下半白面板渐变淡入无硬边，中央蓝气泡+松手发送，
  /// 左右同圆心环带弧区（取消/转文字，黑体倾斜字贴弧带中心），
  /// 底部浅蓝弧线同曲率，无灰层。手指进弧区触发，滑入弹跳放大高亮。
  Widget _holdVoiceOverlay() {
    final Size screen = MediaQuery.sizeOf(context);
    final double w = screen.width;
    final double h = screen.height;
    final _HoldGeometry geo = _holdGeometry(screen);
    final String hint = _holdCancelArmed
        ? '松手 取消'
        : (_holdTranscribeArmed ? '松手 转文字' : '松手 发送');
    final Color bubbleColor =
        _holdCancelArmed ? const Color(0xFFE5484D) : const Color(0xFF1296DB);
    final double bubbleW = _holdCancelArmed
        ? w * 0.30
        : (_holdTranscribeArmed ? w * 0.92 : w * 0.44);
    final double bubbleH = _holdTranscribeArmed ? 108 : 76;
    final double maxShift =
        math.max(0, w / 2 - bubbleW / 2 - 12).toDouble();
    final double shift = (_holdDx * 0.8).clamp(-maxShift, maxShift).toDouble();
    final List<double> redLevels = [
      for (int i = 0; i < _waveLevels.length; i += 3) _waveLevels[i],
    ];
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // 白面板：上部渐变淡入，下半纯白，无硬边长方形
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white.withValues(alpha: 0),
                      Colors.white.withValues(alpha: 0.92),
                      Colors.white,
                    ],
                    stops: const [0.30, 0.46, 0.54],
                  ),
                ),
              ),
            ),
            // 环带弧区+底部弧线+倾斜字：滑入弹跳放大（easeOutBack）
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(
                    end: _holdCancelArmed || _holdTranscribeArmed
                        ? 1.07
                        : 1.0),
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutBack,
                builder: (context, scale, _) => CustomPaint(
                  painter: _HoldPanelPainter(
                    geometry: geo,
                    cancelArmed: _holdCancelArmed,
                    transcribeArmed: _holdTranscribeArmed,
                    armedScale: scale,
                  ),
                ),
              ),
            ),
            // 蓝气泡 + 提示，位于弧带上方居中，跟手横移
            Positioned(
              left: 0,
              right: 0,
              top: h * 0.455,
              child: Transform.translate(
                offset: Offset(shift, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutBack,
                      width: bubbleW,
                      height: bubbleH,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 14),
                      decoration: BoxDecoration(
                        color: bubbleColor,
                        borderRadius: BorderRadius.circular(bubbleH / 2),
                      ),
                      child: _holdTranscribeArmed
                          ? _holdTranscribeBubbleContent()
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _waveBars(
                                  width: bubbleW * 0.52,
                                  maxHeight: 30,
                                  color: Colors.white,
                                  levels: _holdCancelArmed
                                      ? redLevels
                                      : _waveLevels,
                                  barWidth: _holdCancelArmed ? 3.4 : 3,
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  '$_recordSeconds"',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: [
                                      FontFeature.tabularFigures()
                                    ],
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      hint,
                      style: const TextStyle(
                        color: Color(0xFF111111),
                        fontSize: 20,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 右滑展开宽条内容：占位说明（不假装识别结果）+ 右下小波形与秒数。
  Widget _holdTranscribeBubbleContent() {
    return Stack(
      children: [
        const Align(
          alignment: Alignment.topLeft,
          child: Text(
            '松手后编辑文字',
            style: TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _waveBars(
                width: 54,
                maxHeight: 16,
                color: Colors.white.withValues(alpha: 0.9),
                barWidth: 2.4,
              ),
              const SizedBox(width: 8),
              Text(
                '$_recordSeconds"',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 真波形条：默认约 17 条（红气泡传抽稀后的 levels），
  /// 高度由振幅电平驱动（静音接近最低）。
  Widget _waveBars({
    required double width,
    required double maxHeight,
    required Color color,
    double barWidth = 3,
    List<double>? levels,
  }) {
    return SizedBox(
      width: width,
      height: maxHeight,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (final double level in (levels ?? _waveLevels))
            AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              width: barWidth,
              height: 3 + level * (maxHeight - 3),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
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
      (Icons.settings_outlined, '设置', 'settings'),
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
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 11),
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

  Future<void> _onMenuSelected(String value, HomeController controller) async {
    setState(() => _menuOpen = false);
    switch (value) {
      case 'devices':
        await Navigator.push(
          context,
          AppPageRoute(builder: (_) => const DeviceManagementScreen()),
        );
      case 'files':
        await Navigator.push(
          context,
          AppPageRoute(builder: (_) => const FileManagementScreen()),
        );
      case 'export':
        await runExportFlow(context);
      case 'settings':
        await Navigator.push(
          context,
          AppPageRoute(builder: (_) => const SettingsScreen()),
        );
    }
    if (mounted) await controller.reload();
  }

  /// @ 设备列表浮层（原型 .mentionpop：输入框上方、左右14、圆角22、内边距8）
  Widget _mentionPop(HomeController controller) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final String query = (_mentionQuery ?? '').toLowerCase();
    final List<Device> devices = controller.devices
        .where(
            (d) => query.isEmpty || d.deviceName.toLowerCase().contains(query))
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
                        color: dark ? Colors.white60 : const Color(0xFF475467),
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
                      selected: device.deviceId == _mentionDevice?.deviceId,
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
    final Widget avatar = PressScale(
      child: GestureDetector(
        onTap: () => Navigator.push(
          context,
          AppPageRoute(builder: (_) => const SettingsScreen()),
        ),
        onLongPress: _switchTargetDevice,
        child: Hero(
          tag: accountAvatarHeroTag,
          child: Material(
            type: MaterialType.transparency,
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
                      contextMenuBuilder: _chineseContextMenu,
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
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                  _topIconButton(
                    icon: Icons.close,
                    tooltip: '关闭搜索',
                    // 有搜索词时保留过滤，顶栏留 chip 可清除
                    onPressed: () => _closeSearch(controller),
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
                            children: [
                              Flexible(
                                child: Text(
                                  _deviceFilter?.deviceName ?? 'Breeze',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: dark
                                        ? Colors.white
                                        : const Color(0xFF101828),
                                  ),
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
                                  _deviceFilter != null
                                      ? '设备视图 · 发送到：${_targetLabel(controller, settings)}'
                                      : '发送到：${_targetLabel(controller, settings)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      TextStyle(fontSize: 12, color: subColor),
                                ),
                              ),
                            ],
                          ),
                          if (!_searchOpen &&
                              _searchController.text.trim().isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: GestureDetector(
                                onTap: () => setState(() => _searchOpen = true),
                                child: Container(
                                  padding:
                                      const EdgeInsets.fromLTRB(8, 3, 4, 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF3B82F6)
                                        .withValues(alpha: 0.14),
                                    border: Border.all(
                                        color: const Color(0xFF3B82F6)
                                            .withValues(alpha: 0.35)),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.search_outlined,
                                          size: 13, color: Color(0xFF3B82F6)),
                                      const SizedBox(width: 4),
                                      ConstrainedBox(
                                        constraints:
                                            const BoxConstraints(maxWidth: 120),
                                        child: Text(
                                          _searchController.text.trim(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () =>
                                            _clearSearchFilter(controller),
                                        child: const Padding(
                                          padding: EdgeInsets.symmetric(
                                              horizontal: 3),
                                          child: Icon(Icons.close, size: 14),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (_deviceFilter != null)
                    TextButton(
                      onPressed: () => setState(() => _deviceFilter = null),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 36),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('返回全部', style: TextStyle(fontSize: 13)),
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
    return PressScale(
      child: SizedBox(
        width: 38,
        height: 38,
        child: IconButton(
          icon: Icon(icon, size: 21),
          tooltip: tooltip,
          padding: EdgeInsets.zero,
          onPressed: onPressed,
        ),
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
          Text(
              searching
                  ? '没有找到相关消息'
                  : (_deviceFilter != null ? '该设备暂无消息' : '暂无消息，发一条试试吧'),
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
    final GlobalKey bubbleKey =
        _bubbleKeys.putIfAbsent(message.id, () => GlobalKey());
    final Widget bubble = MessageBubble(
      bubbleKey: bubbleKey,
      device: sender,
      message: message,
      isSelf: isSelf,
      deviceName: controller.deviceNameOf(message.senderDeviceId),
      targetName: message.targetDeviceId == null
          ? null
          : controller.deviceNameOf(message.targetDeviceId!),
      avatarCircle: settings.avatarCircle,
      file: message.isFile ? controller.fileCache[message.content] : null,
      // 图片进 App 内查看页（块5）；查看页删除走消息删除+撤销 Toast
      onOpenImage: (msg, file) {
        Navigator.push(
          context,
          AppPageRoute(
            builder: (_) => ImageViewerScreen(
              file: file,
              onDelete: () => _deleteWithUndo(msg),
            ),
          ),
        );
      },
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
          : () {}, // 占位 onTap：点气泡不触发消息区空白关搜索
      onLongPressStart: _multiMode
          ? null
          : (details) {
              // 用气泡 RenderBox 对齐菜单，不用手指位置
              final RenderObject? ro =
                  bubbleKey.currentContext?.findRenderObject();
              if (ro is! RenderBox || !ro.hasSize) return;
              final Rect rect = ro.localToGlobal(Offset.zero) & ro.size;
              _showActionMenu(message, controller, rect);
            },
      // 双击头像：进入该设备视图过滤消息，顶栏显示设备名+返回全部
      onAvatarDoubleTap: () {
        if (sender == null) return;
        setState(() => _deviceFilter = sender);
      },
      // 长按消息头像：直接把该设备设为 @ 标签，不再弹设备列表
      onAvatarLongPress: () {
        if (sender == null) return;
        setState(() {
          _devicePopOpen = false;
          _menuOpen = false;
        });
        _selectMention(sender);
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
            PressScale(
              child: TextButton(
                onPressed: () => setState(() {
                  _selected.clear();
                  _multiModeFlag = false;
                }),
                child: const Text('取消'),
              ),
            ),
            Expanded(child: Text('已选 ${_selected.length} 条')),
            PressScale(
              child: IconButton(
                icon: const Icon(Icons.forward_outlined),
                tooltip: '转发',
                onPressed: _selected.isEmpty
                    ? null
                    : () => _forward(_selected.toList()),
              ),
            ),
            PressScale(
              child: IconButton(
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
            ),
            PressScale(
              child: IconButton(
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
                        final snapshots =
                            await controller.deleteMessages(_selected.toList());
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
                          onAction: () => controller.restoreMessages(snapshots),
                        );
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// @ 标签独立胶囊：位于输入框上方（不挤压输入区宽度），
  /// DeviceAvatar + @名称 + ✕ 取消
  Widget _mentionTag(AppSettings settings) {
    final Device device = _mentionDevice!;
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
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
          DeviceAvatar(device: device, size: 22, circle: settings.avatarCircle),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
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
              _focusInput();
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
    // 超行判断恢复原版：视觉行数 >3 或回车 >=3 才显示展开箭头
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: _inputController.text,
        style: const TextStyle(fontSize: 15, height: 1.35),
      ),
      textDirection: TextDirection.ltr,
    )..layout(
        maxWidth: (MediaQuery.of(context).size.width - 200)
            .clamp(80.0, double.infinity));
    final bool showExpand = painter.computeLineMetrics().length > 3 ||
        '\n'.allMatches(_inputController.text).length >= 3;
    painter.dispose();

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 发送目标小字提示（原型 .target），@ 时标注定向；录音时换成操作提示
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _recordPending
                    ? '语音待发送，点发送按钮发出，垃圾桶删除'
                    : _recording
                        ? (_holdRecording
                            ? '' // 按住说话提示全在浮层里，输入区上方不重复
                            : '录音中，停止后待发送，或直接发送')
                        : (_mentionDevice != null
                            ? '发送到：${_mentionDevice!.deviceName}（@ 定向）'
                            : '发送到：${_targetLabel(controller, settings)}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: _recording && _holdCancelArmed
                      ? const Color(0xFFDC2626)
                      : (dark ? Colors.white60 : const Color(0xFF475467)),
                ),
              ),
            ),
          ),
          // @ 标签独立胶囊在输入框上方，不挤压输入区宽度
          if (_mentionDevice != null && !_recording && !_recordPending)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _mentionTag(settings),
              ),
            ),
          // 输入胶囊：加号 / 语音 / 发送收进胶囊内部（Muse 式）；
          // 录音/待发送时整条胶囊切换为垃圾桶+时长+波形+停止/发送
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: GlassCard(
              glass: settings.themeMode.isGlass,
              radius: 30,
              padding: const EdgeInsets.all(7),
              // 按住说话（QQ 浮层）时保持输入行挂载，手势监听不断；
              // 只有点麦克风的 Muse 式录音/待发送才切录音条
              child: ((_recording && !_holdRecording) || _recordPending)
                  ? _recordingBar(dark)
                  : Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            PressScale(
                              child: SizedBox(
                                width: 38,
                                height: 40,
                                child: IconButton(
                                  icon: const Icon(Icons.add, size: 24),
                                  tooltip: '附件',
                                  padding: EdgeInsets.zero,
                                  onPressed: _openAttachmentSheet,
                                ),
                              ),
                            ),
                            Expanded(
                              // 空输入框时 TextField 不接指针（IgnorePointer），
                              // 由外层手势接管：点按才获焦弹键盘打字，
                              // 长按先收键盘再按住说话，不弹键盘、不出选字弹窗；
                              // 有字后恢复正常 TextField，选字/编辑不受影响
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _inputController.text.isEmpty
                                    ? _focusInput
                                    : null,
                                onLongPressStart: _inputController.text.isEmpty
                                    ? (details) {
                                        _dismissKeyboard();
                                        _holdStart(details.globalPosition);
                                      }
                                    : null,
                                onLongPressMoveUpdate:
                                    _inputController.text.isEmpty
                                        ? (details) =>
                                            _holdMove(details.globalPosition)
                                        : null,
                                onLongPressEnd: _inputController.text.isEmpty
                                    ? (_) => _holdEnd()
                                    : null,
                                onLongPressCancel: _inputController.text.isEmpty
                                    ? _holdEnd
                                    : null,
                                child: IgnorePointer(
                                  ignoring: _inputController.text.isEmpty,
                                  child: TextField(
                                    controller: _inputController,
                                    contextMenuBuilder: _chineseContextMenu,
                                    focusNode: _inputFocus,
                                    onTap: _focusInput,
                                    minLines: 1,
                                    maxLines: 4,
                                    style: TextStyle(
                                      fontSize: 15,
                                      height: 1.35,
                                      color: dark
                                          ? Colors.white
                                          : const Color(0xFF101828),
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
                                      contentPadding: const EdgeInsets.fromLTRB(4, 10, 6, 10),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // 麦克风：点按 Muse 式录音，长按微信式按住说话
                            PressScale(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _toggleRecord,
                                onLongPressStart: (details) {
                                  _dismissKeyboard();
                                  _holdStart(details.globalPosition);
                                },
                                onLongPressMoveUpdate: (details) =>
                                    _holdMove(details.globalPosition),
                                onLongPressEnd: (_) => _holdEnd(),
                                onLongPressCancel: _holdEnd,
                                child: const SizedBox(
                                  width: 38,
                                  height: 40,
                                  child: Icon(Icons.mic_outlined, size: 22),
                                ),
                              ),
                            ),
                            PressScale(
                              child: GestureDetector(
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
                            ),
                          ],
                        ),
                        // 多行展开箭头：输入框右上角、发送按钮正上方，
                        // 与发送钮同列对齐，文字右侧只留小间隔
                        if (showExpand)
                          Positioned(
                            top: -2,
                            right: 5,
                            child: PressScale(
                              child: SizedBox(
                                width: 30,
                                height: 30,
                                child: IconButton(
                                  icon: const Icon(Icons.keyboard_arrow_up,
                                      size: 24),
                                  tooltip: '展开输入',
                                  padding: EdgeInsets.zero,
                                  onPressed: _expandInput,
                                ),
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

  /// Muse 式录音区：垃圾桶 / 时长 / 波形 / 停止 / 发送。
  /// 点停止进入待发送（波形保留、显示待发送），不假装转文字；
  /// 待发送时垃圾桶删除、发送按钮发出。
  Widget _recordingBar(bool dark) {
    final Color fg = dark ? Colors.white : const Color(0xFF101828);
    final Color barColor = _holdCancelArmed ? const Color(0xFFDC2626) : fg;
    final int seconds = _recordPending ? _pendingRecordSeconds : _recordSeconds;
    final String timer =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    Widget roundBtn({
      required IconData icon,
      required VoidCallback? onTap,
      bool filled = false,
      Color? iconColor,
    }) {
      return PressScale(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: filled
                  ? (dark ? Colors.white : Colors.black)
                  : Colors.transparent,
            ),
            child: Icon(icon,
                size: 21,
                color: iconColor ??
                    (filled ? (dark ? Colors.black : Colors.white) : fg)),
          ),
        ),
      );
    }

    return Row(
      children: [
        // 垃圾桶：取消录音 / 删除待发送
        roundBtn(
          icon: Icons.delete_outline,
          iconColor: const Color(0xFFDC2626),
          onTap: _recordPending ? _cancelPendingRecord : _cancelRecord,
        ),
        if (!_recordPending) ...[
          Container(
            width: 9,
            height: 9,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFFEF4444),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Text(
          timer,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: _holdCancelArmed ? const Color(0xFFDC2626) : fg,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SizedBox(
            height: 32,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (final double level in _waveLevels)
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 110),
                      height: 4 + level * 26,
                      margin: const EdgeInsets.symmetric(horizontal: 1.1),
                      decoration: BoxDecoration(
                        color: barColor.withValues(
                            alpha: _recordPending ? 0.45 : 0.75),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_recordPending)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Text('待发送',
                style: TextStyle(
                    fontSize: 12,
                    color: dark ? Colors.white60 : const Color(0xFF475467))),
          ),
        const SizedBox(width: 6),
        // 停止（录音中）→ 待发送；待发送时该位不再显示
        if (!_recordPending && !_holdRecording)
          roundBtn(icon: Icons.stop_circle_outlined, onTap: _stopRecordPending),
        // 发送
        roundBtn(
          icon: Icons.arrow_upward,
          filled: true,
          onTap: _recordPending ? _sendPendingRecord : _stopAndSendRecord,
        ),
      ],
    );
  }
}

/// QQ/v9 环带几何：同圆心（屏下方）、同厚度环带两段。
/// 比例按原型量取：弧带顶约屏高 66%，带厚约屏宽 15%，
/// 底部弧线在带下边下方约屏宽 7% 处同曲率平行。
class _HoldGeometry {
  _HoldGeometry(Size screen)
      : width = screen.width,
        height = screen.height,
        center = Offset(screen.width / 2, screen.height + screen.width * 1.72),
        outerRadius = screen.height + screen.width * 1.72 - screen.height * 0.655 {
    innerRadius = outerRadius - screen.width * 0.148;
    lineRadius = innerRadius - screen.width * 0.072;
  }

  final double width;
  final double height;
  final Offset center;
  final double outerRadius;
  late final double innerRadius;
  late final double lineRadius;

  // 角度以圆心为准，-90° 为正上方；内端偏离中线约 8°，外端伸出屏外
  double _innerAngle(bool isLeft) =>
      (-90 + (isLeft ? -3.4 : 3.4)) * math.pi / 180;
  double _outerAngle(bool isLeft) =>
      (-90 + (isLeft ? -17 : 17)) * math.pi / 180;

  Offset _point(double radius, double angle) => Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );

  Offset innerCenter({required bool isLeft}) =>
      _point((outerRadius + innerRadius) / 2, _innerAngle(isLeft));

  /// 环带一段：外弧→内端圆头（半圆）→内弧→屏外闭合。
  Path zonePath({required bool isLeft}) {
    final double aIn = _innerAngle(isLeft);
    final double aOut = _outerAngle(isLeft);
    final Rect outerRect =
        Rect.fromCircle(center: center, radius: outerRadius);
    final Rect innerRect =
        Rect.fromCircle(center: center, radius: innerRadius);
    final Path path = Path();
    path.moveTo(_point(outerRadius, aOut).dx, _point(outerRadius, aOut).dy);
    path.arcTo(outerRect, aOut, aIn - aOut, false);
    // 内端圆头：以环带中线点为圆心、半带厚为半径的半圆
    final Offset capCenter = innerCenter(isLeft: isLeft);
    final Rect capRect = Rect.fromCircle(
        center: capCenter, radius: (outerRadius - innerRadius) / 2);
    final double capStart = aIn;
    path.arcTo(capRect, capStart, isLeft ? math.pi : -math.pi, false);
    path.arcTo(innerRect, aIn, aOut - aIn, false);
    path.close();
    return path;
  }

  /// 底部浅蓝弧线路径（同圆心，整段跨屏）
  Path linePath() {
    final Rect rect = Rect.fromCircle(center: center, radius: lineRadius);
    final double a0 = (-90 - 18) * math.pi / 180;
    final double a1 = (-90 + 18) * math.pi / 180;
    return Path()..arcTo(rect, a0, a1 - a0, true);
  }

  /// 标签位置与倾角：贴环带中心，倾角为该点切线方向
  ({Offset pos, double angle}) labelPose({required bool isLeft}) {
    final double a = (-90 + (isLeft ? -8.2 : 8.2)) * math.pi / 180;
    return (
      pos: _point((outerRadius + innerRadius) / 2, a),
      angle: a + math.pi / 2,
    );
  }
}

/// 按住说话面板绘制：左右环带弧区（浅灰，滑入高亮）+ 底部浅蓝弧线
/// + 黑体倾斜标签。armed 区按 armedScale 以内端为原点弹跳放大。
class _HoldPanelPainter extends CustomPainter {
  const _HoldPanelPainter({
    required this.geometry,
    required this.cancelArmed,
    required this.transcribeArmed,
    required this.armedScale,
  });

  final _HoldGeometry geometry;
  final bool cancelArmed;
  final bool transcribeArmed;
  final double armedScale;

  void _drawZone(Canvas canvas, {required bool isLeft, required bool armed}) {
    final Path path = geometry.zonePath(isLeft: isLeft);
    canvas.save();
    if (armed && armedScale != 1.0) {
      final Offset pivot = geometry.innerCenter(isLeft: isLeft);
      canvas.translate(pivot.dx, pivot.dy);
      canvas.scale(armedScale);
      canvas.translate(-pivot.dx, -pivot.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = armed ? const Color(0xFFD9EEFB) : const Color(0xFFF2F2F2),
    );
    // 标签：黑体、倾斜贴弧带中心
    final pose = geometry.labelPose(isLeft: isLeft);
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: isLeft ? '取消' : '转文字',
        style: const TextStyle(
          color: Color(0xFF111111),
          fontSize: 21,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    canvas.save();
    canvas.translate(pose.pos.dx, pose.pos.dy);
    canvas.rotate(pose.angle);
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    _drawZone(canvas, isLeft: true, armed: cancelArmed);
    _drawZone(canvas, isLeft: false, armed: transcribeArmed);
    canvas.drawPath(
      geometry.linePath(),
      Paint()
        ..color = const Color(0xFFBFE3F5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(_HoldPanelPainter oldDelegate) =>
      oldDelegate.cancelArmed != cancelArmed ||
      oldDelegate.transcribeArmed != transcribeArmed ||
      oldDelegate.armedScale != armedScale;
}
