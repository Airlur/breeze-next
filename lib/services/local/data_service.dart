import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/device.dart';
import '../../models/file.dart';
import '../../models/message.dart';
import '../../platform/io_shim.dart';
import '../../utils/logger.dart';
import 'db_service.dart';
import 'storage_service.dart';

/// 数据导出 / 导入（ZIP 备份）：
/// 包内 data.json（messages / files / devices 记录）+ files/ 文件本体
/// + avatars/ 自定义头像本体。旧版纯 JSON 备份不兼容，导入会明确报错。
class DataService {
  final DBService _db;
  DataService({DBService? db}) : _db = db ?? DBService();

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

  /// 下一个导出文件名 backup_日期_流水号.zip（流水号按日递增、持久化，不重名）
  Future<String> peekExportFileName() async {
    final prefs = await SharedPreferences.getInstance();
    final String tag = _dateTag(DateTime.now());
    final int next = (prefs.getInt('export_serial_$tag') ?? 0) + 1;
    return 'backup_${tag}_${next.toString().padLeft(3, '0')}.zip';
  }

  /// 生成导出 ZIP（data.json + files/ 本体），返回文件路径。
  /// 本体缺失的文件记录仍导出，data.json 里不带 archive_path。
  Future<String> createExportFile() async {
    final messages = await _db.getAllMessages();
    final files = await _db.getAllFiles();
    final devices = await _db.getAllDevices();

    final Archive archive = Archive();
    final List<Map<String, dynamic>> fileRows = [];
    for (final FileModel f in files) {
      final Map<String, dynamic> row = f.toMap();
      final File body = File(f.url);
      if (await body.exists()) {
        final String archivePath = 'files/${f.id}_${_safeName(f.filename)}';
        archive.add(ArchiveFile.bytes(archivePath, await body.readAsBytes()));
        row['archive_path'] = archivePath;
      }
      fileRows.add(row);
    }
    final List<Map<String, dynamic>> deviceRows = [];
    for (final Device d in devices) {
      final Map<String, dynamic> row = d.toMap();
      final String? avatar = d.avatar;
      // 自定义头像图片本体一并打包（库 logo key 不用打包）
      if (avatar != null && avatar.contains('/')) {
        final File body = File(avatar);
        if (await body.exists()) {
          final String archivePath =
              'avatars/${d.deviceId}_${_safeName(avatar.split('/').last)}';
          archive
              .add(ArchiveFile.bytes(archivePath, await body.readAsBytes()));
          row['avatar_archive_path'] = archivePath;
        }
      }
      deviceRows.add(row);
    }

    final data = <String, dynamic>{
      'app': 'breeze-next',
      'version': 2,
      'format': 'zip',
      'exported_at': DateTime.now().toIso8601String(),
      'messages': messages.map((m) => m.toMap()).toList(),
      'files': fileRows,
      'devices': deviceRows,
    };
    archive.add(ArchiveFile.string(
        'data.json', const JsonEncoder.withIndent('  ').convert(data)));
    final List<int> zipBytes = ZipEncoder().encodeBytes(archive);

    final String docsPath = await appDocumentsPath();
    final prefs = await SharedPreferences.getInstance();
    final String tag = _dateTag(DateTime.now());
    int serial = (prefs.getInt('export_serial_$tag') ?? 0) + 1;
    File file;
    while (true) {
      file = File(
          '$docsPath/backup_${tag}_${serial.toString().padLeft(3, '0')}.zip');
      if (!await file.exists()) break;
      serial++;
    }
    await file.writeAsBytes(zipBytes);
    await prefs.setInt('export_serial_$tag', serial);
    AppLogger.info('导出 ZIP 备份完成：${file.path}（${zipBytes.length} 字节）');
    return file.path;
  }

  /// 选择 ZIP 备份导入（追加，冲突忽略），文件本体解压恢复到应用文件目录。
  /// 返回导入条数，取消返回 -1。旧版 JSON 备份不兼容，抛 FormatException。
  Future<int> importBackup() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
      withData: true, // Web 无本地路径，靠字节导入
    );
    if (result == null || result.files.isEmpty) return -1;
    final PlatformFile picked = result.files.first;
    if (picked.name.toLowerCase().endsWith('.json')) {
      throw const FormatException('旧版 JSON 备份已不兼容，请选择 ZIP 备份文件');
    }
    List<int>? bytes = picked.bytes;
    if (bytes == null && picked.path != null) {
      bytes = await File(picked.path!).readAsBytes();
    }
    if (bytes == null || bytes.isEmpty) {
      throw const FormatException('无法读取所选文件');
    }
    return importZipBytes(bytes);
  }

  /// 从 ZIP 字节导入（与文件选择解耦，便于测试）。
  Future<int> importZipBytes(List<int> bytes) async {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: true);
    } catch (_) {
      throw const FormatException(
          '不是有效的 ZIP 备份（旧版 JSON 备份已不兼容，请重新导出 ZIP）');
    }
    final ArchiveFile? dataEntry = archive.find('data.json');
    if (dataEntry == null || !dataEntry.isFile) {
      throw const FormatException('ZIP 内缺少 data.json，不是 Breeze 备份');
    }
    final dynamic decoded =
        jsonDecode(utf8.decode(dataEntry.readBytes() ?? const []));
    if (decoded is! Map) throw const FormatException('data.json 格式不正确');
    final Map<String, dynamic> data = Map<String, dynamic>.from(decoded);
    if (data['app'] != 'breeze-next' || data['version'] != 2) {
      throw const FormatException('备份版本不兼容，请用新版重新导出 ZIP 备份');
    }

    int count = 0;
    final Directory filesDir = await StorageService().filesDir;
    final String docsPath = await appDocumentsPath();

    final dynamic devices = data['devices'];
    if (devices is List) {
      for (final item in devices) {
        if (item is! Map) continue;
        final Map<String, dynamic> row = Map<String, dynamic>.from(item);
        final String? avatarArchive = row['avatar_archive_path']?.toString();
        if (avatarArchive != null) {
          final String? restored = await _restoreBody(
            archive,
            avatarArchive,
            '$docsPath/device_avatars',
          );
          if (restored != null) row['avatar'] = restored;
        }
        await _db.insertDevice(Device.fromMap(row), ignoreConflict: true);
        count++;
      }
    }
    final dynamic files = data['files'];
    if (files is List) {
      for (final item in files) {
        if (item is! Map) continue;
        final Map<String, dynamic> row = Map<String, dynamic>.from(item);
        final String? archivePath = row['archive_path']?.toString();
        if (archivePath != null) {
          final String? restored =
              await _restoreBody(archive, archivePath, filesDir.path);
          if (restored != null) {
            row['url'] = restored;
          } else {
            // 本体缺失：url 指向预期恢复位置，气泡按文件不存在处理
            row['url'] = '${filesDir.path}/${archivePath.split('/').last}';
          }
        }
        await _db.insertFile(FileModel.fromMap(row), ignoreConflict: true);
        count++;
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
    AppLogger.info('导入 ZIP 备份完成，共 $count 条');
    return count;
  }

  /// 把 zip 内本体解压到目标目录，返回恢复后的路径；条目不存在返回 null。
  /// 同名同大小视为已恢复直接复用，同名不同内容加时间戳后缀不覆盖。
  Future<String?> _restoreBody(
      Archive archive, String archivePath, String targetDir) async {
    if (!_isSafeArchivePath(archivePath)) return null;
    final ArchiveFile? entry = archive.find(archivePath);
    if (entry == null || !entry.isFile) return null;
    final List<int> bytes = entry.readBytes() ?? const [];
    final Directory dir = Directory(targetDir);
    if (!await dir.exists()) await dir.create(recursive: true);
    final String name = archivePath.split('/').last;
    File target = File('$targetDir/$name');
    if (await target.exists()) {
      if (await target.length() == bytes.length) return target.path;
      final int dot = name.lastIndexOf('.');
      final String base = dot > 0 ? name.substring(0, dot) : name;
      final String ext = dot > 0 ? name.substring(dot) : '';
      target = File(
          '$targetDir/${base}_${DateTime.now().millisecondsSinceEpoch}$ext');
    }
    await target.writeAsBytes(bytes);
    return target.path;
  }

  /// 防路径穿越：只允许 files/、avatars/ 下的相对路径。
  static bool _isSafeArchivePath(String path) {
    if (path.startsWith('/') || path.contains('..') || path.contains('\\')) {
      return false;
    }
    return path.startsWith('files/') || path.startsWith('avatars/');
  }

  static String _safeName(String name) =>
      name.replaceAll(RegExp(r'[/\\]'), '_');
}
