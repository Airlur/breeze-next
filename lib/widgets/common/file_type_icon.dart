import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// 文件格式图标（块2）：TG 折角彩色风格，只挑十几个常用格式做 SVG 资源，
/// 放在 assets/file_icons/，按后缀映射；文件消息气泡与文件管理列表共用。
class FileTypeIcon extends StatelessWidget {
  /// 文件名（取后缀映射），也可直接传后缀
  final String filename;

  /// 图标高度（宽度按 48:56 比例自动计算）
  final double size;

  const FileTypeIcon({super.key, required this.filename, this.size = 42});

  /// 后缀 -> 图标资源名
  static const Map<String, String> _byExtension = {
    'pdf': 'pdf',
    'doc': 'word',
    'docx': 'word',
    'odt': 'word',
    'rtf': 'word',
    'xls': 'excel',
    'xlsx': 'excel',
    'csv': 'excel',
    'ods': 'excel',
    'ppt': 'ppt',
    'pptx': 'ppt',
    'odp': 'ppt',
    'key': 'ppt',
    'zip': 'archive',
    'rar': 'archive',
    '7z': 'archive',
    'tar': 'archive',
    'gz': 'archive',
    'bz2': 'archive',
    'xz': 'archive',
    'jpg': 'image',
    'jpeg': 'image',
    'png': 'image',
    'gif': 'image',
    'webp': 'image',
    'bmp': 'image',
    'heic': 'image',
    'heif': 'image',
    'svg': 'image',
    'mp4': 'video',
    'mov': 'video',
    'mkv': 'video',
    'avi': 'video',
    'webm': 'video',
    'm4v': 'video',
    '3gp': 'video',
    'mp3': 'audio',
    'm4a': 'audio',
    'aac': 'audio',
    'wav': 'audio',
    'ogg': 'audio',
    'flac': 'audio',
    'opus': 'audio',
    'amr': 'audio',
    'dart': 'code',
    'js': 'code',
    'ts': 'code',
    'py': 'code',
    'java': 'code',
    'kt': 'code',
    'c': 'code',
    'cpp': 'code',
    'h': 'code',
    'cs': 'code',
    'go': 'code',
    'rs': 'code',
    'html': 'code',
    'css': 'code',
    'json': 'code',
    'xml': 'code',
    'sh': 'code',
    'apk': 'apk',
    'txt': 'text',
    'md': 'text',
    'log': 'text',
  };

  /// 图标资源名 -> 中文类型名
  static const Map<String, String> _labels = {
    'pdf': 'PDF 文档',
    'word': 'Word 文档',
    'excel': 'Excel 表格',
    'ppt': 'PPT 演示',
    'archive': '压缩包',
    'image': '图片',
    'video': '视频',
    'audio': '音频',
    'code': '代码',
    'apk': 'Android 安装包',
    'text': '文本',
    'unknown': '文件',
  };

  static String extensionOf(String filename) {
    final String name = filename.trim();
    final int dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) {
      // 无后缀时若整串就是后缀（如直接传 'pdf'）也认
      return _byExtension.containsKey(name.toLowerCase())
          ? name.toLowerCase()
          : '';
    }
    return name.substring(dot + 1).toLowerCase();
  }

  /// 图标资源名，未知格式返回 unknown（问号）
  static String iconNameFor(String filename) =>
      _byExtension[extensionOf(filename)] ?? 'unknown';

  static String assetPathFor(String filename) =>
      'assets/file_icons/${iconNameFor(filename)}.svg';

  /// 中文类型名，如「PDF 文档」
  static String labelFor(String filename) =>
      _labels[iconNameFor(filename)] ?? '文件';

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      assetPathFor(filename),
      width: size * 48 / 56,
      height: size,
      placeholderBuilder: (_) => SizedBox(
        width: size * 48 / 56,
        height: size,
        child: Icon(Icons.insert_drive_file_outlined, size: size * 0.8),
      ),
    );
  }
}
