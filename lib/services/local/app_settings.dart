import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/theme.dart';

/// 全局设置：主题、登录态、头像形状、通知频道等，SharedPreferences 持久化
class AppSettings extends ChangeNotifier {
  static const String defaultServer = 'https://breeze.example.com';

  AppThemeMode themeMode = AppThemeMode.system;
  bool avatarCircle = false; // false 方形，true 圆形
  bool notifyMessage = true;
  bool notifyFile = true;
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
    final String? mode = prefs.getString('theme_mode');
    themeMode = AppThemeMode.values.firstWhere(
      (e) => e.name == mode,
      orElse: () => AppThemeMode.system,
    );
    avatarCircle = prefs.getBool('avatar_circle') ?? false;
    notifyMessage = prefs.getBool('notify_message') ?? true;
    notifyFile = prefs.getBool('notify_file') ?? true;
    notifyDevice = prefs.getBool('notify_device') ?? false;
    loggedIn = prefs.getBool('logged_in') ?? false;
    account = prefs.getString('account') ?? '';
    server = prefs.getString('server') ?? defaultServer;
    targetDeviceId = prefs.getString('target_device_id');
    _loaded = true;
    notifyListeners();
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme_mode', mode.name);
  }

  Future<void> setAvatarCircle(bool value) async {
    avatarCircle = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('avatar_circle', value);
  }

  Future<void> setNotify(String key, bool value) async {
    if (key == 'message') notifyMessage = value;
    if (key == 'file') notifyFile = value;
    if (key == 'device') notifyDevice = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notify_$key', value);
  }

  /// 本地模拟登录：保存登录态/账号/服务器
  Future<void> login(String accountValue, String serverValue) async {
    account = accountValue.trim();
    server = serverValue.trim().isEmpty ? defaultServer : serverValue.trim();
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
