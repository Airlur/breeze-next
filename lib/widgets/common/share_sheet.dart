import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/theme.dart';
import '../../platform/io_shim.dart';
import '../../services/local/order_prefs.dart';
import 'file_type_icon.dart';
import 'toast.dart';

/// QQ 式分享面板：顶部预览（图片缩略图/文件卡/文字）、应用横排
/// （微信/QQ/微博/X/抖音/小红书/B站/钉钉/飞书/Telegram 真 logo，
/// 长按拖拽排序并保存，点击调系统分享）、其他应用打开、保存、复制。
/// 兼容现有调用签名，并支持文字 / 文件 / 图片（图片按扩展名识别，
/// 也可显式传 [imagePath]）。二维码页分享不套娃由 qr_screen 处理，
/// 本面板只提供 API。
Future<void> showShareSheet(
  BuildContext context, {
  required String title,
  String? filePath,
  String? fileName,
  String? subtitle,
  String? text,
  String? imagePath,
}) async {
  final String? effectivePath =
      (imagePath != null && imagePath.isNotEmpty) ? imagePath : filePath;
  final bool isFile = effectivePath != null && effectivePath.isNotEmpty;
  final String name =
      fileName ?? (isFile ? effectivePath.split('/').last : title);
  final bool isImage = isFile &&
      (imagePath != null && imagePath.isNotEmpty ||
          _isImageName(name));
  String? sizeText;
  if (isFile) {
    final File f = File(effectivePath);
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
      final Color subColor =
          dark ? Colors.white60 : const Color(0xFF667085);

      Future<void> shareViaSystem() async {
        Navigator.pop(sheetCtx);
        await _shareToSystem(context,
            filePath: isFile ? effectivePath : null, text: text);
      }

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
                // 顶部预览
                _preview(
                  dark: dark,
                  subColor: subColor,
                  isFile: isFile,
                  isImage: isImage,
                  name: name,
                  path: effectivePath,
                  text: text,
                  previewSub: previewSub,
                ),
                const SizedBox(height: 16),
                // 应用横排：真 logo，长按拖拽排序（顺序持久化），点击调系统分享
                _ShareAppRow(onTapApp: shareViaSystem),
                const SizedBox(height: 8),
                Divider(
                    height: 1,
                    color: dark
                        ? Colors.white.withValues(alpha: 0.12)
                        : Colors.black.withValues(alpha: 0.08)),
                const SizedBox(height: 6),
                // 其他应用打开 / 保存 / 复制
                _action(
                  sheetCtx,
                  icon: Icons.open_in_new_outlined,
                  label: '其他应用打开',
                  onTap: shareViaSystem,
                ),
                _action(
                  sheetCtx,
                  icon: Icons.save_outlined,
                  label: '保存',
                  onTap: () async {
                    Navigator.pop(sheetCtx);
                    if (isFile) {
                      await _saveToFile(context, effectivePath, name);
                    } else {
                      await _saveTextToFile(context, text ?? '', title);
                    }
                  },
                ),
                _action(
                  sheetCtx,
                  icon: Icons.content_copy_outlined,
                  label: '复制',
                  onTap: () async {
                    Navigator.pop(sheetCtx);
                    await Clipboard.setData(
                        ClipboardData(text: isFile ? effectivePath : (text ?? '')));
                    if (context.mounted) {
                      Toast.success(context, isFile ? '路径已复制' : '内容已复制');
                    }
                  },
                ),
                const SizedBox(height: 8),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.pop(sheetCtx),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: dark
                            ? Colors.white.withValues(alpha: 0.10)
                            : Colors.black.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Text('取消',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Widget _preview({
  required bool dark,
  required Color subColor,
  required bool isFile,
  required bool isImage,
  required String name,
  required String? path,
  required String? text,
  required String previewSub,
}) {
  final BoxDecoration cardDeco = BoxDecoration(
    color: dark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.04),
    border: Border.all(
      color: dark
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.black.withValues(alpha: 0.08),
    ),
    borderRadius: BorderRadius.circular(18),
  );
  // 图片：顶部大图预览 + 名称/大小
  if (isImage && path != null && File(path).existsSync()) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: cardDeco,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image(
              image: localImageProvider(path),
              height: 160,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox(
                height: 80,
                child: Icon(Icons.image_outlined, size: 36),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          if (previewSub.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(previewSub, style: TextStyle(fontSize: 13, color: subColor)),
          ],
        ],
      ),
    );
  }
  return Container(
    padding: const EdgeInsets.all(14),
    decoration: cardDeco,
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
                  fontWeight: isFile ? FontWeight.w600 : FontWeight.w400,
                  height: 1.35,
                ),
              ),
              if (previewSub.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(previewSub,
                    style: TextStyle(fontSize: 13, color: subColor)),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// 分享应用：key 同时是 logo 资源名（assets/logos/<key>.svg，
/// 真 App 图标式：品牌底色 + 真 logo 路径，整块呈现）与排序持久化 key。
class _ShareApp {
  final String key;
  final String label;
  const _ShareApp(this.key, this.label);
}

const List<_ShareApp> _shareApps = [
  _ShareApp('wechat', '微信'),
  _ShareApp('qq', 'QQ'),
  _ShareApp('weibo', '微博'),
  _ShareApp('x', 'X'),
  _ShareApp('douyin', '抖音'),
  _ShareApp('xiaohongshu', '小红书'),
  _ShareApp('bilibili', 'B站'),
  _ShareApp('dingtalk', '钉钉'),
  _ShareApp('feishu', '飞书'),
  _ShareApp('telegram', 'Telegram'),
];

const String _shareOrderKey = 'share_app_order';

/// 应用横排：长按拖拽排序（ReorderableListView 自带让位动画），
/// 顺序存 SharedPreferences，下次打开保持。
class _ShareAppRow extends StatefulWidget {
  final VoidCallback onTapApp;
  const _ShareAppRow({required this.onTapApp});

  @override
  State<_ShareAppRow> createState() => _ShareAppRowState();
}

class _ShareAppRowState extends State<_ShareAppRow> {
  List<_ShareApp> _apps = _shareApps;

  @override
  void initState() {
    super.initState();
    _loadOrder();
  }

  Future<void> _loadOrder() async {
    final List<String> order = await OrderPrefs.load(
        _shareOrderKey, [for (final a in _shareApps) a.key]);
    if (!mounted) return;
    setState(() {
      _apps = [
        for (final String key in order)
          _shareApps.firstWhere((a) => a.key == key),
      ];
    });
  }

  void _onReorder(int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) newIndex--;
      final _ShareApp app = _apps.removeAt(oldIndex);
      _apps.insert(newIndex, app);
    });
    OrderPrefs.save(_shareOrderKey, [for (final a in _apps) a.key]);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 78,
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        buildDefaultDragHandles: false,
        itemCount: _apps.length,
        onReorder: _onReorder,
        // 拖起时放大+阴影，让位动画由 ReorderableListView 平滑完成
        proxyDecorator: (child, index, animation) {
          return AnimatedBuilder(
            animation: animation,
            builder: (_, Widget? child) {
              final double t = Curves.easeOut.transform(animation.value);
              return Transform.scale(
                scale: 1 + 0.08 * t,
                child: Material(
                  type: MaterialType.transparency,
                  elevation: 8 * t,
                  borderRadius: BorderRadius.circular(16),
                  child: child,
                ),
              );
            },
            child: child,
          );
        },
        itemBuilder: (context, index) {
          final _ShareApp app = _apps[index];
          return ReorderableDelayedDragStartListener(
            key: ValueKey<String>(app.key),
            index: index,
            child: _appItem(app,
                dark: Theme.of(context).brightness == Brightness.dark,
                onTap: widget.onTapApp),
          );
        },
      ),
    );
  }
}

Widget _appItem(_ShareApp app,
    {required bool dark, required VoidCallback onTap}) {
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: SizedBox(
      width: 68,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // logo 自带品牌底色整块呈现（像真 App 图标），不再套淡色底；
          // 前景细边框让白底图标（QQ/微博/飞书）在浅色面板上也有边界。
          Container(
            width: 52,
            height: 52,
            foregroundDecoration: BoxDecoration(
              border: Border.all(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.black.withValues(alpha: 0.08)),
              borderRadius: BorderRadius.circular(14),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SvgPicture.asset(
                'assets/logos/${app.key}.svg',
                width: 52,
                height: 52,
                fit: BoxFit.cover,
                placeholderBuilder: (_) =>
                    const Icon(Icons.apps_outlined, size: 26),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(app.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12)),
        ],
      ),
    ),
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

bool _isImageName(String name) {
  final String lower = name.toLowerCase();
  return lower.endsWith('.jpg') ||
      lower.endsWith('.jpeg') ||
      lower.endsWith('.png') ||
      lower.endsWith('.gif') ||
      lower.endsWith('.webp') ||
      lower.endsWith('.bmp') ||
      lower.endsWith('.heic');
}

/// 保存到文件：系统文件选择器选位置（Android SAF），写入字节
Future<void> _saveToFile(
    BuildContext context, String filePath, String name) async {
  try {
    final Uint8List bytes = await File(filePath).readAsBytes();
    final String? saved = await FilePicker.platform.saveFile(
      dialogTitle: '保存',
      fileName: name,
      bytes: bytes,
    );
    if (saved == null) return; // 用户取消
    if (context.mounted) Toast.success(context, '已保存');
  } catch (e) {
    if (context.mounted) Toast.error(context, '保存失败：$e');
  }
}

/// 文字保存为 .txt
Future<void> _saveTextToFile(
    BuildContext context, String text, String title) async {
  try {
    final String? saved = await FilePicker.platform.saveFile(
      dialogTitle: '保存',
      fileName: '$title.txt',
      bytes: Uint8List.fromList(utf8.encode(text)),
    );
    if (saved == null) return;
    if (context.mounted) Toast.success(context, '已保存');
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
    if (filePath == null) {
      await SharePlus.instance.share(ShareParams(text: text ?? ''));
    } else if (kIsWeb) {
      // Web 本体在内存文件系统，按字节分享（浏览器分享/下载降级）
      final Uint8List bytes = await File(filePath).readAsBytes();
      await SharePlus.instance.share(ShareParams(files: [
        XFile.fromData(bytes, name: filePath.split('/').last),
      ]));
    } else {
      await SharePlus.instance.share(ShareParams(files: [XFile(filePath)]));
    }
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
