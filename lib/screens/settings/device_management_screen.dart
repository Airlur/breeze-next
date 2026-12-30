import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/theme.dart';
import '../../models/device.dart';
import '../../platform/io_shim.dart';
import '../../services/local/order_prefs.dart';
import '../../services/local/app_settings.dart';
import '../../services/local/db_service.dart';
import '../../widgets/common/confirm_dialog.dart';
import '../../widgets/common/device_avatar.dart';
import '../../widgets/common/toast.dart';
import '../home/home_controller.dart';

/// 设备管理：点行进详情（改名/类别/头像/类型/最后活跃/移除）。
/// 本机可改名、不可移除；改名写回设备表并同步全局（设置顶部同读设备表）。
/// 依赖子任务 C：Device.category / Device.avatar 字段及
/// copyWith(deviceName/category/avatar)、devices 表对应列。
class DeviceManagementScreen extends StatelessWidget {
  const DeviceManagementScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<HomeController>();
    final settings = context.watch<AppSettings>();
    return Scaffold(
      appBar: AppBar(title: const Text('设备管理')),
      body: controller.devices.isEmpty
          ? const Center(child: Text('暂无设备'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  margin: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (int i = 0; i < controller.devices.length; i++) ...[
                        if (i > 0) const Divider(indent: 72),
                        _tile(context, controller, controller.devices[i],
                            settings.avatarCircle),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _tile(
    BuildContext context,
    HomeController controller,
    Device device,
    bool circle,
  ) {
    final bool isSelf = device.deviceId == controller.selfDeviceId;
    return ListTile(
      leading: Stack(
        children: [
          DeviceAvatar(device: device, size: 44, circle: circle),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: device.isOnline ? Colors.green : Colors.grey,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
        ],
      ),
      title: Text(
        isSelf ? '${device.deviceName}（本机）' : device.deviceName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${deviceCategoryLabel(device)} · ${device.isOnline ? '在线' : '离线'}'
        '${!device.isOnline && device.lastActive != null ? ' · 最后活跃 ${_fmt(device.lastActive!)}' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right, color: Colors.grey),
      onTap: () => _showDetail(context, device),
    );
  }

  Future<void> _showDetail(BuildContext context, Device device) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _DeviceDetailSheet(deviceId: device.deviceId),
    );
  }

  static String _fmt(DateTime d) =>
      '${d.month}月${d.day}日 ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// 设备详情弹层：始终从 controller.devices 读最新记录，
/// 每次修改立即落库并刷新全局列表，弹层内同步更新。
class _DeviceDetailSheet extends StatefulWidget {
  final String deviceId;
  const _DeviceDetailSheet({required this.deviceId});

  @override
  State<_DeviceDetailSheet> createState() => _DeviceDetailSheetState();
}

class _DeviceDetailSheetState extends State<_DeviceDetailSheet> {
  static const Color _danger = Color(0xFFE5484D);

  Device? _device(BuildContext context) {
    final controller = context.watch<HomeController>();
    for (final d in controller.devices) {
      if (d.deviceId == widget.deviceId) return d;
    }
    return null;
  }

  /// 保存设备修改：写 DB 后刷新全局；本机改名另同步
  /// SharedPreferences 的 device_name 与 controller.selfDeviceName，
  /// 设置顶部/主页等读旧字段处也立即一致。
  Future<void> _save(Device updated) async {
    final controller = context.read<HomeController>();
    await DBService().insertDevice(updated);
    if (updated.deviceId == controller.selfDeviceId) {
      controller.selfDeviceName = updated.deviceName;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('device_name', updated.deviceName);
    }
    await controller.reload();
  }

  @override
  Widget build(BuildContext context) {
    final Device? device = _device(context);
    final settings = context.watch<AppSettings>();
    final controller = context.read<HomeController>();
    if (device == null) {
      return const GlassSurface(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('设备不存在'),
          ),
        ),
      );
    }
    final bool isSelf = device.deviceId == controller.selfDeviceId;
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color muted = dark ? const Color(0xFFAEAEB2) : Colors.grey;

    return GlassSurface(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  DeviceAvatar(
                    device: device,
                    size: 56,
                    circle: settings.avatarCircle,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSelf
                              ? '${device.deviceName}（本机）'
                              : device.deviceName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${deviceCategoryLabel(device)} · ${device.isOnline ? '在线' : '离线'}',
                          style: TextStyle(fontSize: 13, color: muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _row(
                context,
                icon: Icons.edit_outlined,
                title: '设备名称',
                trailingText: device.deviceName,
                onTap: () => _rename(device),
              ),
              const Divider(indent: 40),
              _row(
                context,
                icon: Icons.category_outlined,
                title: '类别',
                trailingText: device.category,
                onTap: () => _pickCategory(device),
              ),
              const Divider(indent: 40),
              _row(
                context,
                icon: Icons.account_circle_outlined,
                title: '头像',
                trailingText: _avatarLabel(device),
                onTap: () => _pickAvatar(device),
              ),
              const Divider(indent: 40),
              _row(
                context,
                icon: Icons.info_outline,
                title: '类型',
                trailingText: _typeLabel(device.deviceType),
              ),
              const Divider(indent: 40),
              _row(
                context,
                icon: Icons.schedule_outlined,
                title: '最后活跃',
                trailingText: device.isOnline
                    ? '现在'
                    : (device.lastActive != null
                        ? _fmtFull(device.lastActive!)
                        : '未知'),
              ),
              if (!isSelf) ...[
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _remove(device),
                    icon: const Icon(Icons.delete_outline,
                        size: 18, color: _danger),
                    label: const Text('移除设备',
                        style: TextStyle(color: _danger)),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                          color: _danger.withValues(alpha: 0.45)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String trailingText,
    VoidCallback? onTap,
  }) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: SizedBox(
        width: 24,
        child: Icon(
          icon,
          size: 22,
          color: dark ? const Color(0xFFD1D1D6) : const Color(0xFF3A3A3C),
        ),
      ),
      title: Text(title),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Text(
              trailingText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.grey, fontSize: 13),
            ),
          ),
          if (onTap != null)
            const Icon(Icons.chevron_right, color: Colors.grey),
        ],
      ),
      onTap: onTap,
    );
  }

  String _avatarLabel(Device device) {
    final String? avatar = device.avatar;
    if (avatar == null || avatar.isEmpty) return '默认';
    return DeviceAvatar.libraryOption(avatar)?.label ?? '自定义图片';
  }

  String _typeLabel(String type) {
    switch (type.toLowerCase()) {
      case 'android':
        return 'Android';
      case 'ios':
        return 'iOS';
      case 'windows':
        return 'Windows';
      case 'macos':
        return 'macOS';
      case 'desktop':
        return '桌面';
      case 'tablet':
        return '平板';
      default:
        if (type.toLowerCase().startsWith('web')) return 'Web 浏览器';
        return type.isEmpty ? '未知' : type;
    }
  }

  String _fmtFull(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _rename(Device device) async {
    final textController = TextEditingController(text: device.deviceName);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassAlertDialog(
        title: const Text('设备名称'),
        content: TextField(
          controller: textController,
          autofocus: true,
          maxLength: 30,
          decoration: const InputDecoration(hintText: '输入设备名称'),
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
    final String name = textController.text.trim();
    textController.dispose();
    if (ok != true || name.isEmpty || name == device.deviceName) return;
    await _save(device.copyWith(deviceName: name));
    if (mounted) Toast.success(context, '设备名称已更新');
  }

  Future<void> _pickCategory(Device device) async {
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GlassSurface(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('类别',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
              ),
              for (final category in deviceCategories)
                ListTile(
                  leading: DeviceAvatar(
                    device: device.copyWith(category: category, avatar: ''),
                    size: 40,
                  ),
                  title: Text(category),
                  subtitle: category == 'Web'
                      ? const Text('浏览器 logo，副标题显示手机/平板/电脑浏览器')
                      : null,
                  trailing: device.category == category
                      ? const Icon(Icons.check,
                          color: AppTheme.selectedColor)
                      : null,
                  onTap: () => Navigator.pop(ctx, category),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
    if (picked == null || picked == device.category) return;
    await _save(device.copyWith(category: picked));
    if (mounted) Toast.success(context, '类别已更新');
  }

  Future<void> _pickAvatar(Device device) async {
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _AvatarPickerSheet(device: device),
    );
    if (picked == null || !mounted) return;
    if (picked == '__upload__') {
      await _uploadAvatar(device);
      return;
    }
    // 空字符串表示恢复默认（按类别 logo），避开 copyWith 无法清 null 的问题。
    await _save(device.copyWith(avatar: picked));
    if (mounted) Toast.success(context, '头像已更新');
  }

  Future<void> _uploadAvatar(Device device) async {
    final XFile? picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    String path = picked.path;
    try {
      // 复制进应用目录，避免相册原图被删/临时路径失效后头像丢失。
      // 按字节写入，Web（内存文件系统）同样可用。
      final Directory dir =
          Directory('${await appDocumentsPath()}/device_avatars');
      if (!await dir.exists()) await dir.create(recursive: true);
      final String ext = picked.name.contains('.')
          ? picked.name.substring(picked.name.lastIndexOf('.'))
          : '.jpg';
      final String target =
          '${dir.path}/${device.deviceId}_${DateTime.now().millisecondsSinceEpoch}$ext';
      await File(target).writeAsBytes(await picked.readAsBytes());
      path = target;
    } catch (_) {
      // 复制失败时退回原路径，至少本次可用。
    }
    if (!mounted) return;
    await _save(device.copyWith(avatar: path));
    if (mounted) Toast.success(context, '头像已更新');
  }

  Future<void> _remove(Device device) async {
    final bool ok = await showConfirmDialog(
      context,
      title: '移除设备',
      content: '移除「${device.deviceName}」后，该设备将退出登录且无法同步。',
      confirmText: '移除',
    );
    if (!ok || !mounted) return;
    final controller = context.read<HomeController>();
    final settings = context.read<AppSettings>();
    await controller.removeDevice(device);
    if (settings.targetDeviceId == device.deviceId) {
      await settings.setTargetDevice(null);
    }
    if (!mounted) return;
    Navigator.pop(context);
    Toast.success(context, '设备已移除');
  }
}

/// 头像库弹层：按设备类别展示（手机/平板品牌库、电脑系统库、Web 浏览器库），
/// 长按拖拽排序（AnimatedPositioned 平滑让位），顺序持久化保存。
class _AvatarPickerSheet extends StatefulWidget {
  final Device device;
  const _AvatarPickerSheet({required this.device});

  @override
  State<_AvatarPickerSheet> createState() => _AvatarPickerSheetState();
}

class _AvatarPickerSheetState extends State<_AvatarPickerSheet> {
  List<DeviceAvatarOption> _options = const [];
  String? _draggingKey;

  @override
  void initState() {
    super.initState();
    _options = avatarLibraryFor(widget.device.category);
    _loadOrder();
  }

  Future<void> _loadOrder() async {
    final List<DeviceAvatarOption> all =
        avatarLibraryFor(widget.device.category);
    final List<String> order = await OrderPrefs.load(
        avatarOrderKeyFor(widget.device.category),
        [for (final o in all) o.key]);
    if (!mounted) return;
    setState(() {
      _options = [
        for (final String key in order) all.firstWhere((o) => o.key == key),
      ];
    });
  }

  void _moveTo(String key, int targetIndex) {
    final int from = _options.indexWhere((o) => o.key == key);
    if (from < 0 || from == targetIndex) return;
    setState(() {
      final DeviceAvatarOption option = _options.removeAt(from);
      _options.insert(targetIndex, option);
    });
  }

  void _saveOrder() {
    OrderPrefs.save(avatarOrderKeyFor(widget.device.category),
        [for (final o in _options) o.key]);
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return GlassSurface(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Text('头像',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 8),
                  Text('${widget.device.category}头像库 · 长按拖动排序',
                      style: const TextStyle(fontSize: 12, color: Colors.grey)),
                ],
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  const int columns = 5;
                  const double cellHeight = 78;
                  final double cellWidth = constraints.maxWidth / columns;
                  final int rows =
                      (_options.length + columns - 1) ~/ columns;
                  return SizedBox(
                    height: rows * cellHeight,
                    child: Stack(
                      children: [
                        for (int i = 0; i < _options.length; i++)
                          AnimatedPositioned(
                            key: ValueKey<String>(_options[i].key),
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            left: (i % columns) * cellWidth,
                            top: (i ~/ columns) * cellHeight,
                            width: cellWidth,
                            height: cellHeight,
                            child: _cell(context, _options[i], i, dark),
                          ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(context, '__upload__'),
                      icon: const Icon(Icons.image_outlined, size: 18),
                      label: const Text('上传图片'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(context, ''),
                      icon: const Icon(Icons.restart_alt, size: 18),
                      label: const Text('恢复默认'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cell(
      BuildContext context, DeviceAvatarOption option, int index, bool dark) {
    final bool selected = widget.device.avatar == option.key;
    final Widget tile = _tile(option, selected, dark);
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) {
        if (details.data != option.key) _moveTo(details.data, index);
        return false; // 排序已实时完成，不真正接受落点
      },
      builder: (context, candidate, rejected) {
        return LongPressDraggable<String>(
          data: option.key,
          feedback: Material(
            type: MaterialType.transparency,
            child: Transform.scale(scale: 1.12, child: tile),
          ),
          childWhenDragging: Opacity(opacity: 0.25, child: tile),
          onDragStarted: () => setState(() => _draggingKey = option.key),
          onDragEnd: (_) {
            setState(() => _draggingKey = null);
            _saveOrder();
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_draggingKey == null) Navigator.pop(context, option.key);
            },
            child: tile,
          ),
        );
      },
    );
  }

  Widget _tile(DeviceAvatarOption option, bool selected, bool dark) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF2C2C2E) : const Color(0xFFF0F0F3),
            border: Border.all(
              color: selected ? AppTheme.selectedColor : Colors.transparent,
              width: 2,
            ),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Center(child: LogoSvg(logoKey: option.key, size: 30)),
        ),
        const SizedBox(height: 4),
        Text(
          option.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            color: selected ? AppTheme.selectedColor : Colors.grey,
          ),
        ),
      ],
    );
  }
}
