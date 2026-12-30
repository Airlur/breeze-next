import '../../platform/io_shim.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_gallery_saver_plus/image_gallery_saver_plus.dart';
import '../../models/file.dart';
import '../common/confirm_dialog.dart';
import '../common/share_sheet.dart';
import '../common/toast.dart';

/// App 内图片查看页（块5）：黑底沉浸、双指缩放/双击放大、下滑关闭，
/// 底部保存到相册 / 分享 / 删除（二次确认），不用系统图库样式。
/// [onDelete] 由调用方真正删消息或删文件；为 null 时不显示删除按钮。
/// 删除确认在本页做，确认后调用 [onDelete] 并关闭本页（撤销提示由调用方发）。
class ImageViewerScreen extends StatefulWidget {
  final FileModel file;
  final Future<void> Function()? onDelete;
  const ImageViewerScreen({super.key, required this.file, this.onDelete});

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  final TransformationController _transform = TransformationController();
  bool _chromeVisible = true;
  double _dragDy = 0;
  bool _saving = false;

  double get _scale => _transform.value.getMaxScaleOnAxis();
  bool get _zoomed => _scale > 1.01;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransform);
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  }

  @override
  void dispose() {
    _transform.removeListener(_onTransform);
    _transform.dispose();
    super.dispose();
  }

  void _onTransform() {
    // 缩放状态变化时刷新（决定下滑关闭是否启用、chrome 是否隐藏）
    if (mounted) setState(() {});
  }

  void _onDoubleTapDown(TapDownDetails details) {
    if (_zoomed) {
      _transform.value = Matrix4.identity();
    } else {
      final Offset pos = details.localPosition;
      const double scale = 2.5;
      _transform.value = Matrix4.identity()
        ..translateByDouble(
            -pos.dx * (scale - 1), -pos.dy * (scale - 1), 0, 1)
        ..scaleByDouble(scale, scale, scale, 1);
    }
  }

  Future<void> _saveToAlbum() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final File f = File(widget.file.url);
      if (!await f.exists()) {
        if (mounted) Toast.warning(context, '本地文件不存在');
        return;
      }
      final Uint8List bytes = await f.readAsBytes();
      final String name = widget.file.filename.contains('.')
          ? widget.file.filename
              .substring(0, widget.file.filename.lastIndexOf('.'))
          : widget.file.filename;
      if (kIsWeb) {
        // Web 无相册，走浏览器下载保存
        final String? saved = await FilePicker.platform.saveFile(
          dialogTitle: '保存图片',
          fileName: widget.file.filename,
          bytes: bytes,
        );
        if (saved != null && mounted) Toast.success(context, '已保存');
        return;
      }
      final dynamic result = await ImageGallerySaverPlus.saveImage(
        bytes,
        quality: 100,
        name: name,
      );
      if (!mounted) return;
      if (result is Map && result['isSuccess'] == true) {
        Toast.success(context, '已保存到相册');
      } else {
        Toast.error(context, '保存失败');
      }
    } catch (e) {
      if (mounted) Toast.error(context, '保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _share() async {
    await showShareSheet(
      context,
      title: '分享图片',
      filePath: widget.file.url,
      fileName: widget.file.filename,
    );
  }

  Future<void> _delete() async {
    final bool ok = await showConfirmDialog(
      context,
      title: '删除图片',
      content: '确定删除「${widget.file.filename}」吗？',
      confirmText: '删除',
    );
    if (!ok || !mounted) return;
    await widget.onDelete?.call();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final double dragRatio = (_dragDy / 320).clamp(0.0, 1.0);
    final bool showChrome = _chromeVisible && _dragDy == 0;
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: 1 - dragRatio * 0.55),
      body: Stack(
        children: [
          // 图片区：单击切换顶/底栏，双击缩放，未放大时下滑关闭
          Positioned.fill(
            child: GestureDetector(
              onTap: () =>
                  setState(() => _chromeVisible = !_chromeVisible),
              onDoubleTapDown: _onDoubleTapDown,
              onDoubleTap: () {},
              onVerticalDragUpdate: _zoomed
                  ? null
                  : (details) {
                      setState(() {
                        _dragDy =
                            (_dragDy + details.delta.dy).clamp(0.0, 480.0);
                      });
                    },
              onVerticalDragEnd: _zoomed
                  ? null
                  : (details) {
                      final double velocity =
                          details.primaryVelocity ?? 0;
                      if (_dragDy > 120 || velocity > 700) {
                        Navigator.pop(context);
                      } else {
                        setState(() => _dragDy = 0);
                      }
                    },
              child: Transform.translate(
                offset: Offset(0, _dragDy),
                child: InteractiveViewer(
                  transformationController: _transform,
                  minScale: 1,
                  maxScale: 5,
                  panEnabled: _zoomed,
                  child: Center(
                    child: Hero(
                      tag: 'image_${widget.file.id}',
                      child: Image(
                        image: localImageProvider(widget.file.url),
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.broken_image_outlined,
                                color: Colors.white54, size: 56),
                            SizedBox(height: 12),
                            Text('图片无法打开',
                                style: TextStyle(color: Colors.white54)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // 顶栏：返回 + 文件名（Positioned 贴顶，SafeArea 避开状态栏）
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AnimatedOpacity(
            opacity: showChrome ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !showChrome,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black54, Colors.transparent],
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back,
                            color: Colors.white),
                        tooltip: '返回',
                        onPressed: () => Navigator.pop(context),
                      ),
                      Expanded(
                        child: Text(
                          widget.file.filename,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 15),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                  ),
                ),
              ),
            ),
            ),
          ),
          // 底栏：保存 / 分享 / 删除
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedOpacity(
              opacity: showChrome ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: IgnorePointer(
                ignoring: !showChrome,
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Colors.black54, Colors.transparent],
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 18, 24, 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _bottomAction(
                            icon: _saving
                                ? Icons.hourglass_top_outlined
                                : Icons.download_outlined,
                            label: _saving ? '保存中' : '保存',
                            onTap: _saveToAlbum,
                          ),
                          _bottomAction(
                            icon: Icons.share_outlined,
                            label: '分享',
                            onTap: _share,
                          ),
                          if (widget.onDelete != null)
                            _bottomAction(
                              icon: Icons.delete_outline,
                              label: '删除',
                              color: const Color(0xFFF87171),
                              onTap: _delete,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color color = Colors.white,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(color: color, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
