/// Web 设备识别：按 User-Agent 判断形态（手机/平板/电脑）与浏览器。
/// 类别固定为「Web」，副标题为「手机浏览器 / 平板浏览器 / 电脑浏览器」，
/// 头像 key 为浏览器 logo（chrome/safari/edge/firefox/opera/brave）。
class WebDeviceInfo {
  /// phone / tablet / desktop
  final String form;

  /// 浏览器 logo key，与头像库 Web 类别一致
  final String browserKey;

  /// 浏览器显示名
  final String browserName;

  const WebDeviceInfo(this.form, this.browserKey, this.browserName);

  String get category => 'Web';

  /// 存入 Device.deviceType，如 web-phone-chrome
  String get deviceType => 'web-$form-$browserKey';

  /// 副标题：手机浏览器 / 平板浏览器 / 电脑浏览器
  String get subtitle => switch (form) {
        'phone' => '手机浏览器',
        'tablet' => '平板浏览器',
        _ => '电脑浏览器',
      };

  /// 本机设备名，如「Chrome（手机浏览器）」
  String get deviceName => '$browserName（$subtitle）';
}

/// 解析 UA。顺序注意：Edge/Opera/Brave 的 UA 都含 Chrome，
/// 必须先判； iPadOS 桌面模式 UA 伪装 Macintosh，靠触摸点数区分。
WebDeviceInfo parseWebUserAgent(String? userAgent, {int maxTouchPoints = 0}) {
  final String ua = (userAgent ?? '').toLowerCase();

  final String form;
  if (ua.contains('ipad') ||
      ua.contains('tablet') ||
      (ua.contains('android') && !ua.contains('mobile')) ||
      (ua.contains('macintosh') && maxTouchPoints > 1)) {
    form = 'tablet';
  } else if (ua.contains('iphone') ||
      ua.contains('ipod') ||
      ua.contains('mobile') ||
      ua.contains('android') ||
      ua.contains('windows phone')) {
    form = 'phone';
  } else {
    form = 'desktop';
  }

  final (String key, String name) = switch (ua) {
    _ when ua.contains('edg/') || ua.contains('edga/') || ua.contains('edgios/') =>
      ('edge', 'Edge'),
    _ when ua.contains('opr/') || ua.contains('opera') => ('opera', 'Opera'),
    _ when ua.contains('brave') => ('brave', 'Brave'),
    _ when ua.contains('firefox/') || ua.contains('fxios/') =>
      ('firefox', 'Firefox'),
    _ when ua.contains('crios/') ||
            ua.contains('chrome/') ||
            ua.contains('chromium/') =>
      ('chrome', 'Chrome'),
    _ when ua.contains('safari/') => ('safari', 'Safari'),
    _ => ('chrome', '浏览器'),
  };
  return WebDeviceInfo(form, key, name);
}

/// 从 deviceType / 类别推导 Web 副标题（手动改类别为 Web 的设备也适用）：
/// 优先 deviceType 里的 form，其次按原类型猜（android/ios→手机，
/// tablet/ipad→平板，windows/mac/linux/desktop→电脑）。
String webSubtitleFor(String deviceType) {
  final String t = deviceType.toLowerCase();
  if (t.contains('tablet') || t.contains('ipad')) return '平板浏览器';
  if (t.contains('phone') ||
      t.contains('android') ||
      t.contains('ios') ||
      t.contains('iphone')) {
    return '手机浏览器';
  }
  return '电脑浏览器';
}
