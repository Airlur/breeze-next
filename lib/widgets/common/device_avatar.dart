import 'dart:io';

import 'package:flutter/material.dart';

import '../../models/device.dart';

/// 设备类别（与 Device.category 的取值一致，模型字段由子任务 C 添加：
/// `String category` 默认「手机」、`String? avatar` 存头像库 key 或本地路径）。
const List<String> deviceCategories = ['手机', '电脑', '平板', '服务器'];

/// 头像库一项：key 存入 Device.avatar，label 供选择界面展示。
class DeviceAvatarOption {
  final String key;
  final String label;
  final IconData icon;
  const DeviceAvatarOption(this.key, this.label, this.icon);
}

/// 内置头像库：系统/品牌风格线性图标，克制单色，不做彩色拼贴。
const List<DeviceAvatarOption> deviceAvatarLibrary = [
  DeviceAvatarOption('phone', '手机', Icons.smartphone_outlined),
  DeviceAvatarOption('android', 'Android', Icons.android),
  DeviceAvatarOption('iphone', 'iPhone', Icons.phone_iphone_outlined),
  DeviceAvatarOption('laptop', '笔记本', Icons.laptop_outlined),
  DeviceAvatarOption('windows', 'Windows', Icons.laptop_windows_outlined),
  DeviceAvatarOption('macbook', 'MacBook', Icons.laptop_mac_outlined),
  DeviceAvatarOption('desktop', '台式机', Icons.desktop_windows_outlined),
  DeviceAvatarOption('imac', 'iMac', Icons.desktop_mac_outlined),
  DeviceAvatarOption('tablet', '平板', Icons.tablet_outlined),
  DeviceAvatarOption('ipad', 'iPad', Icons.tablet_mac_outlined),
  DeviceAvatarOption('server', '服务器', Icons.dns_outlined),
  DeviceAvatarOption('watch', '手表', Icons.watch_outlined),
  DeviceAvatarOption('router', '路由器', Icons.router_outlined),
  DeviceAvatarOption('tv', '电视', Icons.tv_outlined),
];

/// 设备头像：优先本地图片，其次头像库图标，最后按类别（结合系统类型）兜底。
///
/// - `device.avatar` 为头像库 key 时显示对应图标；
/// - 为本地路径（非库 key 的非空字符串）时显示图片，文件缺失回退图标；
/// - 为空/null 时按 `device.category` 显示类别图标，
///   手机/电脑再结合 `device.deviceType` 区分 Android/iPhone/Windows/Mac。
class DeviceAvatar extends StatelessWidget {
  final Device device;
  final double size;

  /// true 圆形，false 圆角方形（默认，与设置「设备图标形状」对应）。
  final bool circle;

  const DeviceAvatar({
    super.key,
    required this.device,
    this.size = 40,
    this.circle = false,
  });

  /// 头像库 key 对应的图标；不是库 key 时返回 null。
  static IconData? libraryIcon(String? avatar) {
    if (avatar == null || avatar.isEmpty) return null;
    for (final option in deviceAvatarLibrary) {
      if (option.key == avatar) return option.icon;
    }
    return null;
  }

  /// avatar 是否为本地图片路径（非空且不是头像库 key）。
  static bool isLocalPath(String? avatar) =>
      avatar != null && avatar.isNotEmpty && libraryIcon(avatar) == null;

  /// 类别兜底图标：类别决定大类，系统类型决定品牌风格。
  static IconData categoryIcon(Device device) {
    final String type = device.deviceType.toLowerCase();
    switch (device.category) {
      case '电脑':
      case 'computer':
      case 'desktop':
      case 'laptop':
        if (type.contains('mac')) return Icons.laptop_mac_outlined;
        if (type.contains('windows') || type.contains('win')) {
          return Icons.laptop_windows_outlined;
        }
        return Icons.laptop_outlined;
      case '平板':
      case 'tablet':
        if (type.contains('ios') || type.contains('ipad')) {
          return Icons.tablet_mac_outlined;
        }
        return Icons.tablet_outlined;
      case '服务器':
      case 'server':
        return Icons.dns_outlined;
      case '手机':
      case 'phone':
      default:
        if (type.contains('ios') || type.contains('iphone')) {
          return Icons.phone_iphone_outlined;
        }
        if (type.contains('android')) return Icons.phone_android_outlined;
        if (type.contains('mac')) return Icons.laptop_mac_outlined;
        if (type.contains('windows') || type.contains('win')) {
          return Icons.laptop_windows_outlined;
        }
        return Icons.smartphone_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final double radius = circle ? size / 2 : size * 0.28;
    final String? avatar = device.avatar;

    Widget child;
    if (isLocalPath(avatar)) {
      final String path = avatar!.startsWith('file://')
          ? Uri.parse(avatar).toFilePath()
          : avatar;
      child = Image.file(
        File(path),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _icon(context, dark),
      );
    } else {
      child = _icon(context, dark);
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        // 克制中性底：浅色浅灰、深色深灰，不随类别变色。
        color: dark ? const Color(0xFF2C2C2E) : const Color(0xFFF0F0F3),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.06),
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: child,
      ),
    );
  }

  Widget _icon(BuildContext context, bool dark) {
    final IconData icon =
        libraryIcon(device.avatar) ?? categoryIcon(device);
    return Icon(
      icon,
      size: size * 0.55,
      color: dark ? const Color(0xFFD1D1D6) : const Color(0xFF3A3A3C),
    );
  }
}
