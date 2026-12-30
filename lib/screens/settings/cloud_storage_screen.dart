import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/device.dart';
import '../../models/file.dart';
import '../../services/local/db_service.dart';
import '../../services/local/storage_service.dart';
import '../../widgets/common/confirm_dialog.dart';
import '../../widgets/common/file_type_icon.dart';
import '../../widgets/common/toast.dart';
import '../home/home_controller.dart';
import 'file_management_screen.dart';

/// 云端存储详情（块6 TG 式布局）：
/// 总量环形图 + 分类占比条 + 大文件列表（格式图标/类型/上传时间/来源设备/大小/删除）。
/// 配额 10GB 为模拟，数值按本地文件真实统计；清理大文件真实删除本地文件。
class CloudStorageScreen extends StatefulWidget {
  const CloudStorageScreen({super.key});

  @override
  State<CloudStorageScreen> createState() => _CloudStorageScreenState();
}

/// 分类定义：名称、颜色、图标（TG 存储页式彩色图标盒）
class _Category {
  final String name;
  final Color color;
  final IconData icon;
  const _Category(this.name, this.color, this.icon);
}

const List<_Category> _categories = [
  _Category('图片', Color(0xFF4A90D9), Icons.image_outlined),
  _Category('视频', Color(0xFF9B6DD6), Icons.videocam_outlined),
  _Category('音频', Color(0xFF43A047), Icons.audiotrack_outlined),
  _Category('文件', Color(0xFFF2B705), Icons.insert_drive_file_outlined),
  _Category('其他', Color(0xFF8A94A6), Icons.folder_outlined),
];

class _CloudStorageScreenState extends State<CloudStorageScreen> {
  List<FileModel> _files = [];
  Map<String, String> _deviceNames = {};
  String _selfDeviceId = '';
  bool _loading = true;
  bool _showAllBig = false;
  final ScrollController _scroll = ScrollController();
  final GlobalKey _bigSectionKey = GlobalKey();

  // 模拟云端配额 10GB（服务器接入后以云端为准）
  static const int _quota = 10 * 1024 * 1024 * 1024;
  static const int _bigPreviewCount = 20;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    _selfDeviceId = context.read<HomeController>().selfDeviceId;
    final List<FileModel> files = await DBService().getAllFiles();
    final List<Device> devices = await DBService().getAllDevices();
    // 大文件按大小降序
    files.sort((a, b) => b.size.compareTo(a.size));
    if (!mounted) return;
    setState(() {
      _files = files;
      _deviceNames = {for (final d in devices) d.deviceId: d.deviceName};
      _loading = false;
    });
  }

  int get _used => _files.fold(0, (s, f) => s + f.size);

  /// 文件归类：图片/视频/音频按 mime，已知文档类后缀算「文件」，其余「其他」
  String _categoryOf(FileModel f) {
    if (f.isImage) return '图片';
    if (f.isVideo) return '视频';
    if (f.isAudio) return '音频';
    if (FileTypeIcon.iconNameFor(f.filename) != 'unknown') return '文件';
    return '其他';
  }

  Map<String, int> get _byCategory {
    final map = <String, int>{for (final c in _categories) c.name: 0};
    for (final f in _files) {
      final String name = _categoryOf(f);
      map[name] = map[name]! + f.size;
    }
    return map;
  }

  Map<String, int> get _countByCategory {
    final map = <String, int>{for (final c in _categories) c.name: 0};
    for (final f in _files) {
      final String name = _categoryOf(f);
      map[name] = map[name]! + 1;
    }
    return map;
  }

  String _fmt(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  String _percent(int part, int total) {
    if (total <= 0 || part <= 0) return '0%';
    final double p = part / total * 100;
    if (p < 0.1) return '<0.1%';
    return '${p.toStringAsFixed(p >= 10 ? 0 : 1)}%';
  }

  String _fmtTime(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}';
  }

  /// 来源设备：设备表映射名称，本机标注；查不到显示未知设备
  String _sourceOf(FileModel f) {
    final String? name = _deviceNames[f.uploadedBy];
    if (f.uploadedBy.isNotEmpty && f.uploadedBy == _selfDeviceId) {
      return name == null ? '本机' : '$name（本机）';
    }
    return name ?? '未知设备';
  }

  Future<void> _deleteFile(FileModel f) async {
    final bool ok = await showConfirmDialog(
      context,
      title: '删除文件',
      content: '确定删除「${f.filename}」吗？本地文件将一并删除。',
      confirmText: '删除',
    );
    if (!ok || !mounted) return;
    await StorageService().deleteFile(f.url);
    await DBService().deleteFile(f.id);
    if (!mounted) return;
    await context.read<HomeController>().reload();
    await _load();
    if (mounted) Toast.success(context, '已清理 ${f.filename}');
  }

  void _scrollToBigFiles() {
    final BuildContext? target = _bigSectionKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
      alignment: 0.05,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Map<String, int> categories = _byCategory;
    final Map<String, int> counts = _countByCategory;
    final int remain = math.max(0, _quota - _used);
    final List<FileModel> bigFiles =
        _showAllBig ? _files : _files.take(_bigPreviewCount).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('云端存储')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              children: [
                // ---- 总量卡：环形图 + 已用/总量/剩余 ----
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _UsageRing(
                              segments: [
                                for (final c in _categories)
                                  _RingSegment(
                                      categories[c.name]!, c.color),
                              ],
                              quota: _quota,
                              trackColor:
                                  scheme.onSurface.withValues(alpha: 0.10),
                              centerTop: _percent(_used, _quota),
                              centerBottom: '已用',
                              centerColor: scheme.onSurface,
                              mutedColor: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 20),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Text('云端用量',
                                          style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600)),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: scheme.primary
                                              .withValues(alpha: 0.12),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text('模拟配额',
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: scheme.primary)),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text('${_fmt(_used)} / 10 GB',
                                      style: const TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 6),
                                  Text(
                                    '剩余 ${_fmt(remain)} · 共 ${_files.length} 个文件',
                                    style: TextStyle(
                                        fontSize: 13,
                                        color: scheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        // 分段占比条（按分类着色，余下为剩余空间）
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: SizedBox(
                            height: 10,
                            child: Row(
                              children: [
                                for (final c in _categories)
                                  if (categories[c.name]! > 0)
                                    Expanded(
                                      flex: categories[c.name]!,
                                      child: Container(color: c.color),
                                    ),
                                if (remain > 0)
                                  Expanded(
                                    flex: remain,
                                    child: Container(
                                        color: scheme.onSurface
                                            .withValues(alpha: 0.10)),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '注：10 GB 配额为模拟展示，用量按本地文件真实统计；服务器接入后以云端为准。已用占比 ${_percent(_used, _quota)}。',
                          style: TextStyle(
                              fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 14),
                        // 清理大文件入口：滚动到下方大文件列表
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed:
                                _files.isEmpty ? null : _scrollToBigFiles,
                            icon: const Icon(Icons.cleaning_services_outlined,
                                size: 18),
                            label: const Text('清理大文件'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // ---- 分类占比 ----
                const Text('分类占比',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    child: Column(
                      children: [
                        for (int i = 0; i < _categories.length; i++) ...[
                          if (i > 0) const Divider(height: 1, indent: 52),
                          _categoryRow(
                            context,
                            _categories[i],
                            categories[_categories[i].name]!,
                            counts[_categories[i].name]!,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // ---- 大文件列表（按大小排序） ----
                Row(
                  key: _bigSectionKey,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    const Text('清理大文件',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _files.isEmpty
                            ? '按大小排序'
                            : '按大小排序 · 共 ${_files.length} 个 · 合计 ${_fmt(_used)}',
                        style: TextStyle(
                            fontSize: 12, color: scheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '删除为真实删除本地文件，删除前会二次确认。',
                  style:
                      TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                if (_files.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: Text('暂无文件')),
                  )
                else
                  Card(
                    margin: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (int i = 0; i < bigFiles.length; i++) ...[
                          if (i > 0) const Divider(height: 1, indent: 70),
                          _bigFileRow(context, bigFiles[i]),
                        ],
                        if (_files.length > _bigPreviewCount)
                          TextButton(
                            onPressed: () =>
                                setState(() => _showAllBig = !_showAllBig),
                            child: Text(_showAllBig
                                ? '收起'
                                : '显示全部 ${_files.length} 个文件'),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const FileManagementScreen()),
                    ),
                    child: const Text('查看全部文件'),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
    );
  }

  Widget _categoryRow(
      BuildContext context, _Category c, int size, int count) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    // 分类条按「占已用」比例填充，读占比更直观
    final double share = _used > 0 ? size / _used : 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: c.color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(c.icon, size: 20, color: c.color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(c.name, style: const TextStyle(fontSize: 14)),
                    const SizedBox(width: 6),
                    Text('$count 个',
                        style: TextStyle(
                            fontSize: 12, color: scheme.onSurfaceVariant)),
                    const Spacer(),
                    Text(
                      '${_fmt(size)} · ${_percent(size, _used)}',
                      style: TextStyle(
                          fontSize: 13, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: share.clamp(0.0, 1.0),
                    minHeight: 5,
                    backgroundColor:
                        scheme.onSurface.withValues(alpha: 0.08),
                    valueColor: AlwaysStoppedAnimation<Color>(c.color),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bigFileRow(BuildContext context, FileModel f) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: FileTypeIcon(filename: f.filename, size: 44),
      title: Text(f.filename,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 2),
          Text(
            '${FileTypeIcon.labelFor(f.filename)} · ${f.formattedSize}',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            '${_fmtTime(f.createdAt)} · 来自 ${_sourceOf(f)}',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
      trailing: IconButton(
        icon: const Icon(Icons.delete_outline, color: Colors.red),
        tooltip: '删除',
        onPressed: () => _deleteFile(f),
      ),
    );
  }
}

class _RingSegment {
  final int size;
  final Color color;
  const _RingSegment(this.size, this.color);
}

/// 总量环形图：按分类分段着色，底环为剩余空间，中心显示已用占比
class _UsageRing extends StatelessWidget {
  final List<_RingSegment> segments;
  final int quota;
  final Color trackColor;
  final String centerTop;
  final String centerBottom;
  final Color centerColor;
  final Color mutedColor;

  const _UsageRing({
    required this.segments,
    required this.quota,
    required this.trackColor,
    required this.centerTop,
    required this.centerBottom,
    required this.centerColor,
    required this.mutedColor,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 104,
      height: 104,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: const Size(104, 104),
            painter: _RingPainter(
              segments: segments,
              quota: quota,
              trackColor: trackColor,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(centerTop,
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: centerColor)),
              Text(centerBottom,
                  style: TextStyle(fontSize: 11, color: mutedColor)),
            ],
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final List<_RingSegment> segments;
  final int quota;
  final Color trackColor;

  const _RingPainter({
    required this.segments,
    required this.quota,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double stroke = 11;
    final Rect rect = Offset.zero & size;
    final Rect arcRect = rect.deflate(stroke / 2);
    final Paint track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(arcRect, 0, math.pi * 2, false, track);

    double start = -math.pi / 2;
    for (final _RingSegment s in segments) {
      if (s.size <= 0 || quota <= 0) continue;
      final double sweep = (s.size / quota).clamp(0.0, 1.0) * math.pi * 2;
      // 用量极小时给最小可见弧段，避免环上看不见
      final double visible = math.max(sweep, 0.02);
      final Paint paint = Paint()
        ..color = s.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(arcRect, start, visible, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.segments != segments ||
      old.quota != quota ||
      old.trackColor != trackColor;
}
