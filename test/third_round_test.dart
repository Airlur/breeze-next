import 'dart:io';

import 'package:breeze/models/device.dart';
import 'package:breeze/platform/web_device.dart';
import 'package:breeze/services/local/order_prefs.dart';
import 'package:breeze/widgets/common/device_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Web UA 识别', () {
    test('手机 Chrome', () {
      final info = parseWebUserAgent(
          'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36');
      expect(info.category, 'Web');
      expect(info.form, 'phone');
      expect(info.browserKey, 'chrome');
      expect(info.subtitle, '手机浏览器');
      expect(info.deviceType, 'web-phone-chrome');
    });

    test('平板 Safari（含 iPadOS 桌面伪装）', () {
      final ipad = parseWebUserAgent(
          'Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 '
          '(KHTML, like Gecko) Version/17.0 Safari/604.1');
      expect(ipad.form, 'tablet');
      expect(ipad.browserKey, 'safari');
      expect(ipad.subtitle, '平板浏览器');

      final disguised = parseWebUserAgent(
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15',
          maxTouchPoints: 5);
      expect(disguised.form, 'tablet');
    });

    test('电脑 Edge 不被 Chrome 抢先', () {
      final info = parseWebUserAgent(
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0 Safari/537.36 Edg/120.0');
      expect(info.form, 'desktop');
      expect(info.browserKey, 'edge');
      expect(info.subtitle, '电脑浏览器');
    });

    test('Android 平板无 Mobile 标记', () {
      final info = parseWebUserAgent(
          'Mozilla/5.0 (Linux; Android 13; SM-X710) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0 Safari/537.36');
      expect(info.form, 'tablet');
    });
  });

  group('设备类别', () {
    test('只有手机/电脑/平板/Web，服务器归一为电脑', () {
      expect(deviceCategories, ['手机', '电脑', '平板', 'Web']);
      expect(Device.normalizeCategory('服务器', 'server'), '电脑');
      expect(Device.inferCategory('web-phone-chrome'), 'Web');
      expect(Device.inferCategory('tablet'), '平板');
    });

    test('手机平板共用品牌库，电脑与 Web 各自库', () {
      expect(avatarLibraryFor('手机'), same(avatarLibraryFor('平板')));
      expect(
        [for (final o in brandAvatarLibrary) o.label],
        ['华为', '荣耀', '小米', '红米', 'OPPO', '一加', 'vivo', 'iQOO', '三星', '苹果', '魅族', '真我'],
      );
      expect([for (final o in computerAvatarLibrary) o.label],
          ['Windows', 'macOS', 'Linux']);
      expect(webAvatarLibrary.map((o) => o.key),
          containsAll(['chrome', 'safari', 'edge', 'firefox']));
      expect(avatarOrderKeyFor('手机'), avatarOrderKeyFor('平板'));
    });

    test('Web 设备副标题按形态', () {
      final d = Device(
        id: '1',
        deviceId: 'web-1',
        deviceName: 'Chrome',
        deviceType: 'web-tablet-safari',
        category: 'Web',
        avatar: 'safari',
      );
      expect(deviceCategoryLabel(d), '平板浏览器');
    });
  });

  test('排序应用：保存顺序优先，新项追加，已删剔除', () {
    expect(
      OrderPrefs.applyOrder(['qq', 'wechat', 'gone'], ['wechat', 'qq', 'x']),
      ['qq', 'wechat', 'x'],
    );
  });

  test('头像库与分享应用 logo 资源齐全', () {
    const shareKeys = [
      'wechat', 'qq', 'weibo', 'x', 'douyin',
      'xiaohongshu', 'bilibili', 'dingtalk', 'feishu', 'telegram',
    ];
    for (final option in deviceAvatarLibrary) {
      expect(File(option.asset).existsSync(), isTrue, reason: option.asset);
    }
    for (final key in shareKeys) {
      expect(File('assets/logos/$key.svg').existsSync(), isTrue, reason: key);
    }
  });

  testWidgets('Web 设备头像渲染浏览器 logo', (tester) async {
    final device = Device(
      id: '1',
      deviceId: 'web-1',
      deviceName: 'Chrome（手机浏览器）',
      deviceType: 'web-phone-chrome',
      category: 'Web',
      avatar: 'chrome',
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: DeviceAvatar(device: device, size: 44)),
    ));
    expect(find.byType(LogoSvg), findsOneWidget);
  });
}
