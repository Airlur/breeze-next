import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../config/theme.dart';
import 'file_type_icon.dart';
import 'toast.dart';

/// App 内分享面板（块4）：先展示文件预览卡与 App 内操作
/// （保存到文件 / 复制路径或内容），选「分享到其他应用」才调系统面板。
/// 玻璃主题走 GlassSurface 毛玻璃（块3），非玻璃主题实色。
Future<void> showShareSheet(
  BuildContext context, {
  required String title,
  String? filePath,
  String? fileName,
  String? subtitle,
  String? text,
}) async {
  final bool isFile = filePath != null && filePath.isNotEmpty;
  final String name = fileName ??
      (isFile ? filePath.split('/').last : title);
  String? sizeText;
  if (isFile) {
    final File f = File(filePath);
    if (f.existsSync()) sizeText = _fmtSize(f.lengthSync());
  }
  final String previewSub = [
    if (subtitle != null && subtitle.isNotEmpty) subtitle,
    if (sizeText != null) sizeText,
    if (isFile) FileTypeIcon.labelFor(name),
  ].join(' · ');

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetCtx) {
      final bool dark = Theme.of(sheetCtx).brightness == Brightness.dark;
      return GlassSurface(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 5,
                    decoration: BoxDecoration(
                      color: dark ? Colors.white24 : Colors.black26,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 14, 6, 12),
                  child: Text(
                    title,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                // 文件/文本预览卡
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.04),
                    border: Border.all(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.14)
                          : Colors.black.withValues(alpha: 0.08),
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (isFile)
                        FileTypeIcon(filename: name, size: 46)
                      else
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: dark
                                ? Colors.white.withValues(alpha: 0.12)
                                : Colors.black.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: const Icon(Icons.notes_outlined, size: 23),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isFile ? name : (text ?? ''),
                              maxLines: isFile ? 2 : 4,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight:
                                    isFile ? FontWeight.w600 : FontWeight.w400,
                                height: 1.35,
                              ),
                            ),
                            if (previewSub.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                previewSub,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: dark
                                      ? Colors.white60
                                      : const Color(0xFF667085),
                                ),
                              ),
                            ],
                            if (isFile) ...[
                              const SizedBox(height: 2),
                              Text(
                                filePath,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: dark
                                      ? Colors.white38
                                      : const Color(0xFF98A2B3),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (isFile)
                  _action(
                    sheetCtx,
                    icon: Icons.save_outlined,
                    label: '保存到文件',
                    onTap: () async {
                      Navigator.pop(sheetCtx);
                      await _saveToFile(context, filePath, name);
                    },
                  ),
                _action(
                  sheetCtx,
                  icon: Icons.content_copy_outlined,
                  label: isFile ? '复制路径' : '复制内容',
                  onTap: () async {
                    Navigator.pop(sheetCtx);
                    await Clipboard.setData(
                        ClipboardData(text: isFile ? filePath : (text ?? '')));
                    if (context.mounted) {
                      Toast.success(context, isFile ? '路径已复制' : '内容已复制');
                    }
                  },
                ),
                _action(
                  sheetCtx,
                  icon: Icons.share_outlined,
                  label: '分享到其他应用',
                  onTap: () async {
                    Navigator.pop(sheetCtx);
                    await _shareToSystem(context,
                        filePath: isFile ? filePath : null, text: text);
                  },
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Widget _action(
  BuildContext context, {
  required IconData icon,
  required String label,
  required VoidCallback onTap,
}) {
  final bool dark = Theme.of(context).brightness == Brightness.dark;
  return Material(
    type: MaterialType.transparency,
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: dark
                    ? Colors.white.withValues(alpha: 0.12)
                    : const Color(0xFFF2F2F7),
                border: Border.all(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.22)
                      : const Color(0xFFE5E5EA),
                ),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                icon,
                size: 19,
                color: dark ? const Color(0xFFE5E5EA) : const Color(0xFF3A3A3C),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
            Icon(Icons.chevron_right,
                size: 20, color: dark ? Colors.white38 : Colors.black26),
          ],
        ),
      ),
    ),
  );
}

/// 保存到文件：系统文件选择器选位置（Android SAF），写入字节
Future<void> _saveToFile(
    BuildContext context, String filePath, String name) async {
  try {
    final Uint8List bytes = await File(filePath).readAsBytes();
    final String? saved = await FilePicker.platform.saveFile(
      dialogTitle: '保存到文件',
      fileName: name,
      bytes: bytes,
    );
    if (saved == null) return; // 用户取消
    if (context.mounted) Toast.success(context, '已保存到文件');
  } catch (e) {
    if (context.mounted) Toast.error(context, '保存失败：$e');
  }
}

Future<void> _shareToSystem(
  BuildContext context, {
  String? filePath,
  String? text,
}) async {
  try {
    await SharePlus.instance.share(
      filePath != null
          ? ShareParams(files: [XFile(filePath)])
          : ShareParams(text: text ?? ''),
    );
  } catch (e) {
    if (context.mounted) Toast.error(context, '分享失败：$e');
  }
}

String _fmtSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}
