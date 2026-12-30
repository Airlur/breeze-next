import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../../utils/logger.dart';
import '../../models/device.dart';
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
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/files');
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
      if (existing != null) {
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
        deviceName: 'Windows 电脑（模拟）',
        deviceType: 'windows',
        isOnline: true,
        lastActive: now,
      ),
      Device(
        id: const Uuid().v4(),
        deviceId: 'sim-macbook',
        deviceName: 'MacBook（模拟）',
        deviceType: 'macos',
        isOnline: false,
        lastActive: now.subtract(const Duration(hours: 3)),
      ),
      Device(
        id: const Uuid().v4(),
        deviceId: 'sim-tablet',
        deviceName: '平板（模拟）',
        deviceType: 'android',
        isOnline: true,
        lastActive: now.subtract(const Duration(minutes: 12)),
      ),
    ];
    for (final d in seeds) {
      await _db.insertDevice(d, ignoreConflict: true);
    }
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
      final temp = await getTemporaryDirectory();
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
      final temp = await getTemporaryDirectory();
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

  Future<String> _generateDeviceId() async {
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
