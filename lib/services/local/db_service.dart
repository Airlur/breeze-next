import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../../models/message.dart';
import '../../models/file.dart';
import '../../models/device.dart';
import '../../utils/logger.dart';

/// SQLite 本地数据库：messages / files / devices 三表
class DBService {
  static final DBService _instance = DBService._internal();
  factory DBService() => _instance;
  DBService._internal();

  static Database? _db;
  static const String dbName = 'chat.db';
  static const int dbVersion = 4;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDB();
    return _db!;
  }

  Future<Database> _initDB() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, dbName);
    return openDatabase(
      path,
      version: dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE messages (
            id TEXT PRIMARY KEY,
            content TEXT NOT NULL,
            type TEXT NOT NULL,
            sender_device_id TEXT NOT NULL,
            target_device_id TEXT,
            timestamp INTEGER NOT NULL,
            is_encrypted INTEGER NOT NULL DEFAULT 0,
            is_edited INTEGER NOT NULL DEFAULT 0,
            is_deleted INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE files (
            id TEXT PRIMARY KEY,
            url TEXT NOT NULL,
            filename TEXT NOT NULL,
            size INTEGER NOT NULL,
            mime_type TEXT NOT NULL,
            uploaded_by TEXT NOT NULL,
            created_at TEXT NOT NULL,
            duration_seconds INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE devices (
            id TEXT PRIMARY KEY,
            device_id TEXT NOT NULL,
            device_name TEXT NOT NULL,
            device_type TEXT NOT NULL,
            category TEXT NOT NULL DEFAULT '手机',
            avatar TEXT,
            is_master INTEGER NOT NULL DEFAULT 0,
            is_online INTEGER NOT NULL DEFAULT 0,
            last_active TEXT,
            created_at TEXT NOT NULL
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        // v1 -> v2：新增 target_device_id / is_online，容错处理已存在列
        if (oldVersion < 2) {
          try {
            await db.execute(
                'ALTER TABLE messages ADD COLUMN target_device_id TEXT');
          } catch (e) {
            AppLogger.warning('迁移 messages.target_device_id 跳过: $e');
          }
          try {
            await db.execute(
                'ALTER TABLE devices ADD COLUMN is_online INTEGER NOT NULL DEFAULT 0');
          } catch (e) {
            AppLogger.warning('迁移 devices.is_online 跳过: $e');
          }
        }
        if (oldVersion < 4) {
          for (final sql in [
            "ALTER TABLE devices ADD COLUMN category TEXT NOT NULL DEFAULT '手机'",
            'ALTER TABLE devices ADD COLUMN avatar TEXT',
          ]) {
            try { await db.execute(sql); } catch (e) { AppLogger.warning('迁移 devices 列跳过: $e'); }
          }
          // 去重：同一 device_id 保留本机(is_master)优先、其次最早一条
          await db.execute('''
            DELETE FROM devices WHERE id NOT IN (
              SELECT id FROM devices d WHERE NOT EXISTS (
                SELECT 1 FROM devices o WHERE o.device_id = d.device_id
                AND (o.is_master > d.is_master OR (o.is_master = d.is_master AND o.created_at < d.created_at))
              )
            )
          ''');
          try {
            await db.execute('CREATE UNIQUE INDEX idx_devices_device_id ON devices(device_id)');
          } catch (e) { AppLogger.warning('devices 唯一索引跳过: $e'); }
        }
        // v2 -> v3：files.duration_seconds（语音时长，块5）
        if (oldVersion < 3) {
          try {
            await db.execute(
                'ALTER TABLE files ADD COLUMN duration_seconds INTEGER');
          } catch (e) {
            AppLogger.warning('迁移 files.duration_seconds 跳过: $e');
          }
        }
      },
    );
  }

  // ---------- 消息 ----------
  Future<void> insertMessage(Message message,
      {bool ignoreConflict = false}) async {
    final db = await database;
    await db.insert(
      'messages',
      message.toMap(),
      conflictAlgorithm:
          ignoreConflict ? ConflictAlgorithm.ignore : ConflictAlgorithm.replace,
    );
  }

  Future<List<Message>> getAllMessages() async {
    final db = await database;
    final maps = await db.query('messages', orderBy: 'timestamp ASC');
    return maps.map(Message.fromMap).toList();
  }

  Future<void> deleteMessage(String id) async {
    final db = await database;
    await db.delete('messages', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updateMessage(Message message) async {
    final db = await database;
    await db.update('messages', message.toMap(),
        where: 'id = ?', whereArgs: [message.id]);
  }

  Future<void> clearAllMessages() async {
    final db = await database;
    await db.delete('messages');
  }

  // ---------- 文件 ----------
  Future<void> insertFile(FileModel file, {bool ignoreConflict = false}) async {
    final db = await database;
    await db.insert(
      'files',
      file.toMap(),
      conflictAlgorithm:
          ignoreConflict ? ConflictAlgorithm.ignore : ConflictAlgorithm.replace,
    );
  }

  Future<FileModel?> getFile(String id) async {
    final db = await database;
    final maps = await db.query('files', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return FileModel.fromMap(maps.first);
  }

  Future<List<FileModel>> getAllFiles() async {
    final db = await database;
    final maps = await db.query('files', orderBy: 'created_at DESC');
    return maps.map(FileModel.fromMap).toList();
  }

  Future<void> deleteFile(String id) async {
    final db = await database;
    await db.delete('files', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearAllFiles() async {
    final db = await database;
    await db.delete('files');
  }

  // ---------- 设备 ----------
  Future<void> insertDevice(Device device, {bool ignoreConflict = false}) async {
    final db = await database;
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
      await db.update('devices', merged.toMap(),
          where: 'id = ?', whereArgs: [existing.id]);
      return;
    }
    await db.insert(
      'devices',
      device.toMap(),
      conflictAlgorithm:
          ignoreConflict ? ConflictAlgorithm.ignore : ConflictAlgorithm.replace,
    );
  }

  Future<Device?> getDevice(String deviceId) async {
    final db = await database;
    final maps =
        await db.query('devices', where: 'device_id = ?', whereArgs: [deviceId]);
    if (maps.isEmpty) return null;
    return Device.fromMap(maps.first);
  }

  Future<List<Device>> getAllDevices() async {
    final db = await database;
    final maps = await db.query('devices', orderBy: 'created_at ASC');
    return maps.map(Device.fromMap).toList();
  }

  Future<void> deleteDevice(String id) async {
    final db = await database;
    await db.delete('devices', where: 'id = ?', whereArgs: [id]);
  }

  /// 清除某台设备的全部消息记录（发送或定向到该设备的），返回删除条数。
  /// 只清记录，不删设备本身（移除设备走 deleteDevice）。
  Future<int> clearDeviceRecords(String deviceId) async {
    final db = await database;
    return db.delete(
      'messages',
      where: 'sender_device_id = ? OR target_device_id = ?',
      whereArgs: [deviceId, deviceId],
    );
  }
}
