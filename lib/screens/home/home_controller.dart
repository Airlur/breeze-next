import '../../platform/io_shim.dart';
import '../../config/app_route.dart';
import 'package:flutter/material.dart';
import 'package:mime/mime.dart';
import 'package:uuid/uuid.dart';
import '../../models/device.dart';
import '../../models/file.dart';
import '../../models/message.dart';
import '../../services/local/db_service.dart';
import '../../services/local/storage_service.dart';
import '../../utils/logger.dart';
import '../../widgets/common/toast.dart';
import '../qr_scan/scan_result_screen.dart';

/// 被删除消息的快照，用于撤销
class DeletedSnapshot {
  final Message message;
  final FileModel? file;
  DeletedSnapshot(this.message, this.file);
}

/// 主页控制器：消息、设备、搜索、发送、删除撤销、转发
class HomeController extends ChangeNotifier {
  final DBService _db;
  final StorageService _storage;

  List<Message> _allMessages = [];
  List<Device> devices = [];
  Map<String, FileModel> fileCache = {};
  String selfDeviceId = '';
  String selfDeviceName = '';
  String searchQuery = '';
  bool isLoading = false;
  bool _initialized = false;

  HomeController(this._db, this._storage);

  List<Message> get messages {
    if (searchQuery.trim().isEmpty) return _allMessages;
    final String q = searchQuery.trim().toLowerCase();
    return _allMessages.where((m) {
      if (m.isText) return m.content.toLowerCase().contains(q);
      final FileModel? f = fileCache[m.content];
      return f != null && f.filename.toLowerCase().contains(q);
    }).toList();
  }

  List<Message> get allMessages => _allMessages;

  Device? deviceById(String? deviceId) {
    if (deviceId == null) return null;
    for (final d in devices) {
      if (d.deviceId == deviceId) return d;
    }
    return null;
  }

  String deviceNameOf(String deviceId) {
    if (deviceId == selfDeviceId) {
      return selfDeviceName.isEmpty ? '本机' : selfDeviceName;
    }
    return deviceById(deviceId)?.deviceName ?? '未知设备';
  }

  Future<void> init() async {
    if (_initialized) {
      await reload();
      return;
    }
    _initialized = true;
    isLoading = true;
    notifyListeners();
    try {
      selfDeviceId = await _storage.getDeviceId();
      selfDeviceName = await _storage.getDeviceName();
      await _storage.initLocalDevice();
      await reload();
    } catch (e, stack) {
      AppLogger.error('HomeController 初始化失败', e, stack);
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> reload() async {
    _allMessages = await _db.getAllMessages();
    devices = await _db.getAllDevices();
    final files = await _db.getAllFiles();
    fileCache = {for (final f in files) f.id: f};
    notifyListeners();
  }

  void setSearch(String query) {
    searchQuery = query;
    notifyListeners();
  }

  Future<void> sendTextMessage(String content, {String? targetDeviceId}) async {
    final String text = content.trim();
    if (text.isEmpty) return;
    final message = Message(
      content: text,
      type: 'text',
      senderDeviceId: selfDeviceId,
      targetDeviceId: targetDeviceId,
    );
    await _db.insertMessage(message);
    await reload();
  }

  /// 发送文件消息：先复制进应用目录再落库。type 可为 file / voice
  Future<void> sendFileMessage(
    String sourcePath, {
    String? targetDeviceId,
    String type = 'file',
    String? displayName,
    int? durationSeconds,
  }) async {
    final File source = File(sourcePath);
    final String filename = displayName ?? sourcePath.split('/').last;
    final String savedPath = await _storage.saveFile(source, filename);
    final File saved = File(savedPath);
    final int size = await saved.length();
    final String mime = lookupMimeType(savedPath) ?? 'application/octet-stream';
    final String fileId = const Uuid().v4();
    await _db.insertFile(FileModel(
      id: fileId,
      url: savedPath,
      filename: filename,
      size: size,
      mimeType: mime,
      uploadedBy: selfDeviceId,
      durationSeconds: durationSeconds,
    ));
    await _db.insertMessage(Message(
      content: fileId,
      type: type,
      senderDeviceId: selfDeviceId,
      targetDeviceId: targetDeviceId,
    ));
    await reload();
  }

  Future<void> editTextMessage(String messageId, String newContent) async {
    final Message? m = _find(messageId);
    if (m == null || !m.isText) return;
    await _db
        .updateMessage(m.copyWith(content: newContent.trim(), isEdited: true));
    await reload();
  }

  /// 删除消息并返回快照（不删本地文件，撤销时可完整恢复；文件清理由文件管理处理）
  Future<DeletedSnapshot?> deleteMessage(String id) async {
    final Message? m = _find(id);
    if (m == null) return null;
    final FileModel? f = m.isFile ? fileCache[m.content] : null;
    await _db.deleteMessage(id);
    await reload();
    return DeletedSnapshot(m, f);
  }

  Future<void> restoreMessage(DeletedSnapshot snapshot) async {
    if (snapshot.file != null) {
      await _db.insertFile(snapshot.file!, ignoreConflict: true);
    }
    await _db.insertMessage(snapshot.message, ignoreConflict: true);
    await reload();
  }

  /// 批量删除并返回快照列表（多选删除后可撤销恢复）
  Future<List<DeletedSnapshot>> deleteMessages(List<String> ids) async {
    final List<DeletedSnapshot> snapshots = [];
    for (final id in ids) {
      final Message? m = _find(id);
      if (m == null) continue;
      snapshots.add(DeletedSnapshot(m, m.isFile ? fileCache[m.content] : null));
      await _db.deleteMessage(id);
    }
    await reload();
    return snapshots;
  }

  Future<void> restoreMessages(List<DeletedSnapshot> snapshots) async {
    for (final snapshot in snapshots) {
      if (snapshot.file != null) {
        await _db.insertFile(snapshot.file!, ignoreConflict: true);
      }
      await _db.insertMessage(snapshot.message, ignoreConflict: true);
    }
    await reload();
  }

  /// 清除某台设备的全部消息记录，返回删除条数
  Future<int> clearDeviceRecords(Device device) async {
    final int count = await _db.clearDeviceRecords(device.deviceId);
    await reload();
    return count;
  }

  /// 转发：复制为一条新消息发往目标设备
  Future<void> forwardMessages(List<String> ids, String? targetDeviceId) async {
    for (final id in ids) {
      final Message? m = _find(id);
      if (m == null) continue;
      await _db.insertMessage(Message(
        content: m.content,
        type: m.type,
        senderDeviceId: selfDeviceId,
        targetDeviceId: targetDeviceId,
      ));
    }
    await reload();
  }

  Future<void> removeDevice(Device device) async {
    await _db.deleteDevice(device.id);
    await reload();
  }

  Message? _find(String id) {
    for (final m in _allMessages) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// 处理扫码结果，跳转结果页（原有行为）
  Future<void> handleScanResult(String code, BuildContext context) async {
    try {
      final Uri? uri = Uri.tryParse(code);
      final bool isUrl = uri?.hasScheme ?? false;
      if (!context.mounted) return;
      await Navigator.push(
        context,
        AppPageRoute(
          builder: (_) => ScanResultScreen(
            content: code,
            url: isUrl ? code : null,
          ),
        ),
      );
    } catch (e) {
      AppLogger.error('处理扫码结果出错: $e');
      if (context.mounted) Toast.error(context, '处理扫码结果失败');
    }
  }
}
