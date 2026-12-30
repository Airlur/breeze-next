import '../../models/message.dart';
import '../../models/file.dart';
import '../../models/device.dart';
import 'db_backend.dart';

/// 本地数据库：messages / files / devices 三表。
/// 原生走 sqflite，Web 走 SharedPreferences JSON 降级（见 db_backend）。
class DBService {
  static final DBService _instance = DBService._internal();
  factory DBService() => _instance;
  DBService._internal();

  /// 测试注入用（子类覆写 CRUD，不走真实后端）。
  DBService.forTest();

  final DbBackend _backend = DbBackend();

  // ---------- 消息 ----------
  Future<void> insertMessage(Message message,
      {bool ignoreConflict = false}) {
    return _backend.insert('messages', message.toMap(),
        ignoreConflict: ignoreConflict);
  }

  Future<List<Message>> getAllMessages() async {
    final maps = await _backend.query('messages', orderBy: 'timestamp ASC');
    return maps.map(Message.fromMap).toList();
  }

  Future<void> deleteMessage(String id) {
    return _backend.delete('messages', whereColumn: 'id', whereValue: id);
  }

  Future<void> updateMessage(Message message) {
    return _backend.update('messages', message.toMap(), 'id', message.id);
  }

  Future<void> clearAllMessages() => _backend.delete('messages');

  // ---------- 文件 ----------
  Future<void> insertFile(FileModel file, {bool ignoreConflict = false}) {
    return _backend.insert('files', file.toMap(),
        ignoreConflict: ignoreConflict);
  }

  Future<FileModel?> getFile(String id) async {
    final maps =
        await _backend.query('files', whereColumn: 'id', whereValue: id);
    if (maps.isEmpty) return null;
    return FileModel.fromMap(maps.first);
  }

  Future<List<FileModel>> getAllFiles() async {
    final maps = await _backend.query('files', orderBy: 'created_at DESC');
    return maps.map(FileModel.fromMap).toList();
  }

  Future<void> deleteFile(String id) {
    return _backend.delete('files', whereColumn: 'id', whereValue: id);
  }

  Future<void> clearAllFiles() => _backend.delete('files');

  // ---------- 设备 ----------
  Future<void> insertDevice(Device device, {bool ignoreConflict = false}) async {
    final existing = await getDevice(device.deviceId);
    if (existing != null && existing.id != device.id) {
      // 同一 device_id 合并：保留已有 id 与本机标记，更新名称/类别/头像等
      final merged = Device(
        id: existing.id,
        deviceId: device.deviceId,
        deviceName: device.deviceName,
        deviceType: device.deviceType,
        category: device.category,
        avatar: device.avatar ?? existing.avatar,
        isMaster: existing.isMaster || device.isMaster,
        isOnline: device.isOnline,
        lastActive: device.lastActive ?? existing.lastActive,
        createdAt: existing.createdAt,
      );
      await _backend.update('devices', merged.toMap(), 'id', existing.id);
      return;
    }
    await _backend.insert('devices', device.toMap(),
        ignoreConflict: ignoreConflict);
  }

  Future<Device?> getDevice(String deviceId) async {
    final maps = await _backend.query('devices',
        whereColumn: 'device_id', whereValue: deviceId);
    if (maps.isEmpty) return null;
    return Device.fromMap(maps.first);
  }

  Future<List<Device>> getAllDevices() async {
    final maps = await _backend.query('devices', orderBy: 'created_at ASC');
    return maps.map(Device.fromMap).toList();
  }

  Future<void> deleteDevice(String id) {
    return _backend.delete('devices', whereColumn: 'id', whereValue: id);
  }

  /// 清除某台设备的全部消息记录（发送或定向到该设备的），返回删除条数。
  /// 只清记录，不删设备本身（移除设备走 deleteDevice）。
  Future<int> clearDeviceRecords(String deviceId) {
    return _backend.deleteWhereAny(
        'messages', ['sender_device_id', 'target_device_id'], deviceId);
  }
}
