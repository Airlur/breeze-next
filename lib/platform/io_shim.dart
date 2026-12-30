// 本地文件系统垫片：原生平台直通 dart:io，Web 用内存文件系统降级，
// 避免 dart:io 的 File/Directory/Platform 在 Web 运行时抛错。
// 业务代码统一 `import '.../platform/io_shim.dart'` 代替 dart:io。
export 'io_shim_web.dart' if (dart.library.io) 'io_shim_io.dart';
