import 'package:breeze/config/theme.dart';
import 'package:breeze/models/message.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('主题模式标签齐全', () {
    expect(AppThemeMode.values.length, 5);
    expect(AppThemeMode.glassLight.isGlass, isTrue);
    expect(AppThemeMode.light.isGlass, isFalse);
  });

  test('消息序列化往返保留目标设备', () {
    final message = Message(
      content: '你好',
      type: 'text',
      senderDeviceId: 'self',
      targetDeviceId: 'sim-windows-pc',
    );
    final restored = Message.fromMap(message.toMap());
    expect(restored.content, '你好');
    expect(restored.targetDeviceId, 'sim-windows-pc');
    expect(restored.isText, isTrue);
  });
}
