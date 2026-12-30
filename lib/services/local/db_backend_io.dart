import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../../utils/logger.dart';

/// 原生后端：sqflite 三表（messages / files / devices），迁移逻辑不变。
class DbBackend {
  static Database? _db;
  static const String dbName = 'chat.db';
  static const int dbVersion = 4;

  Future<Database> get _database async {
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
            try {
              await db.execute(sql);
            } catch (e) {
              AppLogger.warning('迁移 devices 列跳过: $e');
            }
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
            await db.execute(
                'CREATE UNIQUE INDEX idx_devices_device_id ON devices(device_id)');
          } catch (e) {
            AppLogger.warning('devices 唯一索引跳过: $e');
          }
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

  Future<void> insert(String table, Map<String, Object?> row,
      {bool ignoreConflict = false}) async {
    final db = await _database;
    await db.insert(
      table,
      row,
      conflictAlgorithm:
          ignoreConflict ? ConflictAlgorithm.ignore : ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> query(String table,
      {String? whereColumn, Object? whereValue, String? orderBy}) async {
    final db = await _database;
    return db.query(
      table,
      where: whereColumn == null ? null : '$whereColumn = ?',
      whereArgs: whereColumn == null ? null : [whereValue],
      orderBy: orderBy,
    );
  }

  Future<void> update(String table, Map<String, Object?> row,
      String whereColumn, Object whereValue) async {
    final db = await _database;
    await db.update(table, row, where: '$whereColumn = ?', whereArgs: [whereValue]);
  }

  Future<int> delete(String table,
      {String? whereColumn, Object? whereValue}) async {
    final db = await _database;
    return db.delete(
      table,
      where: whereColumn == null ? null : '$whereColumn = ?',
      whereArgs: whereColumn == null ? null : [whereValue],
    );
  }

  /// 任一列等于 value 即删除（清除某设备记录 sender/target 两列）。
  Future<int> deleteWhereAny(
      String table, List<String> columns, Object value) async {
    final db = await _database;
    return db.delete(
      table,
      where: columns.map((c) => '$c = ?').join(' OR '),
      whereArgs: List<Object>.filled(columns.length, value),
    );
  }
}
