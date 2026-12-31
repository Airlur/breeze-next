import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/theme.dart';

/// 全局设置：主题（明暗 × 风格组合）、登录态、头像形状、通知等，
/// SharedPreferences 持久化。
class AppSettings extends ChangeNotifier {
  /// 默认服务器域名（示例域名，真实服务器接入后再换）。
  static const String defaultServer = 'https://breeze.example.com';

  /// 明暗偏好：跟随系统 / 浅色 / 深色。
  AppBrightnessMode brightnessMode = AppBrightnessMode.system;

  /// 主题风格：经典 / 液态玻璃，与明暗任意组合。
  AppThemeStyle themeStyle = AppThemeStyle.classic;

  /// 液态玻璃试验开关（beta.5）：true 时顶栏/输入胶囊走
  /// liquid_glass_simple 的 LiquidGlass，false 回退旧 BackdropFilter 实现。
  /// 仅液态玻璃主题下生效，经典主题始终实色。
  bool useLiquidGlassPkg = true;

  /// 旧单枚举视图（兼容 main/home 等尚未切换的代码）。
  /// 「跟随系统 + 玻璃」旧枚举无法表达，降级为 glassLight；
  /// 完整组合请用 brightnessMode + themeStyle / AppTheme.resolve。
  AppThemeMode get themeMode =>
      AppThemeModeX.combine(brightnessMode, themeStyle);

  bool avatarCircle = false; // false 方形，true 圆形

  /// 消息通知
  bool notifyMessage = true;

  /// 文件传输通知
  bool notifyFile = true;

  /// 设备上线通知
  bool notifyDevice = false;

  bool loggedIn = false;
  String account = '';
  String server = defaultServer;

  /// 当前发送目标设备 id，null 表示全部设备
  String? targetDeviceId;

  bool _loaded = false;
  bool get loaded => _loaded;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();

    // 主题：优先读新键 theme_brightness / theme_style；
    // 只有旧键 theme_mode 时按旧五值拆解迁移，并回写新键。
    final String? brightnessName = prefs.getString('theme_brightness');
    final String? styleName = prefs.getString('theme_style');
    if (brightnessName != null || styleName != null) {
      brightnessMode = AppBrightnessMode.values.firstWhere(
        (e) => e.name == brightnessName,
        orElse: () => AppBrightnessMode.system,
      );
      themeStyle = AppThemeStyle.values.firstWhere(
        (e) => e.name == styleName,
        orElse: () => AppThemeStyle.classic,
      );
    } else {
      final String? legacy = prefs.getString('theme_mode');
      final AppThemeMode legacyMode = AppThemeMode.values.firstWhere(
        (e) => e.name == legacy,
        orElse: () => AppThemeMode.system,
      );
      final (brightness, style) = legacyMode.split;
      brightnessMode = brightness;
      themeStyle = style;
      if (legacy != null) {
        await prefs.setString('theme_brightness', brightnessMode.name);
        await prefs.setString('theme_style', themeStyle.name);
      }
    }

    useLiquidGlassPkg = prefs.getBool('use_liquid_glass_pkg') ?? true;
    // 同步给 theme.dart 的 GlassCard（避免 theme 反向依赖本文件成环）
    liquidGlassPkgEnabled.value = useLiquidGlassPkg;
    avatarCircle = prefs.getBool('avatar_circle') ?? false;
    notifyMessage = prefs.getBool('notify_message') ?? true;
    notifyFile = prefs.getBool('notify_file') ?? true;
    notifyDevice = prefs.getBool('notify_device') ?? false;
    loggedIn = prefs.getBool('logged_in') ?? false;
    account = prefs.getString('account') ?? '';

    // 服务器域名：旧值（含 fnc.de5 的自建域名）迁移为示例域名并回写，
    // 避免界面/登录页继续露出旧域名；空值同样回落默认。
    final String? storedServer = prefs.getString('server');
    server = sanitizeServer(storedServer);
    if (storedServer != null && storedServer != server) {
      await prefs.setString('server', server);
    }

    targetDeviceId = prefs.getString('target_device_id');
    _loaded = true;
    notifyListeners();
  }

  /// 服务器地址清洗：空或含旧域名 fnc.de5 时回落示例域名。
  static String sanitizeServer(String? value) {
    final String v = (value ?? '').trim();
    if (v.isEmpty || v.toLowerCase().contains('fnc.de5')) {
      return defaultServer;
    }
    return v;
  }

  Future<void> _persistTheme() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme_brightness', brightnessMode.name);
    await prefs.setString('theme_style', themeStyle.name);
    // 旧键同步写入，降级旧版本时主题不丢（组合降级见 themeMode）。
    await prefs.setString('theme_mode', themeMode.name);
  }

  Future<void> setBrightnessMode(AppBrightnessMode mode) async {
    brightnessMode = mode;
    notifyListeners();
    await _persistTheme();
  }

  Future<void> setThemeStyle(AppThemeStyle style) async {
    themeStyle = style;
    notifyListeners();
    await _persistTheme();
  }

  /// 旧接口：按旧五值设置（拆解为明暗 + 风格）。
  Future<void> setThemeMode(AppThemeMode mode) async {
    final (brightness, style) = mode.split;
    brightnessMode = brightness;
    themeStyle = style;
    notifyListeners();
    await _persistTheme();
  }

  /// 液态玻璃试验开关：持久化并同步通知 GlassCard 立即切换实现。
  Future<void> setUseLiquidGlassPkg(bool value) async {
    useLiquidGlassPkg = value;
    liquidGlassPkgEnabled.value = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('use_liquid_glass_pkg', value);
  }

  Future<void> setAvatarCircle(bool value) async {
    avatarCircle = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('avatar_circle', value);
  }

  /// 通知开关：key 为 message（消息通知）/ file（文件传输）/ device（设备上线）。
  Future<void> setNotify(String key, bool value) async {
    if (key == 'message') notifyMessage = value;
    if (key == 'file') notifyFile = value;
    if (key == 'device') notifyDevice = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notify_$key', value);
  }

  /// 本地模拟登录：保存登录态/账号/服务器（旧域名在此一并迁移）。
  Future<void> login(String accountValue, String serverValue) async {
    account = accountValue.trim();
    server = sanitizeServer(serverValue);
    loggedIn = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('logged_in', true);
    await prefs.setString('account', account);
    await prefs.setString('server', server);
  }

  Future<void> logout() async {
    loggedIn = false;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('logged_in', false);
  }

  Future<void> setTargetDevice(String? deviceId) async {
    targetDeviceId = deviceId;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (deviceId == null) {
      await prefs.remove('target_device_id');
    } else {
      await prefs.setString('target_device_id', deviceId);
    }
  }
}
