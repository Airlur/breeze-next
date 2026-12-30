import 'package:flutter/material.dart';
import '../../config/theme.dart';
import 'package:provider/provider.dart';
import '../../models/device.dart';
import '../../services/local/app_settings.dart';
import '../../widgets/common/toast.dart';
import '../home/home_controller.dart';

/// 设备管理：本地设备表 + 模拟种子设备，在线状态为模拟
class DeviceManagementScreen extends StatelessWidget {
  const DeviceManagementScreen({super.key});

  IconData _iconFor(String type) {
    switch (type) {
      case 'android':
        return Icons.phone_android_outlined;
      case 'ios':
        return Icons.phone_iphone_outlined;
      case 'windows':
        return Icons.laptop_windows_outlined;
      case 'macos':
        return Icons.laptop_mac_outlined;
      default:
        return Icons.devices_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<HomeController>();
    final settings = context.watch<AppSettings>();
    final bool circle = settings.avatarCircle;
    return Scaffold(
      appBar: AppBar(title: const Text('设备管理')),
      body: controller.devices.isEmpty
          ? const Center(child: Text('暂无设备'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    '在线状态为模拟显示，服务器接入后将实时同步',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
                Card(
                  margin: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (int i = 0; i < controller.devices.length; i++) ...[
                        if (i > 0) const Divider(indent: 72),
                        _tile(context, controller, controller.devices[i], circle),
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
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(circle ? 22 : 12),
            ),
            child: Icon(_iconFor(device.deviceType),
                color: Colors.white, size: 22),
          ),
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
      title: Text(isSelf ? '${device.deviceName}（本机）' : device.deviceName),
      subtitle: Text(
        device.isOnline
            ? '在线（模拟）'
            : '离线（模拟）${device.lastActive != null ? ' · 最后活跃 ${_fmt(device.lastActive!)}' : ''}',
      ),
      trailing: isSelf
          ? null
          : IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              tooltip: '移除设备',
              onPressed: () async {
                final bool? ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => GlassAlertDialog(
                    title: const Text('移除设备'),
                    content: Text('确定移除「${device.deviceName}」吗？'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('移除',
                            style: TextStyle(color: Colors.red)),
                      ),
                    ],
                  ),
                );
                if (ok != true || !context.mounted) return;
                await controller.removeDevice(device);
                if (!context.mounted) return;
                // 若移除的是当前目标设备，重置为全部
                final settings = context.read<AppSettings>();
                if (settings.targetDeviceId == device.deviceId) {
                  await settings.setTargetDevice(null);
                }
                if (context.mounted) Toast.success(context, '设备已移除');
              },
            ),
    );
  }

  String _fmt(DateTime d) =>
      '${d.month}月${d.day}日 ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
