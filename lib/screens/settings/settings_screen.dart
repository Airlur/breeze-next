import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../services/local/app_settings.dart';
import '../../services/local/data_service.dart';
import '../../services/local/db_service.dart';
import '../../services/local/storage_service.dart';
import '../../widgets/common/toast.dart';
import '../debug/log_screen.dart';
import '../home/home_controller.dart';
import '../login/login_screen.dart';
import '../qr_scan/scan_screen.dart';
import 'cloud_storage_screen.dart';
import 'device_management_screen.dart';
import 'file_management_screen.dart';

/// 设置页：淡灰底白卡分组，黑白灰线性图标
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final controller = context.watch<HomeController>();
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final String initial = settings.account.isNotEmpty
        ? settings.account.substring(0, 1).toUpperCase()
        : 'B';

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 账号卡片
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: dark ? Colors.white : Colors.black87,
                  borderRadius:
                      BorderRadius.circular(settings.avatarCircle ? 26 : 14),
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
              title: Text(
                settings.account.isEmpty ? '未登录' : settings.account,
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${controller.selfDeviceName} · ${settings.server}',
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
                  icon: Icons.person_outline,
                  title: '账号',
                  trailingText: settings.account,
                  onTap: () => _editText(
                    context,
                    title: '修改账号（本地模拟）',
                    initial: settings.account,
                    onSave: (v) async {
                      await settings.login(v, settings.server);
                      if (context.mounted) Toast.success(context, '账号已更新');
                    },
                  ),
                ),
                const Divider(indent: 56),
                _tile(
                  icon: Icons.dns_outlined,
                  title: '服务器地址',
                  trailingText: settings.server,
                  onTap: () => _editText(
                    context,
                    title: '修改服务器地址',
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
                  icon: Icons.lock_outline,
                  title: '修改密码',
                  trailingText: '模拟',
                  onTap: () => _changePassword(context),
                ),
                const Divider(indent: 56),
                _tile(
                  icon: Icons.qr_code_scanner_outlined,
                  title: '扫码授权',
                  onTap: () async {
                    final dynamic result = await Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ScanScreen()),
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
                _tile(
                  icon: Icons.palette_outlined,
                  title: '主题',
                  trailingText: settings.themeMode.label,
                  onTap: () => _pickTheme(context, settings),
                ),
                const Divider(indent: 56),
                SwitchListTile(
                  secondary: const Icon(Icons.brightness_auto_outlined),
                  title: const Text('跟随系统'),
                  value: settings.themeMode == AppThemeMode.system,
                  onChanged: (v) => settings.setThemeMode(
                      v ? AppThemeMode.system : AppThemeMode.light),
                ),
                const Divider(indent: 56),
                _tile(
                  icon: Icons.account_box_outlined,
                  title: '设备图标形状',
                  trailingText: settings.avatarCircle ? '圆形' : '方形',
                  onTap: () => _pickAvatarShape(context, settings),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _groupTitle('通知频道'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.chat_bubble_outline),
                  title: const Text('消息通知'),
                  subtitle: const Text('仅保存设置，推送待服务器接入'),
                  value: settings.notifyMessage,
                  onChanged: (v) => settings.setNotify('message', v),
                ),
                const Divider(indent: 56),
                SwitchListTile(
                  secondary: const Icon(Icons.folder_outlined),
                  title: const Text('文件通知'),
                  value: settings.notifyFile,
                  onChanged: (v) => settings.setNotify('file', v),
                ),
                const Divider(indent: 56),
                SwitchListTile(
                  secondary: const Icon(Icons.devices_outlined),
                  title: const Text('设备上下线通知'),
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
                  icon: Icons.cloud_outlined,
                  title: '云端存储详情',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const CloudStorageScreen()),
                  ),
                ),
                const Divider(indent: 56),
                _tile(
                  icon: Icons.upload_file_outlined,
                  title: '导出数据（JSON）',
                  onTap: () async {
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
                  },
                ),
                const Divider(indent: 56),
                _tile(
                  icon: Icons.download_outlined,
                  title: '导入数据（JSON）',
                  onTap: () async {
                    try {
                      final int count = await DataService().importJson();
                      if (!context.mounted) return;
                      if (count < 0) return;
                      await controller.reload();
                      if (context.mounted) {
                        Toast.success(context, '导入完成，共 $count 条');
                      }
                    } catch (e) {
                      if (context.mounted) {
                        Toast.error(context, '导入失败：$e');
                      }
                    }
                  },
                ),
                const Divider(indent: 56),
                _tile(
                  icon: Icons.devices_other_outlined,
                  title: '设备管理',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const DeviceManagementScreen()),
                  ),
                ),
                const Divider(indent: 56),
                _tile(
                  icon: Icons.folder_open_outlined,
                  title: '文件管理',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const FileManagementScreen()),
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
                  icon: Icons.cleaning_services_outlined,
                  title: '清除缓存',
                  onTap: () async {
                    final int freed = await StorageService().clearCache();
                    if (!context.mounted) return;
                    Toast.success(
                        context, '缓存已清除，释放 ${_fmt(freed)}');
                  },
                ),
                const Divider(indent: 56),
                _tile(
                  icon: Icons.phonelink_erase_outlined,
                  title: '清除设备记录',
                  onTap: () async {
                    final bool? ok = await _confirm(
                        context, '清除设备记录', '将清除除本机外的全部设备记录，确定吗？');
                    if (ok != true || !context.mounted) return;
                    await DBService()
                        .clearDevices(keepDeviceId: controller.selfDeviceId);
                    await settings.setTargetDevice(null);
                    await controller.reload();
                    if (context.mounted) {
                      Toast.success(context, '设备记录已清除');
                    }
                  },
                ),
                const Divider(indent: 56),
                _tile(
                  icon: Icons.cloud_off_outlined,
                  title: '清除云端数据（模拟）',
                  titleColor: Colors.red,
                  onTap: () => _clearCloud(context, controller),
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
                  icon: Icons.bug_report_outlined,
                  title: '调试日志',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const LogScreen()),
                  ),
                ),
                const Divider(indent: 56),
                const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('版本'),
                  trailing: Text('0.1.0+1',
                      style: TextStyle(color: Colors.grey)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.logout_outlined, color: Colors.red),
              title: const Text('退出登录',
                  style: TextStyle(color: Colors.red)),
              onTap: () async {
                final bool? ok =
                    await _confirm(context, '退出登录', '确定要退出登录吗？');
                if (ok != true || !context.mounted) return;
                await settings.logout();
                if (!context.mounted) return;
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                  (route) => false,
                );
              },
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
      child: Text(text,
          style: const TextStyle(fontSize: 13, color: Colors.grey)),
    );
  }

  Widget _tile({
    required IconData icon,
    required String title,
    String? trailingText,
    Color? titleColor,
    VoidCallback? onTap,
  }) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title,
          style: titleColor != null ? TextStyle(color: titleColor) : null),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailingText != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(trailingText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.grey, fontSize: 13)),
            ),
          const Icon(Icons.chevron_right, color: Colors.grey),
        ],
      ),
      onTap: onTap,
    );
  }

  String _fmt(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  Future<bool?> _confirm(BuildContext context, String title, String content) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => GlassAlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Future<void> _editText(
    BuildContext context, {
    required String title,
    required String initial,
    required Future<void> Function(String) onSave,
  }) async {
    final controller = TextEditingController(text: initial);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassAlertDialog(
        title: Text(title),
        content: TextField(controller: controller, autofocus: true),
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
        title: const Text('修改密码（模拟）'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
              child: const Text('确定')),
        ],
      ),
    );
    if (!context.mounted) return;
    if (ok == true) {
      if (oldController.text.isEmpty || newController.text.length < 6) {
        Toast.warning(context, '新密码至少 6 位（模拟校验）');
      } else {
        Toast.success(context, '密码已修改（本地模拟）');
      }
    }
    oldController.dispose();
    newController.dispose();
  }

  Future<void> _pickTheme(BuildContext context, AppSettings settings) async {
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
              child: Text('选择主题',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            for (final mode in AppThemeMode.values)
              ListTile(
                leading: Icon(
                  mode == AppThemeMode.system
                      ? Icons.brightness_auto_outlined
                      : mode.isGlass
                          ? Icons.blur_on_outlined
                          : (mode == AppThemeMode.dark
                              ? Icons.dark_mode_outlined
                              : Icons.light_mode_outlined),
                ),
                title: Text(mode.label),
                trailing: settings.themeMode == mode
                    ? const Icon(Icons.check)
                    : null,
                onTap: () {
                  settings.setThemeMode(mode);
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
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            ListTile(
              leading: const Icon(Icons.crop_square_outlined),
              title: const Text('方形'),
              trailing:
                  !settings.avatarCircle ? const Icon(Icons.check) : null,
              onTap: () {
                settings.setAvatarCircle(false);
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              leading: const Icon(Icons.circle_outlined),
              title: const Text('圆形'),
              trailing:
                  settings.avatarCircle ? const Icon(Icons.check) : null,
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

  Future<void> _clearCloud(
      BuildContext context, HomeController controller) async {
    final passwordController = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassAlertDialog(
        title: const Text('清除云端数据（模拟）'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('此操作为模拟，不会真正删除云端数据。请输入密码确认：'),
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
            child: const Text('清除', style: TextStyle(color: Colors.red)),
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
