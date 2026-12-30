import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Web 降级后端：三表存 SharedPreferences JSON（浏览器 localStorage），
/// 接口与 sqflite 后端一致；文件本体在内存文件系统，刷新后需重新导入。
class DbBackend {
  static const String _prefsKey = 'web_db_v1';
  static Map<String, List<Map<String, dynamic>>>? _tables;

  Future<Map<String, List<Map<String, dynamic>>>> get _store async {
    if (_tables != null) return _tables!;
    final prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(_prefsKey);
    final Map<String, List<Map<String, dynamic>>> tables = {
      'messages': [],
      'files': [],
      'devices': [],
    };
    if (raw != null && raw.isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final String name in tables.keys) {
            final dynamic rows = decoded[name];
            if (rows is List) {
              tables[name] = [
                for (final dynamic r in rows)
                  if (r is Map) Map<String, dynamic>.from(r),
              ];
            }
          }
        }
      } catch (_) {
        // 损坏的本地数据按空库处理，不阻塞预览启动
      }
    }
    _tables = tables;
    return tables;
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(_tables));
  }

  Future<void> insert(String table, Map<String, Object?> row,
      {bool ignoreConflict = false}) async {
    final rows = (await _store)[table]!;
    final int i = rows.indexWhere((r) => r['id'] == row['id']);
    if (i >= 0) {
      if (ignoreConflict) return;
      rows[i] = Map<String, dynamic>.from(row);
    } else {
      rows.add(Map<String, dynamic>.from(row));
    }
    await _save();
  }

  Future<List<Map<String, dynamic>>> query(String table,
      {String? whereColumn, Object? whereValue, String? orderBy}) async {
    List<Map<String, dynamic>> rows = [
      for (final r in (await _store)[table]!)
        if (whereColumn == null || r[whereColumn] == whereValue)
          Map<String, dynamic>.from(r),
    ];
    if (orderBy != null && orderBy.isNotEmpty) {
      final List<String> parts = orderBy.trim().split(RegExp(r'\s+'));
      final String column = parts.first;
      final bool desc = parts.length > 1 && parts[1].toUpperCase() == 'DESC';
      rows.sort((a, b) {
        final Object? av = a[column];
        final Object? bv = b[column];
        int cmp;
        if (av is num && bv is num) {
          cmp = av.compareTo(bv);
        } else {
          cmp = (av?.toString() ?? '').compareTo(bv?.toString() ?? '');
        }
        return desc ? -cmp : cmp;
      });
    }
    return rows;
  }

  Future<void> update(String table, Map<String, Object?> row,
      String whereColumn, Object whereValue) async {
    final rows = (await _store)[table]!;
    for (int i = 0; i < rows.length; i++) {
      if (rows[i][whereColumn] == whereValue) {
        rows[i] = Map<String, dynamic>.from(row);
      }
    }
    await _save();
  }

  Future<int> delete(String table,
      {String? whereColumn, Object? whereValue}) async {
    final rows = (await _store)[table]!;
    final int before = rows.length;
    rows.removeWhere(
        (r) => whereColumn == null || r[whereColumn] == whereValue);
    await _save();
    return before - rows.length;
  }

  Future<int> deleteWhereAny(
      String table, List<String> columns, Object value) async {
    final rows = (await _store)[table]!;
    final int before = rows.length;
    rows.removeWhere((r) => columns.any((c) => r[c] == value));
    await _save();
    return before - rows.length;
  }
}
