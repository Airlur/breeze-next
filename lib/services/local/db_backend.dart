// 数据库后端条件导入：原生 sqflite，Web 用 SharedPreferences JSON 降级
// （sqflite 无 Web 实现，预览环境靠此跑通消息/设备/文件记录）。
export 'db_backend_web.dart' if (dart.library.io) 'db_backend_io.dart';
