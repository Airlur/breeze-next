import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../models/device.dart';
import '../../platform/io_shim.dart';
import '../../platform/web_device.dart';

/// 设备类别：手机 / 电脑 / 平板 / Web（已去掉服务器）。
const List<String> deviceCategories = Device.categories;

/// 头像库一项：key 存入 Device.avatar，logo 为 assets/logos/<key>.svg
/// 真 logo（Simple Icons 开源图标，红米/iQOO/真我/Windows/Edge 为自备 SVG）。
class DeviceAvatarOption {
  final String key;
  final String label;
  const DeviceAvatarOption(this.key, this.label);

  String get asset => 'assets/logos/$key.svg';
}

/// 手机 / 平板共用品牌库。
const List<DeviceAvatarOption> brandAvatarLibrary = [
  DeviceAvatarOption('huawei', '华为'),
  DeviceAvatarOption('honor', '荣耀'),
  DeviceAvatarOption('xiaomi', '小米'),
  DeviceAvatarOption('redmi', '红米'),
  DeviceAvatarOption('oppo', 'OPPO'),
  DeviceAvatarOption('oneplus', '一加'),
  DeviceAvatarOption('vivo', 'vivo'),
  DeviceAvatarOption('iqoo', 'iQOO'),
  DeviceAvatarOption('samsung', '三星'),
  DeviceAvatarOption('apple', '苹果'),
  DeviceAvatarOption('meizu', '魅族'),
  DeviceAvatarOption('realme', '真我'),
];

/// 电脑系统库。
const List<DeviceAvatarOption> computerAvatarLibrary = [
  DeviceAvatarOption('windows', 'Windows'),
  DeviceAvatarOption('macos', 'macOS'),
  DeviceAvatarOption('linux', 'Linux'),
];

/// Web 浏览器库（副标题按形态显示手机/平板/电脑浏览器）。
const List<DeviceAvatarOption> webAvatarLibrary = [
  DeviceAvatarOption('chrome', 'Chrome'),
  DeviceAvatarOption('safari', 'Safari'),
  DeviceAvatarOption('edge', 'Edge'),
  DeviceAvatarOption('firefox', 'Firefox'),
  DeviceAvatarOption('opera', 'Opera'),
  DeviceAvatarOption('brave', 'Brave'),
];

/// 某类别的头像库；手机与平板共用品牌库（排序也共用一份）。
List<DeviceAvatarOption> avatarLibraryFor(String category) {
  switch (category) {
    case '电脑':
      return computerAvatarLibrary;
    case 'Web':
      return webAvatarLibrary;
    case '手机':
    case '平板':
    default:
      return brandAvatarLibrary;
  }
}

/// 头像库排序持久化 key（手机/平板共用 brand 一份）。
String avatarOrderKeyFor(String category) => switch (category) {
      '电脑' => 'avatar_order_computer',
      'Web' => 'avatar_order_web',
      _ => 'avatar_order_brand',
    };

/// 全部头像库（查 label / 是否库 key 用）。
const List<DeviceAvatarOption> deviceAvatarLibrary = [
  ...brandAvatarLibrary,
  ...computerAvatarLibrary,
  ...webAvatarLibrary,
  DeviceAvatarOption('android', 'Android'),
];

/// 旧版头像 key 的线性图标兜底（旧设备已选的头像继续显示，不进选择库）。
const Map<String, IconData> _legacyAvatarIcons = {
  'phone': Icons.smartphone_outlined,
  'iphone': Icons.phone_iphone_outlined,
  'laptop': Icons.laptop_outlined,
  'macbook': Icons.laptop_mac_outlined,
  'desktop': Icons.desktop_windows_outlined,
  'imac': Icons.desktop_mac_outlined,
  'tablet': Icons.tablet_outlined,
  'ipad': Icons.tablet_mac_outlined,
  'watch': Icons.watch_outlined,
  'router': Icons.router_outlined,
  'tv': Icons.tv_outlined,
};

/// 纯黑 logo：深色底上需反白，否则看不见。
const Set<String> _monoBlackLogos = {'honor', 'apple', 'macos', 'iqoo', 'x'};

/// logo SVG 展示（头像库与分享面板共用）。
class LogoSvg extends StatelessWidget {
  final String logoKey;
  final double size;
  const LogoSvg({super.key, required this.logoKey, required this.size});

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return SvgPicture.asset(
      'assets/logos/$logoKey.svg',
      width: size,
      height: size,
      fit: BoxFit.contain,
      colorFilter: dark && _monoBlackLogos.contains(logoKey)
          ? const ColorFilter.mode(Colors.white, BlendMode.srcIn)
          : null,
      placeholderBuilder: (_) => Icon(Icons.devices_outlined, size: size),
    );
  }
}

/// 设备副标题前缀：Web 显示手机/平板/电脑浏览器，其余显示类别。
String deviceCategoryLabel(Device device) =>
    device.category == 'Web' ? webSubtitleFor(device.deviceType) : device.category;

/// 设备头像：优先本地图片，其次头像库 logo，最后按类别+类型推导 logo/图标。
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

  /// 头像库 key 对应的选项；不是库 key 时返回 null。
  static DeviceAvatarOption? libraryOption(String? avatar) {
    if (avatar == null || avatar.isEmpty) return null;
    for (final option in deviceAvatarLibrary) {
      if (option.key == avatar) return option;
    }
    return null;
  }

  /// avatar 是否为本地图片路径（非空、不是库 key 也不是旧 key）。
  static bool isLocalPath(String? avatar) =>
      avatar != null &&
      avatar.isNotEmpty &&
      libraryOption(avatar) == null &&
      !_legacyAvatarIcons.containsKey(avatar);

  /// 未选头像时按类别+类型推导的 logo key；推导不出返回 null 走线性图标。
  static String? defaultLogoKey(Device device) {
    final String type = device.deviceType.toLowerCase();
    switch (device.category) {
      case '电脑':
        if (type.contains('mac')) return 'macos';
        if (type.contains('linux')) return 'linux';
        return 'windows';
      case 'Web':
        for (final option in webAvatarLibrary) {
          if (type.contains(option.key)) return option.key;
        }
        return 'chrome';
      case '平板':
        if (type.contains('ios') || type.contains('ipad')) return 'apple';
        return null;
      case '手机':
      default:
        if (type.contains('ios') || type.contains('iphone')) return 'apple';
        if (type.contains('android')) return 'android';
        return null;
    }
  }

  /// 类别兜底线性图标（无 logo 可推导时）。
  static IconData categoryIcon(Device device) {
    switch (device.category) {
      case '电脑':
        return Icons.laptop_outlined;
      case '平板':
        return Icons.tablet_outlined;
      case 'Web':
        return Icons.language_outlined;
      case '手机':
      default:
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
      child = Image(
        image: localImageProvider(path),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _fallback(context, dark),
      );
    } else {
      child = _fallback(context, dark);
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

  Widget _fallback(BuildContext context, bool dark) {
    final DeviceAvatarOption? option = libraryOption(device.avatar);
    final String? logoKey = option?.key ?? defaultLogoKey(device);
    if (logoKey != null) {
      return Center(child: LogoSvg(logoKey: logoKey, size: size * 0.62));
    }
    final IconData icon =
        _legacyAvatarIcons[device.avatar] ?? categoryIcon(device);
    return Icon(
      icon,
      size: size * 0.55,
      color: dark ? const Color(0xFFD1D1D6) : const Color(0xFF3A3A3C),
    );
  }
}
