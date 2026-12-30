import 'package:shared_preferences/shared_preferences.dart';

/// 头像库 / 分享面板长按拖拽排序的持久化：
/// 按 key 存顺序列表，读取时与当前全集对齐（新项追加末尾、已删项剔除）。
class OrderPrefs {
  static Future<List<String>> load(String key, List<String> all) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<String> saved = prefs.getStringList(key) ?? const [];
    return applyOrder(saved, all);
  }

  static Future<void> save(String key, List<String> order) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(key, order);
  }

  /// 纯函数：saved 顺序优先，all 中未出现的新项按原序追加。
  static List<String> applyOrder(List<String> saved, List<String> all) {
    final List<String> result = [
      for (final String k in saved)
        if (all.contains(k)) k,
    ];
    for (final String k in all) {
      if (!result.contains(k)) result.add(k);
    }
    return result;
  }
}
