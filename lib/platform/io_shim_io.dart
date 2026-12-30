import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

export 'dart:io';

/// 本地图片 Provider（原生 FileImage / Web MemoryImage）。
ImageProvider localImageProvider(String path) => FileImage(File(path));

/// 应用文档目录路径（Web 为虚拟路径，见 io_shim_web）。
Future<String> appDocumentsPath() async =>
    (await getApplicationDocumentsDirectory()).path;

/// 临时目录路径（Web 为虚拟路径）。
Future<String> appTempPath() async => (await getTemporaryDirectory()).path;
