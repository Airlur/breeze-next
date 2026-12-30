import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';

import '../../platform/io_shim.dart';
import '../../platform/web_device.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../../utils/logger.dart';
import '../../models/device.dart';
import '../../models/message.dart';
import './db_service.dart';

/// 本地存储：本机设备信息、文件目录、缓存清理、模拟设备种子
class StorageService {
  static final StorageService _instance = StorageService._internal();
  factory StorageService() => _instance;
  StorageService._internal();

  static const String _deviceIdKey = 'device_id';
  static const String _deviceNameKey = 'device_name';
  final DBService _db = DBService();

  Future<Directory> get filesDir async {
    final dir = Directory('${await appDocumentsPath()}/files');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<String> getDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    String? deviceId = prefs.getString(_deviceIdKey);
    if (deviceId == null || deviceId.isEmpty) {
      deviceId = await _generateDeviceId();
      await prefs.setString(_deviceIdKey, deviceId);
    }
    return deviceId;
  }

  Future<String> getDeviceName() async {
    final prefs = await SharedPreferences.getInstance();
    String? deviceName = prefs.getString(_deviceNameKey);
    if (deviceName == null || deviceName.isEmpty) {
      deviceName = await _generateDeviceName();
      await prefs.setString(_deviceNameKey, deviceName);
    }
    return deviceName;
  }

  /// 初始化本机设备记录 + 模拟种子设备（仅首次，无其他设备时）
  Future<void> initLocalDevice() async {
    try {
      final deviceId = await getDeviceId();
      final deviceName = await getDeviceName();
      final existing = await _db.getDevice(deviceId);
      if (kIsWeb) {
        // Web 本机设备：类别 Web，按 UA 识别手机/平板/电脑浏览器 + 浏览器 logo
        final WebDeviceInfo web = await _webDeviceInfo();
        final String name =
            deviceName == '本机设备' ? web.deviceName : deviceName;
        if (name != deviceName) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_deviceNameKey, name);
        }
        await _db.insertDevice(Device(
          id: existing?.id ?? const Uuid().v4(),
          deviceId: deviceId,
          deviceName: name,
          deviceType: web.deviceType,
          category: web.category,
          avatar: _webAvatar(existing?.avatar, web),
          isMaster: true,
          isOnline: true,
          lastActive: DateTime.now(),
          createdAt: existing?.createdAt,
        ));
      } else if (existing != null) {
        await _db.insertDevice(existing.copyWith(
          isOnline: true,
          lastActive: DateTime.now(),
        ));
      } else {
        await _db.insertDevice(Device(
          id: const Uuid().v4(),
          deviceId: deviceId,
          deviceName: deviceName,
          deviceType: Platform.isAndroid
              ? 'android'
              : (Platform.isIOS ? 'ios' : 'desktop'),
          isMaster: true,
          isOnline: true,
          lastActive: DateTime.now(),
        ));
      }
      await seedSimulatedDevices();
      await seedSimulatedMessages();
    } catch (e, stackTrace) {
      AppLogger.error('初始化设备信息失败', e, stackTrace);
    }
  }

  /// 模拟设备种子数据（明确标注模拟，在线状态为模拟）
  Future<void> seedSimulatedDevices() async {
    final devices = await _db.getAllDevices();
    final bool hasSimulated =
        devices.any((d) => d.deviceId.startsWith('sim-'));
    if (hasSimulated) return;
    final now = DateTime.now();
    final seeds = <Device>[
      Device(
        id: const Uuid().v4(),
        deviceId: 'sim-windows-pc',
        deviceName: 'Windows 电脑',
        deviceType: 'windows',
        category: '电脑',
        avatar: 'windows',
        isOnline: true,
        lastActive: now,
      ),
      Device(
        id: const Uuid().v4(),
        deviceId: 'sim-macbook',
        deviceName: 'MacBook Pro',
        deviceType: 'macos',
        category: '电脑',
        avatar: 'macos',
        isOnline: false,
        lastActive: now.subtract(const Duration(hours: 3)),
      ),
      Device(
        id: const Uuid().v4(),
        deviceId: 'sim-tablet',
        deviceName: 'iPad',
        deviceType: 'tablet',
        category: '平板',
        avatar: 'apple',
        isOnline: true,
        lastActive: now.subtract(const Duration(minutes: 12)),
      ),
    ];
    for (final d in seeds) {
      await _db.insertDevice(d, ignoreConflict: true);
    }
  }

  /// 模拟设备种子消息（块5）：其他模拟设备发的左对齐灰气泡，
  /// 用来测多设备瀑布流；内容明确标注模拟，不伪造真实同步。
  /// 只种一次（SharedPreferences 标记），用户删掉后不会复活。
  Future<void> seedSimulatedMessages() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('sim_messages_seeded_v1') == true) return;
    final devices = await _db.getAllDevices();
    final Set<String> simIds = devices
        .where((d) => d.deviceId.startsWith('sim-'))
        .map((d) => d.deviceId)
        .toSet();
    if (simIds.isEmpty) return;
    final DateTime now = DateTime.now();
    final List<(String, String, Duration)> seeds = [
      (
        'sim-macbook',
        '这条来自 MacBook Pro，多设备消息排在一起就是这个效果。',
        const Duration(hours: 3, minutes: 12),
      ),
      (
        'sim-windows-pc',
        'Windows 电脑发来的，左对齐气泡就是其他设备的样子。',
        const Duration(hours: 2, minutes: 5),
      ),
      (
        'sim-tablet',
        'iPad 也来一条，同步接入后这里会是真设备消息。',
        const Duration(minutes: 38),
      ),
      (
        'sim-windows-pc',
        '长按我的头像可以 @ 这台设备，双击头像只看这台设备的消息。',
        const Duration(minutes: 9),
      ),
    ];
    int i = 0;
    for (final (String deviceId, String content, Duration ago) in seeds) {
      i++;
      if (!simIds.contains(deviceId)) continue;
      await _db.insertMessage(
        Message(
          id: 'sim-msg-$i',
          content: content,
          type: 'text',
          senderDeviceId: deviceId,
          timestamp: now.subtract(ago),
          createdAt: now.subtract(ago),
        ),
        ignoreConflict: true,
      );
    }
    await prefs.setBool('sim_messages_seeded_v1', true);
  }

  /// 把外部文件复制进应用文件目录，返回新路径（重名自动加后缀）
  Future<String> saveFile(File file, String filename) async {
    final dir = await filesDir;
    String target = '${dir.path}/$filename';
    if (await File(target).exists() &&
        File(target).absolute.path != file.absolute.path) {
      final int dot = filename.lastIndexOf('.');
      final String base = dot > 0 ? filename.substring(0, dot) : filename;
      final String ext = dot > 0 ? filename.substring(dot) : '';
      target =
          '${dir.path}/${base}_${DateTime.now().millisecondsSinceEpoch}$ext';
    }
    if (File(target).absolute.path == file.absolute.path) return target;
    await file.copy(target);
    return target;
  }

  Future<void> deleteFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (e) {
      AppLogger.error('删除本地文件失败', e);
    }
  }

  /// 本地文件总大小（真实统计）
  Future<int> localFilesSize() async {
    int total = 0;
    try {
      final dir = await filesDir;
      await for (final entity in dir.list()) {
        if (entity is File) total += await entity.length();
      }
    } catch (e) {
      AppLogger.error('统计本地文件大小失败', e);
    }
    return total;
  }

  /// 缓存大小（临时目录真实统计，设置页「清除本地缓存」行尾展示）
  Future<int> cacheSize() async {
    int total = 0;
    try {
      final temp = Directory(await appTempPath());
      await for (final entity in temp.list(recursive: true)) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {
            // 单个文件统计失败不影响整体
          }
        }
      }
    } catch (e) {
      AppLogger.error('统计缓存大小失败', e);
    }
    return total;
  }

  /// 清除缓存：删除临时目录内容（真实），返回释放字节数
  Future<int> clearCache() async {
    int freed = 0;
    try {
      final temp = Directory(await appTempPath());
      await for (final entity in temp.list()) {
        try {
          if (entity is File) {
            freed += await entity.length();
            await entity.delete();
          } else if (entity is Directory) {
            await entity.delete(recursive: true);
          }
        } catch (_) {
          // 单个文件删除失败不影响整体
        }
      }
    } catch (e) {
      AppLogger.error('清除缓存失败', e);
    }
    return freed;
  }

  /// Web UA 识别（device_info_plus 提供 UA 与触摸点数）。
  Future<WebDeviceInfo> _webDeviceInfo() async {
    try {
      final info = await DeviceInfoPlugin().webBrowserInfo;
      return parseWebUserAgent(info.userAgent,
          maxTouchPoints: info.maxTouchPoints ?? 0);
    } catch (e) {
      AppLogger.error('获取 Web 设备信息失败', e);
      return parseWebUserAgent(null);
    }
  }

  /// Web 头像：用户自选的浏览器 logo / 自定义图片保留，其余用当前浏览器 logo。
  String _webAvatar(String? existing, WebDeviceInfo web) {
    const Set<String> browsers = {
      'chrome', 'safari', 'edge', 'firefox', 'opera', 'brave'
    };
    if (existing != null &&
        existing.isNotEmpty &&
        (browsers.contains(existing) || existing.contains('/'))) {
      return existing;
    }
    return web.browserKey;
  }

  Future<String> _generateDeviceId() async {
    if (kIsWeb) return 'web_${const Uuid().v4()}';
    try {
      final deviceInfo = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final info = await deviceInfo.androidInfo;
        if (info.id.isNotEmpty) return info.id;
      } else if (Platform.isIOS) {
        final info = await deviceInfo.iosInfo;
        if (info.identifierForVendor != null) {
          return info.identifierForVendor!;
        }
      }
    } catch (e) {
      AppLogger.error('获取设备ID失败', e);
    }
    return 'device_${const Uuid().v4()}';
  }

  Future<String> _generateDeviceName() async {
    if (kIsWeb) return (await _webDeviceInfo()).deviceName;
    try {
      final deviceInfo = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final info = await deviceInfo.androidInfo;
        final String brand = info.brand.trim();
        final String model = info.model.trim();
        if (model.isNotEmpty) {
          return brand.isEmpty ? model : '$brand $model';
        }
        return 'Android 手机';
      } else if (Platform.isIOS) {
        final info = await deviceInfo.iosInfo;
        return info.name.isNotEmpty ? info.name : 'iPhone';
      }
    } catch (e) {
      AppLogger.error('获取设备名称失败', e);
    }
    return '本机设备';
  }
}
