import 'dart:async';
import '../../platform/io_shim.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../config/theme.dart';
import '../../models/file.dart';
import '../../services/local/db_service.dart';
import '../common/file_type_icon.dart';
import '../common/toast.dart';

/// 已选中的一个附件（真实本地路径 + 展示名），发送时沿用现有落库逻辑
class PickedAttachment {
  final String path;
  final String name;
  const PickedAttachment({required this.path, required this.name});
}

/// 打开 TG 式附件弹层：相册网格直接预览多选，底部胶囊分类栏
/// （相册/文件/视频/音频），可上滑展开全屏、下滑收起关闭。
/// 返回选中的附件列表，取消返回 null。
Future<List<PickedAttachment>?> showAttachmentSheet(BuildContext context) {
  return showModalBottomSheet<List<PickedAttachment>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    builder: (_) => const _AttachmentSheet(),
  );
}

enum _Cat { album, files, video, audio }

extension _CatX on _Cat {
  String get label {
    switch (this) {
      case _Cat.album:
        return '相册';
      case _Cat.files:
        return '文件';
      case _Cat.video:
        return '视频';
      case _Cat.audio:
        return '音频';
    }
  }

  IconData get icon {
    switch (this) {
      case _Cat.album:
        return Icons.photo_library_outlined;
      case _Cat.files:
        return Icons.folder_outlined;
      case _Cat.video:
        return Icons.movie_outlined;
      case _Cat.audio:
        return Icons.audiotrack_outlined;
    }
  }

  RequestType? get requestType {
    switch (this) {
      case _Cat.album:
        return RequestType.image;
      case _Cat.video:
        return RequestType.video;
      case _Cat.audio:
        return RequestType.audio;
      case _Cat.files:
        return null;
    }
  }
}

/// 一条已选记录：相册类持有 AssetEntity（发送时再取真实文件），
/// 文件类直接持有路径。Map 插入顺序即勾选顺序，角标序号由此而来。
class _Sel {
  final String key;
  final String name;
  final AssetEntity? asset;
  final String? path;
  final bool fromPicker;
  const _Sel({
    required this.key,
    required this.name,
    this.asset,
    this.path,
    this.fromPicker = false,
  });
}

/// 某类媒体（图片/视频/音频）的分页加载状态
class _MediaState {
  AssetPathEntity? album;
  List<AssetEntity> items = [];
  int total = 0;
  int page = 0;
  bool loading = false;
  bool loaded = false;
  String? error;
  bool get hasMore => items.length < total;
}

class _AttachmentSheet extends StatefulWidget {
  const _AttachmentSheet();

  @override
  State<_AttachmentSheet> createState() => _AttachmentSheetState();
}

class _AttachmentSheetState extends State<_AttachmentSheet>
    with WidgetsBindingObserver {
  static const Color _accent = Color(0xFF3390EC); // TG 蓝
  static const int _pageSize = 60;

  // Web 无相册读取（photo_manager 不支持），默认停在文件分类
  _Cat _cat = kIsWeb ? _Cat.files : _Cat.album;
  PermissionState? _perm;
  bool _permLoading = true;
  bool _sending = false;
  bool _closing = false;

  final Map<String, _Sel> _selected = {};
  final Map<RequestType, _MediaState> _media = {
    RequestType.image: _MediaState(),
    RequestType.video: _MediaState(),
    RequestType.audio: _MediaState(),
  };
  final Map<String, Future<Uint8List?>> _thumbs = {};

  List<FileModel> _recent = [];
  bool _recentLoading = true;

  bool get _hasAccess =>
      _perm == PermissionState.authorized || _perm == PermissionState.limited;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统设置授权回来后自动刷新权限状态
    if (state == AppLifecycleState.resumed &&
        _perm != null &&
        !_hasAccess) {
      _requestPermission();
    }
  }

  Future<void> _init() async {
    unawaited(_loadRecent());
    await _requestPermission();
  }

  Future<void> _requestPermission() async {
    if (kIsWeb) {
      // photo_manager 无 Web 实现：相册/视频/音频分类显示无权限说明，
      // 文件分类走浏览器文件选择，功能不中断
      if (mounted) {
        setState(() {
          _perm = PermissionState.denied;
          _permLoading = false;
        });
      }
      return;
    }
    try {
      final PermissionState state =
          await PhotoManager.requestPermissionExtend();
      if (!mounted) return;
      setState(() {
        _perm = state;
        _permLoading = false;
      });
      if (_hasAccess) {
        final RequestType? type = _cat.requestType;
        if (type != null) unawaited(_loadMedia(type));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _perm = PermissionState.denied;
        _permLoading = false;
      });
    }
  }

  Future<void> _loadRecent() async {
    try {
      final List<FileModel> files = await DBService().getAllFiles();
      if (!mounted) return;
      setState(() {
        _recent = files.take(50).toList();
        _recentLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _recentLoading = false);
    }
  }

  Future<void> _loadMedia(RequestType type) async {
    final _MediaState s = _media[type]!;
    if (s.loading || s.loaded) return;
    s.loading = true;
    try {
      final List<AssetPathEntity> paths = await PhotoManager.getAssetPathList(
        type: type,
        onlyAll: true,
        filterOption: FilterOptionGroup(
          orders: const [
            OrderOption(type: OrderOptionType.createDate, asc: false),
          ],
        ),
      );
      if (paths.isEmpty) {
        s.loaded = true;
        return;
      }
      s.album = paths.first;
      s.total = await s.album!.assetCountAsync;
      s.items = await s.album!.getAssetListPaged(page: 0, size: _pageSize);
      s.page = 0;
      s.loaded = true;
      s.error = null;
    } catch (e) {
      s.error = '$e';
    } finally {
      s.loading = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _loadMore(RequestType type) async {
    final _MediaState s = _media[type]!;
    if (!s.loaded || s.loading || !s.hasMore || s.album == null) return;
    s.loading = true;
    try {
      final int next = s.page + 1;
      final List<AssetEntity> more =
          await s.album!.getAssetListPaged(page: next, size: _pageSize);
      s.items = [...s.items, ...more];
      s.page = next;
    } catch (_) {
      // 分页失败静默，下次滚动再试
    } finally {
      s.loading = false;
      if (mounted) setState(() {});
    }
  }

  Future<Uint8List?> _thumb(AssetEntity asset) {
    return _thumbs.putIfAbsent(
      asset.id,
      () => asset.thumbnailDataWithSize(const ThumbnailSize.square(240)),
    );
  }

  void _toggle(_Sel sel) {
    setState(() {
      if (_selected.containsKey(sel.key)) {
        _selected.remove(sel.key);
      } else {
        _selected[sel.key] = sel;
      }
    });
  }

  String _assetName(AssetEntity asset) {
    final String? title = asset.title;
    if (title != null && title.isNotEmpty) return title;
    final int ts = asset.createDateTime.millisecondsSinceEpoch;
    switch (asset.type) {
      case AssetType.video:
        return '视频_$ts.mp4';
      case AssetType.audio:
        return '音频_$ts.m4a';
      default:
        return '图片_$ts.jpg';
    }
  }

  Future<void> _pickFromStorage() async {
    try {
      final FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: true,
        withData: kIsWeb, // Web 无本地路径，靠字节落内存文件系统
      );
      if (result == null || !mounted) return;
      final Map<String, _Sel> picked = {};
      for (final PlatformFile f in result.files) {
        String? path = f.path;
        if (path == null && f.bytes != null) {
          path =
              '${await appDocumentsPath()}/picked/${DateTime.now().millisecondsSinceEpoch}_${f.name}';
          await File(path).writeAsBytes(f.bytes!);
        }
        if (path == null) continue;
        picked['file:$path'] = _Sel(
          key: 'file:$path',
          name: f.name,
          path: path,
          fromPicker: true,
        );
      }
      if (!mounted) return;
      setState(() => _selected.addAll(picked));
    } catch (e) {
      if (mounted) Toast.error(context, '选择文件失败：$e');
    }
  }

  Future<void> _send() async {
    if (_selected.isEmpty || _sending) return;
    setState(() => _sending = true);
    final List<PickedAttachment> result = [];
    for (final _Sel sel in _selected.values) {
      String? path = sel.path;
      if (path == null && sel.asset != null) {
        final file = await sel.asset!.file; // photo_manager 的 dart:io File
        path = file?.path;
      }
      if (path != null && File(path).existsSync()) {
        result.add(PickedAttachment(path: path, name: sel.name));
      }
    }
    if (!mounted) return;
    if (result.isEmpty) {
      setState(() => _sending = false);
      Toast.warning(context, '所选文件已不存在，无法发送');
      return;
    }
    Navigator.pop(context, result);
  }

  void _switchCat(_Cat cat) {
    if (_cat == cat) return;
    setState(() => _cat = cat);
    final RequestType? type = cat.requestType;
    if (type != null && _hasAccess) unawaited(_loadMedia(type));
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Map<String, int> order = {
      for (int i = 0; i < _selected.keys.length; i++)
        _selected.keys.elementAt(i): i + 1,
    };

    return DraggableScrollableSheet(
      initialChildSize: 0.56,
      minChildSize: 0.28,
      maxChildSize: 0.94,
      snap: true,
      snapSizes: const [0.56, 0.94],
      expand: false,
      builder: (BuildContext context, ScrollController scrollController) {
        return NotificationListener<DraggableScrollableNotification>(
          onNotification: (DraggableScrollableNotification n) {
            // 下滑到最小高度即关闭（TG 手感）
            if (n.extent <= 0.285 && !_closing) {
              _closing = true;
              Navigator.pop(context);
            }
            return false;
          },
          // 块3：玻璃主题毛玻璃半透明面，非玻璃实色（GlassSurface 内判断）
          child: GlassSurface(
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(24)),
            child: Stack(
              children: [
                Column(
                  children: [
                    _header(dark),
                    Expanded(
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey<_Cat>(_cat),
                        tween: Tween<double>(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        builder: (_, double t, Widget? child) => Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, (1 - t) * 14),
                            child: child,
                          ),
                        ),
                        child: _content(dark, scrollController, order),
                      ),
                    ),
                  ],
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: _categoryBar(dark),
                    ),
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: 92,
                  child: _sendPill(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _header(bool dark) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 10),
        Container(
          width: 40,
          height: 5,
          decoration: BoxDecoration(
            color: dark ? Colors.white24 : Colors.black12,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 12, 6),
          child: Row(
            children: [
              Text(
                _cat.label,
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              if (_selected.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  '已选 ${_selected.length}',
                  style: const TextStyle(fontSize: 13, color: _accent),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(_selected.clear),
                  child: const Text('清除'),
                ),
              ] else
                const Spacer(),
            ],
          ),
        ),
      ],
    );
  }

  /// 底部胶囊分类栏：选中高亮块滑动切换
  Widget _categoryBar(bool dark) {
    return Container(
      height: 58,
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF2C2C2E) : const Color(0xFFF0F0F3),
        borderRadius: BorderRadius.circular(29),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.35 : 0.10),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double itemW = constraints.maxWidth / _Cat.values.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                left: itemW * _cat.index + 4,
                top: 4,
                width: itemW - 8,
                height: 50,
                child: Container(
                  decoration: BoxDecoration(
                    color: dark ? Colors.white : Colors.black,
                    borderRadius: BorderRadius.circular(25),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final _Cat cat in _Cat.values)
                    SizedBox(
                      width: itemW,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _switchCat(cat),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              cat.icon,
                              size: 21,
                              color: _cat == cat
                                  ? (dark ? Colors.black : Colors.white)
                                  : (dark ? Colors.white60 : Colors.black54),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              cat.label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: _cat == cat
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                                color: _cat == cat
                                    ? (dark ? Colors.black : Colors.white)
                                    : (dark
                                        ? Colors.white60
                                        : Colors.black54),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _sendPill() {
    final bool show = _selected.isNotEmpty;
    return AnimatedScale(
      scale: show ? 1 : 0.6,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutBack,
      child: AnimatedOpacity(
        opacity: show ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: IgnorePointer(
          ignoring: !show,
          child: Material(
            color: _accent,
            borderRadius: BorderRadius.circular(26),
            elevation: 6,
            shadowColor: _accent.withValues(alpha: 0.45),
            child: InkWell(
              borderRadius: BorderRadius.circular(26),
              onTap: _send,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_sending)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    else
                      const Icon(Icons.send, size: 17, color: Colors.white),
                    const SizedBox(width: 7),
                    Text(
                      '发送 ${_selected.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(
      bool dark, ScrollController scrollController, Map<String, int> order) {
    switch (_cat) {
      case _Cat.files:
        return _filesContent(dark, scrollController, order);
      case _Cat.album:
      case _Cat.video:
        return _mediaGrid(dark, scrollController, order);
      case _Cat.audio:
        return _audioList(dark, scrollController, order);
    }
  }

  /// 非滚动状态（加载/空/无权限）也挂上弹层滚动控制器，保证可拖拽展开收起
  Widget _placeholder(ScrollController scrollController, Widget child) {
    return ListView(
      controller: scrollController,
      physics: const ClampingScrollPhysics(),
      children: [
        SizedBox(height: 260, child: Center(child: child)),
        const SizedBox(height: 90),
      ],
    );
  }

  Widget _permissionView(ScrollController scrollController) {
    return _placeholder(
      scrollController,
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.photo_library_outlined,
                size: 46, color: Colors.grey),
            const SizedBox(height: 14),
            const Text(
              '需要相册权限才能直接预览选择',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            const Text(
              '授权后可在这里浏览相册、视频与音频；\n也可以先去「文件」分类从内部存储选择。',
              style: TextStyle(fontSize: 13, color: Colors.grey, height: 1.5),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: () => PhotoManager.openSetting(),
                  child: const Text('去系统设置'),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: _requestPermission,
                  child: const Text('重新授权'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _limitedBanner(bool dark) {
    if (_perm != PermissionState.limited) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text('仅可访问你选中的部分照片',
                style: TextStyle(fontSize: 13, color: _accent)),
          ),
          GestureDetector(
            onTap: () => PhotoManager.openSetting(),
            child: const Text('管理',
                style: TextStyle(
                    fontSize: 13,
                    color: _accent,
                    fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _mediaGrid(
      bool dark, ScrollController scrollController, Map<String, int> order) {
    if (_permLoading) {
      return _placeholder(
          scrollController, const CircularProgressIndicator());
    }
    if (!_hasAccess) return _permissionView(scrollController);
    final RequestType type = _cat.requestType!;
    final _MediaState s = _media[type]!;
    if (!s.loaded && s.error == null) {
      return _placeholder(
          scrollController, const CircularProgressIndicator());
    }
    if (s.error != null) {
      return _placeholder(
        scrollController,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('读取相册失败', style: TextStyle(fontSize: 15)),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () {
                s.error = null;
                unawaited(_loadMedia(type));
                setState(() {});
              },
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (s.items.isEmpty) {
      return _placeholder(
        scrollController,
        Text(_cat == _Cat.album ? '相册里还没有图片' : '还没有视频',
            style: const TextStyle(color: Colors.grey)),
      );
    }
    return Column(
      children: [
        _limitedBanner(dark),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (ScrollNotification n) {
              if (n.metrics.extentAfter < 900) unawaited(_loadMore(type));
              return false;
            },
            child: GridView.builder(
              controller: scrollController,
              physics: const ClampingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(2, 0, 2, 96),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              itemCount: s.items.length,
              itemBuilder: (BuildContext context, int i) {
                final AssetEntity asset = s.items[i];
                final String key = 'asset:${asset.id}';
                return _mediaCell(dark, asset, key, order[key]);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _mediaCell(bool dark, AssetEntity asset, String key, int? index) {
    final bool selected = index != null;
    return GestureDetector(
      onTap: () => _toggle(_Sel(
        key: key,
        name: _assetName(asset),
        asset: asset,
      )),
      onLongPress: () => _preview(asset),
      child: Stack(
        fit: StackFit.expand,
        children: [
          FutureBuilder<Uint8List?>(
            future: _thumb(asset),
            builder: (BuildContext context, AsyncSnapshot<Uint8List?> snap) {
              final Uint8List? data = snap.data;
              if (data == null) {
                return Container(
                  color: dark ? Colors.white10 : Colors.black.withValues(alpha: 0.05),
                  child: const Icon(Icons.image_outlined,
                      color: Colors.grey, size: 26),
                );
              }
              return Image.memory(
                data,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              );
            },
          ),
          AnimatedOpacity(
            opacity: selected ? 1 : 0,
            duration: const Duration(milliseconds: 180),
            child: Container(color: _accent.withValues(alpha: 0.28)),
          ),
          if (asset.type == AssetType.video)
            Positioned(
              left: 6,
              bottom: 5,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.play_arrow, size: 12, color: Colors.white),
                    const SizedBox(width: 2),
                    Text(
                      _fmtDuration(asset.duration),
                      style:
                          const TextStyle(fontSize: 11, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          Positioned(
            top: 6,
            right: 6,
            child: _badge(index),
          ),
        ],
      ),
    );
  }

  /// 勾选角标：未选空心圈，选中蓝底白序号，带缩放动画
  Widget _badge(int? index) {
    final bool selected = index != null;
    return AnimatedScale(
      scale: selected ? 1 : 0.82,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 24,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selected ? _accent : Colors.black26,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 4,
            ),
          ],
        ),
        child: selected
            ? Text(
                '$index',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              )
            : null,
      ),
    );
  }

  Future<void> _preview(AssetEntity asset) async {
    final Uint8List? data =
        await asset.thumbnailDataWithSize(const ThumbnailSize.square(900));
    if (!mounted || data == null) return;
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (BuildContext ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        child: GestureDetector(
          onTap: () => Navigator.pop(ctx),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.memory(data, fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }

  Widget _audioList(
      bool dark, ScrollController scrollController, Map<String, int> order) {
    if (_permLoading) {
      return _placeholder(
          scrollController, const CircularProgressIndicator());
    }
    if (!_hasAccess) return _permissionView(scrollController);
    final _MediaState s = _media[RequestType.audio]!;
    if (!s.loaded && s.error == null) {
      return _placeholder(
          scrollController, const CircularProgressIndicator());
    }
    if (s.items.isEmpty) {
      return _placeholder(
        scrollController,
        const Text('还没有音频', style: TextStyle(color: Colors.grey)),
      );
    }
    return Column(
      children: [
        _limitedBanner(dark),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (ScrollNotification n) {
              if (n.metrics.extentAfter < 900) {
                unawaited(_loadMore(RequestType.audio));
              }
              return false;
            },
            child: ListView.builder(
              controller: scrollController,
              physics: const ClampingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 96),
              itemCount: s.items.length,
              itemBuilder: (BuildContext context, int i) {
                final AssetEntity asset = s.items[i];
                final String key = 'asset:${asset.id}';
                final String name = _assetName(asset);
                return _fileRow(
                  dark: dark,
                  leading: FileTypeIcon(
                    filename: name.contains('.') ? name : '$name.m4a',
                    size: 42,
                  ),
                  title: name,
                  subtitle:
                      '${_fmtDuration(asset.duration)} · ${_fmtDate(asset.createDateTime)}',
                  index: order[key],
                  onTap: () => _toggle(_Sel(
                    key: key,
                    name: name,
                    asset: asset,
                  )),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _filesContent(
      bool dark, ScrollController scrollController, Map<String, int> order) {
    final List<_Sel> pickerSel =
        _selected.values.where((_Sel s) => s.fromPicker).toList();
    return ListView(
      controller: scrollController,
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 96),
      children: [
        _fileRow(
          dark: dark,
          leading: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: _accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.folder_outlined, color: _accent, size: 24),
          ),
          title: '内部存储',
          subtitle: '从系统文件选择，可多选',
          index: null,
          showBadge: false,
          trailing: const Icon(Icons.chevron_right, color: Colors.grey),
          onTap: _pickFromStorage,
        ),
        if (pickerSel.isNotEmpty) ...[
          _sectionTitle('已选文件'),
          for (final _Sel sel in pickerSel)
            _fileRow(
              dark: dark,
              leading: FileTypeIcon(filename: sel.name, size: 42),
              title: sel.name,
              subtitle: FileTypeIcon.labelFor(sel.name),
              index: order[sel.key],
              onTap: () => _toggle(sel),
            ),
        ],
        _sectionTitle('最近文件'),
        if (_recentLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_recent.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text('暂无最近文件，可从内部存储选择',
                  style: TextStyle(color: Colors.grey)),
            ),
          )
        else
          for (final FileModel f in _recent)
            _recentRow(dark, f, order),
      ],
    );
  }

  Widget _recentRow(bool dark, FileModel f, Map<String, int> order) {
    final String key = 'recent:${f.id}';
    final bool exists = File(f.url).existsSync();
    return _fileRow(
      dark: dark,
      leading: FileTypeIcon(filename: f.filename, size: 42),
      title: f.filename,
      subtitle:
          '${f.formattedSize} · ${FileTypeIcon.labelFor(f.filename)} · ${_fmtDate(f.createdAt)}${exists ? '' : ' · 本地文件缺失'}',
      index: order[key],
      onTap: () {
        if (!exists) {
          Toast.warning(context, '本地文件不存在');
          return;
        }
        _toggle(_Sel(key: key, name: f.filename, path: f.url));
      },
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
      child: Text(
        text,
        style: const TextStyle(
            fontSize: 13, fontWeight: FontWeight.w600, color: Colors.grey),
      ),
    );
  }

  Widget _fileRow({
    required bool dark,
    required Widget leading,
    required String title,
    required String subtitle,
    required int? index,
    required VoidCallback onTap,
    bool showBadge = true,
    Widget? trailing,
  }) {
    final bool selected = index != null;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? _accent.withValues(alpha: dark ? 0.18 : 0.10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            SizedBox(width: 44, child: Center(child: leading)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
            if (trailing != null) trailing,
            if (showBadge) _badge(index),
          ],
        ),
      ),
    );
  }

  String _fmtDuration(int seconds) {
    if (seconds <= 0) return '0:00';
    final int h = seconds ~/ 3600;
    final int m = (seconds % 3600) ~/ 60;
    final int s = seconds % 60;
    final String ss = s.toString().padLeft(2, '0');
    if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
    return '$m:$ss';
  }

  String _fmtDate(DateTime d) {
    final DateTime now = DateTime.now();
    if (d.year == now.year) return '${d.month}月${d.day}日';
    return '${d.year}年${d.month}月${d.day}日';
  }
}
