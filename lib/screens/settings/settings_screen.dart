import 'package:flutter/material.dart';
import '../../config/app_route.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../models/device.dart';
import '../../services/local/app_settings.dart';
import '../../services/local/data_service.dart';
import '../../services/local/storage_service.dart';
import '../../widgets/common/confirm_dialog.dart';
import '../../widgets/common/device_avatar.dart';
import '../../widgets/common/export_flow.dart';
import '../../widgets/common/sliding_segmented.dart';
import '../../widgets/common/toast.dart';
import '../debug/log_screen.dart';
import '../home/home_controller.dart';
import '../login/login_screen.dart';
import '../qr_scan/qr_login_screen.dart';
import 'cloud_storage_screen.dart';
import 'device_management_screen.dart';
import 'file_management_screen.dart';

/// 设置页：顶部为账号头像 + 账号名，副标题只显示本机设备名
/// （与设备管理读同一份设备数据）；图标去方形背景，统一深灰线性，
/// 危险红、选中蓝；主题为明暗 + 风格两个分段开关；
/// 通知为消息/文件传输/设备上线三项。
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const Color _danger = Color(0xFFE5484D);

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final controller = context.watch<HomeController>();
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final String initial = settings.account.isNotEmpty
        ? settings.account.substring(0, 1).toUpperCase()
        : 'B';
    final String host = settings.server
        .replaceFirst(RegExp(r'^https?://'), '')
        .replaceFirst(RegExp(r'/$'), '');
    // 顶部设备名与设备管理同步：读同一份 controller.devices 里的本机记录，
    // 设备管理改名后副标题立即跟着变；副标题只显示设备名，不带域名。
    Device? selfDevice;
    for (final d in controller.devices) {
      if (d.deviceId == controller.selfDeviceId) selfDevice = d;
    }
    final String selfName = selfDevice?.deviceName ??
        (controller.selfDeviceName.isNotEmpty
            ? controller.selfDeviceName
            : '本机');
    // 云端用量（模拟）：按本地文件统计 / 10 GB，与云端存储页一致
    final int cloudUsed =
        controller.fileCache.values.fold(0, (sum, f) => sum + f.size);

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 顶部卡片：账号头像 + 账号名，副标题只显示本机设备名
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: Hero(
                tag: accountAvatarHeroTag,
                child: Material(
                  type: MaterialType.transparency,
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: dark ? Colors.white : Colors.black87,
                      borderRadius: BorderRadius.circular(
                          settings.avatarCircle ? 26 : 14),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initial,
                      style: TextStyle(
                        color: dark ? Colors.black : Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              title: Text(
                settings.account.isEmpty ? '未登录' : settings.account,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                selfName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(height: 20),
          _groupTitle('账号与服务器'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                _tile(
                  context,
                  icon: Icons.person_outline,
                  title: '账号',
                  trailingText: settings.account,
                  onTap: () => _editText(
                    context,
                    title: '账号',
                    description: '注册于自建服务器 $host（本地模拟，可修改）',
                    initial: settings.account,
                    onSave: (v) async {
                      await settings.login(v, settings.server);
                      if (context.mounted) Toast.success(context, '账号已更新');
                    },
                  ),
                ),
                const Divider(indent: 56),
                _tile(
                  context,
                  icon: Icons.dns_outlined,
                  title: '服务器',
                  trailingText: host,
                  onTap: () => _editText(
                    context,
                    title: '服务器',
                    description: '${settings.server}\n状态：本地模拟，未连接服务器',
                    initial: settings.server,
                    onSave: (v) async {
                      await settings.login(settings.account, v);
                      if (context.mounted) {
                        Toast.success(context, '服务器地址已更新');
                      }
                    },
                  ),
                ),
                const Divider(indent: 56),
                _tile(
                  context,
                  icon: Icons.lock_outline,
                  title: '修改密码',
                  onTap: () => _changePassword(context),
                ),
                const Divider(indent: 56),
                _tile(
                  context,
                  icon: Icons.center_focus_weak,
                  title: '扫码授权新设备',
                  onTap: () async {
                    final dynamic result = await Navigator.push(
                      context,
                      AppPageRoute(builder: (_) => const QrLoginScreen()),
                    );
                    if (!context.mounted) return;
                    if (result is String && result.isNotEmpty) {
                      Toast.info(context, '扫码内容：$result');
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _groupTitle('外观'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                _segmentRow<AppBrightnessMode>(
                  context,
                  icon: Icons.brightness_6_outlined,
                  title: '明暗',
                  values: AppBrightnessMode.values,
                  selected: settings.brightnessMode,
                  labelOf: (v) => v.label,
                  onChanged: settings.setBrightnessMode,
                ),
                const Divider(indent: 56),
                _segmentRow<AppThemeStyle>(
                  context,
                  icon: Icons.blur_on_outlined,
                  title: '风格',
                  values: AppThemeStyle.values,
                  selected: settings.themeStyle,
                  labelOf: (v) => v.label,
                  onChanged: settings.setThemeStyle,
                ),
                const Divider(indent: 56),
                // beta.5 试验：关掉后顶栏/输入胶囊回退旧毛玻璃实现
                _switchTile(
                  context,
                  icon: Icons.water_drop_outlined,
                  title: '液态玻璃效果（试验）',
                  value: settings.useLiquidGlassPkg,
                  onChanged: settings.setUseLiquidGlassPkg,
                ),
                const Divider(indent: 56),
                _tile(
                  context,
                  icon: Icons.interests_outlined,
                  title: '设备图标形状',
                  trailingText: settings.avatarCircle ? '圆形' : '圆角方形',
                  onTap: () => _pickAvatarShape(context, settings),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _groupTitle('通知'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                _switchTile(
                  context,
                  icon: Icons.chat_bubble_outline,
                  title: '消息通知',
                  value: settings.notifyMessage,
                  onChanged: (v) => settings.setNotify('message', v),
                ),
                const Divider(indent: 56),
                _switchTile(
                  context,
                  icon: Icons.swap_horiz,
                  title: '文件传输',
                  value: settings.notifyFile,
                  onChanged: (v) => settings.setNotify('file', v),
                ),
                const Divider(indent: 56),
                _switchTile(
                  context,
                  icon: Icons.devices_outlined,
                  title: '设备上线',
                  value: settings.notifyDevice,
                  onChanged: (v) => settings.setNotify('device', v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _groupTitle('数据'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                _tile(
                  context,
                  icon: Icons.cloud_outlined,
                  title: '云端存储',
                  trailingText: '${_fmt(cloudUsed)} / 10 GB',
                  onTap: () => Navigator.push(
                    context,
                    AppPageRoute(builder: (_) => const CloudStorageScreen()),
                  ),
                ),
                const Divider(indent: 56),
                _tile(
                  context,
                  icon: Icons.file_upload_outlined,
                  title: '导出数据',
                  onTap: () => runExportFlow(context),
                ),
                const Divider(indent: 56),
                _tile(
                  context,
                  icon: Icons.file_download_outlined,
                  title: '导入数据',
                  onTap: () => _import(context, controller),
                ),
                const Divider(indent: 56),
                _tile(
                  context,
                  icon: Icons.devices_outlined,
                  title: '设备管理',
                  trailingText: '${controller.devices.length} 台',
                  onTap: () => Navigator.push(
                    context,
                    AppPageRoute(
                        builder: (_) => const DeviceManagementScreen()),
                  ),
                ),
                const Divider(indent: 56),
                _tile(
                  context,
                  icon: Icons.folder_outlined,
                  title: '文件管理',
                  onTap: () => Navigator.push(
                    context,
                    AppPageRoute(builder: (_) => const FileManagementScreen()),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _groupTitle('清除数据'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                _tile(
                  context,
                  icon: Icons.delete_outline,
                  title: '清除本地缓存',
                  trailing: FutureBuilder<int>(
                    future: StorageService().cacheSize(),
                    builder: (ctx, snap) => Text(
                      snap.hasData ? _fmt(snap.data!) : '',
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                  ),
                  onTap: () => _clearCache(context),
                ),
                const Divider(indent: 56),
                _tile(
                  context,
                  icon: Icons.history,
                  title: '清除某台设备记录',
                  onTap: () => _pickDeviceToClear(context, controller),
                ),
                const Divider(indent: 56),
                _tile(
                  context,
                  icon: Icons.delete_outline,
                  title: '清除云端全部数据',
                  danger: true,
                  onTap: () => _clearCloud(context),
                ),
                const Divider(indent: 56),
                _tile(
                  context,
                  icon: Icons.logout_outlined,
                  title: '退出登录',
                  danger: true,
                  showChevron: false,
                  onTap: () => _logout(context, settings),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _groupTitle('其他'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                _tile(
                  context,
                  icon: Icons.bug_report_outlined,
                  title: '调试日志',
                  onTap: () => Navigator.push(
                    context,
                    AppPageRoute(builder: (_) => const LogScreen()),
                  ),
                ),
                const Divider(indent: 56),
                FutureBuilder<PackageInfo>(
                  future: PackageInfo.fromPlatform(),
                  builder: (context, snap) => _tile(
                    context,
                    icon: Icons.info_outline,
                    title: '版本',
                    trailingText:
                        (snap.hasData && snap.data!.version.isNotEmpty)
                            ? snap.data!.version
                            : '—',
                    showChevron: false,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _groupTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child:
          Text(text, style: const TextStyle(fontSize: 13, color: Colors.grey)),
    );
  }

  /// 设置图标：无方形背景，深灰线性；危险项红色。
  Widget _icon(BuildContext context, IconData icon, {bool danger = false}) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: 24,
      child: Icon(
        icon,
        size: 22,
        color: danger
            ? _danger
            : (dark ? const Color(0xFFD1D1D6) : const Color(0xFF3A3A3C)),
      ),
    );
  }

  /// 分段开关行：左图标+标题，右分段控件，选中蓝底白字。
  Widget _segmentRow<T>(
    BuildContext context, {
    required IconData icon,
    required String title,
    required List<T> values,
    required T selected,
    required String Function(T) labelOf,
    required ValueChanged<T> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Row(
        children: [
          _icon(context, icon),
          const SizedBox(width: 16),
          Text(title, style: const TextStyle(fontSize: 15)),
          const Spacer(),
          // 选中 pill 滑动动画（260ms），见 SlidingSegmented
          SlidingSegmented<T>(
            values: values,
            selected: selected,
            labelOf: labelOf,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _tile(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? trailingText,
    Widget? trailing,
    bool danger = false,
    bool showChevron = true,
    VoidCallback? onTap,
  }) {
    return ListTile(
      leading: _icon(context, icon, danger: danger),
      title: Text(
        title,
        style: danger
            ? const TextStyle(color: _danger, fontWeight: FontWeight.w600)
            : null,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailing != null) trailing,
          if (trailingText != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(trailingText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.grey, fontSize: 13)),
            ),
          if (showChevron) const Icon(Icons.chevron_right, color: Colors.grey),
        ],
      ),
      onTap: onTap,
    );
  }

  Widget _switchTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile(
      secondary: _icon(context, icon),
      title: Text(title),
      value: value,
      onChanged: onChanged,
    );
  }

  String _fmt(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  /// 导入：先说明弹窗，再选 ZIP 备份文件（旧版 JSON 不兼容）
  Future<void> _import(BuildContext context, HomeController controller) async {
    final bool ok = await showConfirmDialog(
      context,
      title: '导入数据',
      content: '选择 Breeze 导出的 ZIP 备份文件，消息与文件本体将追加恢复，不会覆盖已有数据。旧版 JSON 备份已不兼容。',
      confirmText: '选择 ZIP 文件',
      danger: false,
    );
    if (!ok || !context.mounted) return;
    try {
      final int count = await DataService().importBackup();
      if (!context.mounted) return;
      if (count < 0) return;
      await controller.reload();
      if (context.mounted) Toast.success(context, '导入完成，共 $count 条');
    } catch (e) {
      if (context.mounted) Toast.error(context, '导入失败：$e');
    }
  }

  /// 清除本地缓存：二次确认（原型文案，带实际缓存大小）
  Future<void> _clearCache(BuildContext context) async {
    final int size = await StorageService().cacheSize();
    if (!context.mounted) return;
    final bool ok = await showConfirmDialog(
      context,
      title: '清除本地缓存',
      content: '将删除 ${_fmt(size)} 图片与文件缓存，云端数据不受影响。',
      confirmText: '清除',
    );
    if (!ok || !context.mounted) return;
    final int freed = await StorageService().clearCache();
    if (context.mounted) {
      Toast.success(context, '缓存已清除，释放 ${_fmt(freed)}');
    }
  }

  /// 清除某台设备记录：先选设备（原型 clearDev），再二次确认逐台清
  Future<void> _pickDeviceToClear(
      BuildContext context, HomeController controller) async {
    if (controller.devices.isEmpty) {
      Toast.info(context, '暂无设备记录');
      return;
    }
    final Device? device = await showModalBottomSheet<Device>(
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
                  child: Text('清除设备记录',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
              ),
              for (final d in controller.devices)
                ListTile(
                  leading: DeviceAvatar(device: d, size: 40),
                  title: Text(d.deviceId == controller.selfDeviceId
                      ? '${d.deviceName}（本机）'
                      : d.deviceName),
                  subtitle: Text(
                      '${d.isOnline ? '在线' : '离线'} · ${_recordCount(controller, d)} 条记录'),
                  trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                  onTap: () => Navigator.pop(ctx, d),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
    if (device == null || !context.mounted) return;
    final int count = _recordCount(controller, device);
    final bool ok = await showConfirmDialog(
      context,
      title: '清除记录',
      content: '将清除「${device.deviceName}」的全部消息记录（共 $count 条），此操作不可恢复。',
      confirmText: '清除',
    );
    if (!ok || !context.mounted) return;
    final int cleared = await controller.clearDeviceRecords(device);
    if (context.mounted) {
      Toast.success(context, '已清除 ${device.deviceName} 的记录（$cleared 条）');
    }
  }

  int _recordCount(HomeController controller, Device device) {
    return controller.allMessages
        .where((m) =>
            m.senderDeviceId == device.deviceId ||
            m.targetDeviceId == device.deviceId)
        .length;
  }

  Future<void> _logout(BuildContext context, AppSettings settings) async {
    final bool ok = await showConfirmDialog(
      context,
      title: '退出登录',
      content: '退出后需重新输入服务器、账号和密码登录。',
      confirmText: '退出登录',
    );
    if (!ok || !context.mounted) return;
    await settings.logout();
    if (!context.mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      AppPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  Future<void> _editText(
    BuildContext context, {
    required String title,
    String? description,
    required String initial,
    required Future<void> Function(String) onSave,
  }) async {
    final controller = TextEditingController(text: initial);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassAlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (description != null) ...[
              Text(description,
                  style: const TextStyle(fontSize: 13, color: Colors.grey)),
              const SizedBox(height: 12),
            ],
            TextField(controller: controller, autofocus: true),
          ],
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
    if (ok == true && controller.text.trim().isNotEmpty) {
      await onSave(controller.text.trim());
    }
    controller.dispose();
  }

  Future<void> _changePassword(BuildContext context) async {
    final oldController = TextEditingController();
    final newController = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassAlertDialog(
        title: const Text('修改密码'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('本地模拟，服务器接入后生效。',
                style: TextStyle(fontSize: 13, color: Colors.grey)),
            const SizedBox(height: 12),
            TextField(
              controller: oldController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '当前密码'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: newController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '新密码'),
            ),
          ],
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
    if (!context.mounted) return;
    if (ok == true) {
      if (oldController.text.isEmpty || newController.text.length < 6) {
        Toast.warning(context, '请填完整，新密码至少 6 位（模拟校验）');
      } else {
        Toast.success(context, '密码已修改（本地模拟）');
      }
    }
    oldController.dispose();
    newController.dispose();
  }

  Future<void> _pickAvatarShape(
      BuildContext context, AppSettings settings) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GlassSurface(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('设备图标形状',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              ListTile(
                leading: _icon(context, Icons.crop_square_outlined),
                title: const Text('圆角方形'),
                trailing: !settings.avatarCircle
                    ? const Icon(Icons.check, color: AppTheme.selectedColor)
                    : null,
                onTap: () {
                  settings.setAvatarCircle(false);
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: _icon(context, Icons.circle_outlined),
                title: const Text('圆形'),
                trailing: settings.avatarCircle
                    ? const Icon(Icons.check, color: AppTheme.selectedColor)
                    : null,
                onTap: () {
                  settings.setAvatarCircle(true);
                  Navigator.pop(ctx);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _clearCloud(BuildContext context) async {
    final passwordController = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassAlertDialog(
        title: const Text('清除云端全部数据'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('此操作不可恢复。请输入账号密码确认。（本地模拟，不会真正删除云端数据）'),
            const SizedBox(height: 12),
            TextField(
              controller: passwordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '密码'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('永久清除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (ok == true) {
      if (passwordController.text.isEmpty) {
        Toast.warning(context, '请输入密码确认');
      } else {
        Toast.success(context, '云端数据已清除（模拟）');
      }
    }
    passwordController.dispose();
  }
}
