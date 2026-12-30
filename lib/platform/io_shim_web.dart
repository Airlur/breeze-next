import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

/// Web 降级：内存文件系统。文件本体只活在本次页面会话内，
/// 刷新后丢失（记录仍在 SharedPreferences 的 Web 数据库里，
/// 气泡会显示文件不存在，可重新导入 ZIP 备份恢复本体）。
class _MemFs {
  static final Map<String, Uint8List> files = {};
  static final Map<String, DateTime> modified = {};
  static final Set<String> dirs = {'/breeze-web', '/breeze-web/documents', '/breeze-web/temp'};

  static String norm(String path) {
    String p = path.replaceAll('\\', '/');
    if (!p.startsWith('/')) p = '/breeze-web/documents/$p';
    while (p.length > 1 && p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    return p;
  }

  static void ensureParents(String path) {
    final List<String> parts = norm(path).split('/');
    String cur = '';
    for (int i = 1; i < parts.length - 1; i++) {
      cur = '$cur/${parts[i]}';
      dirs.add(cur);
    }
  }
}

abstract class FileSystemEntity {
  String get path;
  FileSystemEntity get absolute;
  Future<bool> exists();
  bool existsSync();
  Future<FileStat> stat();
}

class FileStat {
  final DateTime modified;
  final int size;
  const FileStat(this.modified, this.size);
}

class File implements FileSystemEntity {
  @override
  final String path;
  File(String path) : path = _MemFs.norm(path);

  @override
  File get absolute => this;

  @override
  bool existsSync() => _MemFs.files.containsKey(path);

  @override
  Future<bool> exists() async => existsSync();

  Future<int> length() async => lengthSync();

  int lengthSync() => _MemFs.files[path]?.length ?? 0;

  Future<Uint8List> readAsBytes() async {
    final Uint8List? bytes = _MemFs.files[path];
    if (bytes == null) {
      throw StateError('Web 内存文件不存在：$path');
    }
    return Uint8List.fromList(bytes);
  }

  Future<String> readAsString({Encoding encoding = utf8}) async =>
      encoding.decode(await readAsBytes());

  Future<File> writeAsBytes(List<int> bytes, {bool flush = false}) async {
    _MemFs.ensureParents(path);
    _MemFs.files[path] = Uint8List.fromList(bytes);
    _MemFs.modified[path] = DateTime.now();
    return this;
  }

  Future<File> writeAsString(String contents,
      {Encoding encoding = utf8, bool flush = false}) async {
    return writeAsBytes(encoding.encode(contents), flush: flush);
  }

  Future<File> create({bool recursive = false}) async {
    if (!existsSync()) await writeAsBytes(const []);
    return this;
  }

  Future<File> copy(String newPath) async {
    final File target = File(newPath);
    await target.writeAsBytes(await readAsBytes());
    return target;
  }

  Future<File> delete({bool recursive = false}) async {
    _MemFs.files.remove(path);
    _MemFs.modified.remove(path);
    return this;
  }

  @override
  Future<FileStat> stat() async => FileStat(
      _MemFs.modified[path] ?? DateTime.fromMillisecondsSinceEpoch(0),
      lengthSync());
}

class Directory implements FileSystemEntity {
  @override
  final String path;
  Directory(String path) : path = _MemFs.norm(path);

  static Directory get systemTemp => Directory('/breeze-web/temp');

  @override
  Directory get absolute => this;

  @override
  bool existsSync() =>
      _MemFs.dirs.contains(path) ||
      _MemFs.files.keys.any((String p) => p.startsWith('$path/'));

  @override
  Future<bool> exists() async => existsSync();

  Future<Directory> create({bool recursive = false}) async {
    _MemFs.ensureParents('$path/.keep');
    _MemFs.dirs.add(path);
    return this;
  }

  Stream<FileSystemEntity> list(
      {bool recursive = false, bool followLinks = true}) async* {
    final String prefix = '$path/';
    final Set<String> seenDirs = {};
    for (final String p in _MemFs.files.keys.toList()) {
      if (!p.startsWith(prefix)) continue;
      final String rest = p.substring(prefix.length);
      if (!recursive && rest.contains('/')) {
        final String dir = '$prefix${rest.split('/').first}';
        if (seenDirs.add(dir)) yield Directory(dir);
        continue;
      }
      yield File(p);
    }
    for (final String d in _MemFs.dirs.toList()) {
      if (d == path || !d.startsWith(prefix)) continue;
      final String rest = d.substring(prefix.length);
      if (!recursive && rest.contains('/')) continue;
      if (seenDirs.add(d)) yield Directory(d);
    }
  }

  Future<Directory> delete({bool recursive = false}) async {
    final String prefix = '$path/';
    _MemFs.files.removeWhere((String p, _) => p.startsWith(prefix));
    _MemFs.modified.removeWhere((String p, _) => p.startsWith(prefix));
    _MemFs.dirs.removeWhere((String d) => d == path || d.startsWith(prefix));
    return this;
  }

  @override
  Future<FileStat> stat() async =>
      FileStat(DateTime.fromMillisecondsSinceEpoch(0), 0);
}

/// Web 上 Platform 全部为 false，业务走 kIsWeb 分支识别浏览器设备。
class Platform {
  static bool get isAndroid => false;
  static bool get isIOS => false;
  static bool get isWindows => false;
  static bool get isMacOS => false;
  static bool get isLinux => false;
  static bool get isFuchsia => false;
  static String get operatingSystem => 'web';
}

/// 本地图片 Provider（Web 从内存文件系统取字节）。
ImageProvider localImageProvider(String path) {
  final Uint8List? bytes = _MemFs.files[_MemFs.norm(path)];
  if (bytes != null && bytes.isNotEmpty) return MemoryImage(bytes);
  // 1x1 透明图占位，调用方 errorBuilder/存在性判断负责兜底展示。
  return MemoryImage(Uint8List.fromList(const [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
    0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
    0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  ]));
}

/// 应用文档目录路径（Web 虚拟路径）。
Future<String> appDocumentsPath() async => '/breeze-web/documents';

/// 临时目录路径（Web 虚拟路径）。
Future<String> appTempPath() async => '/breeze-web/temp';
