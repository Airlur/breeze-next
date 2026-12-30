import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/device.dart';
import '../../models/file.dart';
import '../../models/message.dart';
import '../../utils/logger.dart';
import 'db_service.dart';

/// 数据导出 / 导入（JSON，含 messages / files / devices）
class DataService {
  final DBService _db = DBService();

  /// 待导出条数（导出确认弹窗展示）
  Future<({int messages, int files, int devices})> counts() async {
    final messages = await _db.getAllMessages();
    final files = await _db.getAllFiles();
    final devices = await _db.getAllDevices();
    return (
      messages: messages.length,
      files: files.length,
      devices: devices.length
    );
  }

  String _dateTag(DateTime now) =>
      '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';

  /// 下一个导出文件名 backup_日期_流水号.json（流水号按日递增、持久化，不重名）
  Future<String> peekExportFileName() async {
    final prefs = await SharedPreferences.getInstance();
    final String tag = _dateTag(DateTime.now());
    final int next = (prefs.getInt('export_serial_$tag') ?? 0) + 1;
    return 'backup_${tag}_${next.toString().padLeft(3, '0')}.json';
  }

  /// 生成导出 JSON 文件（不调系统分享，分享走 App 内面板），返回文件路径
  Future<String> createExportFile() async {
    final messages = await _db.getAllMessages();
    final files = await _db.getAllFiles();
    final devices = await _db.getAllDevices();
    final data = <String, dynamic>{
      'app': 'breeze-next',
      'version': 1,
      'exported_at': DateTime.now().toIso8601String(),
      'messages': messages.map((m) => m.toMap()).toList(),
      'files': files.map((f) => f.toMap()).toList(),
      'devices': devices.map((d) => d.toMap()).toList(),
    };
    final docs = await getApplicationDocumentsDirectory();
    final prefs = await SharedPreferences.getInstance();
    final String tag = _dateTag(DateTime.now());
    int serial = (prefs.getInt('export_serial_$tag') ?? 0) + 1;
    File file;
    while (true) {
      file = File(
          '${docs.path}/backup_${tag}_${serial.toString().padLeft(3, '0')}.json');
      if (!await file.exists()) break;
      serial++;
    }
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
    await prefs.setInt('export_serial_$tag', serial);
    AppLogger.info('导出 JSON 完成：${file.path}');
    return file.path;
  }

  /// 选择 JSON 文件导入（追加，冲突忽略），返回导入条数，取消返回 -1
  Future<int> importJson() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (result == null || result.files.isEmpty) return -1;
    final String? path = result.files.first.path;
    if (path == null) return -1;
    final String text = await File(path).readAsString();
    final dynamic decoded = jsonDecode(text);
    if (decoded is! Map) throw const FormatException('JSON 格式不正确');
    final Map<String, dynamic> data = Map<String, dynamic>.from(decoded);
    int count = 0;

    final dynamic devices = data['devices'];
    if (devices is List) {
      for (final item in devices) {
        if (item is Map) {
          await _db.insertDevice(
            Device.fromMap(Map<String, dynamic>.from(item)),
            ignoreConflict: true,
          );
          count++;
        }
      }
    }
    final dynamic files = data['files'];
    if (files is List) {
      for (final item in files) {
        if (item is Map) {
          await _db.insertFile(
            FileModel.fromMap(Map<String, dynamic>.from(item)),
            ignoreConflict: true,
          );
          count++;
        }
      }
    }
    final dynamic messages = data['messages'];
    if (messages is List) {
      for (final item in messages) {
        if (item is Map) {
          await _db.insertMessage(
            Message.fromMap(Map<String, dynamic>.from(item)),
            ignoreConflict: true,
          );
          count++;
        }
      }
    }
    AppLogger.info('导入 JSON 完成，共 $count 条');
    return count;
  }
}
