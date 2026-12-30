import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:breeze/models/device.dart';
import 'package:breeze/models/file.dart';
import 'package:breeze/models/message.dart';
import 'package:breeze/services/local/data_service.dart';
import 'package:breeze/services/local/db_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 内存假 DB，只覆写备份用到的 CRUD。
class FakeDb extends DBService {
  FakeDb() : super.forTest();
  final List<Message> messages = [];
  final List<FileModel> files = [];
  final List<Device> devices = [];

  @override
  Future<List<Message>> getAllMessages() async => messages;
  @override
  Future<List<FileModel>> getAllFiles() async => files;
  @override
  Future<List<Device>> getAllDevices() async => devices;
  @override
  Future<void> insertMessage(Message m, {bool ignoreConflict = false}) async {
    if (!messages.any((e) => e.id == m.id)) messages.add(m);
  }

  @override
  Future<void> insertFile(FileModel f, {bool ignoreConflict = false}) async {
    if (!files.any((e) => e.id == f.id)) files.add(f);
  }

  @override
  Future<void> insertDevice(Device d, {bool ignoreConflict = false}) async {
    if (!devices.any((e) => e.deviceId == d.deviceId)) devices.add(d);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory docsA;
  late Directory docsB;
  String currentDocs = '';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    docsA = await Directory.systemTemp.createTemp('breeze_docs_a');
    docsB = await Directory.systemTemp.createTemp('breeze_docs_b');
    currentDocs = docsA.path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => currentDocs,
    );
  });

  tearDown(() async {
    await docsA.delete(recursive: true);
    await docsB.delete(recursive: true);
  });

  test('ZIP 备份含 data.json + files 本体，导入解压恢复本体与头像', () async {
    // 源设备：一个文件本体 + 自定义头像本体
    final File body = File('${docsA.path}/files/hello.txt');
    await body.parent.create(recursive: true);
    await body.writeAsString('文件本体内容');
    final File avatar = File('${docsA.path}/device_avatars/me.png');
    await avatar.parent.create(recursive: true);
    await avatar.writeAsBytes([1, 2, 3, 4]);

    final FakeDb source = FakeDb()
      ..messages.add(Message(
          id: 'm1', content: 'f1', type: 'file', senderDeviceId: 'dev-1'))
      ..files.add(FileModel(
        id: 'f1',
        url: body.path,
        filename: 'hello.txt',
        size: 18,
        mimeType: 'text/plain',
        uploadedBy: 'dev-1',
      ))
      ..devices.add(Device(
        id: 'd1',
        deviceId: 'dev-1',
        deviceName: '我的手机',
        deviceType: 'android',
        category: '手机',
        avatar: avatar.path,
      ));

    final String zipPath = await DataService(db: source).createExportFile();
    expect(zipPath.endsWith('.zip'), isTrue);

    final Archive archive =
        ZipDecoder().decodeBytes(await File(zipPath).readAsBytes());
    final List<String> names = [for (final e in archive) e.name];
    expect(names, contains('data.json'));
    expect(names, contains('files/f1_hello.txt'));
    expect(names, contains('avatars/dev-1_me.png'));
    final Map<String, dynamic> data = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(archive.find('data.json')!.readBytes()!)));
    expect(data['version'], 2);

    // 目标设备（另一文档目录）导入
    currentDocs = docsB.path;
    final FakeDb target = FakeDb();
    final int count = await DataService(db: target)
        .importZipBytes(await File(zipPath).readAsBytes());
    expect(count, 3);
    expect(target.messages.single.content, 'f1');
    final FileModel restoredFile = target.files.single;
    expect(restoredFile.url, startsWith(docsB.path));
    expect(await File(restoredFile.url).readAsString(), '文件本体内容');
    final Device restoredDevice = target.devices.single;
    expect(restoredDevice.avatar, startsWith(docsB.path));
    expect(await File(restoredDevice.avatar!).readAsBytes(), [1, 2, 3, 4]);
  });

  test('旧版 JSON 备份不兼容', () async {
    final List<int> oldJson = utf8.encode(jsonEncode({
      'app': 'breeze-next',
      'version': 1,
      'messages': [],
      'files': [],
      'devices': [],
    }));
    await expectLater(
      DataService(db: FakeDb()).importZipBytes(oldJson),
      throwsA(isA<FormatException>()),
    );
  });
}
