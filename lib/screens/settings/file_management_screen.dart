import '../../platform/io_shim.dart';
import '../../config/app_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import '../../models/file.dart';
import '../../services/local/db_service.dart';
import '../../services/local/storage_service.dart';
import '../../widgets/common/confirm_dialog.dart';
import '../../widgets/common/file_type_icon.dart';
import '../../widgets/common/share_sheet.dart';
import '../../widgets/common/toast.dart';
import '../../widgets/messages/image_viewer_screen.dart';
import '../home/home_controller.dart';

/// 文件管理：文件名一行省略，大小/类型/时间一行，右侧下载/删除并排固定宽。
class FileManagementScreen extends StatefulWidget {
  const FileManagementScreen({super.key});

  @override
  State<FileManagementScreen> createState() => _FileManagementScreenState();
}

class _FileManagementScreenState extends State<FileManagementScreen> {
  List<FileModel> _files = [];
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final files = await DBService().getAllFiles();
    if (!mounted) return;
    setState(() {
      _files = files;
      _loading = false;
    });
  }

  List<FileModel> get _filtered {
    if (_query.trim().isEmpty) return _files;
    final String q = _query.trim().toLowerCase();
    return _files.where((f) => f.filename.toLowerCase().contains(q)).toList();
  }

  int get _totalSize => _files.fold(0, (sum, f) => sum + f.size);

  String _fmtSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  Future<void> _delete(FileModel f, {bool confirm = true}) async {
    if (confirm) {
      final bool ok = await showConfirmDialog(
        context,
        title: '删除文件',
        content: '确定删除「${f.filename}」吗？本地文件将一并删除。',
        confirmText: '删除',
      );
      if (!ok || !mounted) return;
    }
    await StorageService().deleteFile(f.url);
    await DBService().deleteFile(f.id);
    if (!mounted) return;
    await context.read<HomeController>().reload();
    await _load();
    if (mounted) Toast.success(context, '文件已删除');
  }

  String _fmtTime(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.month}月${t.day}日 ${two(t.hour)}:${two(t.minute)}';
  }

  Future<void> _open(FileModel f, bool exists) async {
    if (!exists) {
      Toast.warning(context, '本地文件不存在');
      return;
    }
    // 图片走 App 内查看页，其余文件系统打开
    if (f.isImage) {
      await Navigator.push(
        context,
        AppPageRoute(
          builder: (_) => ImageViewerScreen(
            file: f,
            // 查看页已二次确认，这里直接删
            onDelete: () => _delete(f, confirm: false),
          ),
        ),
      );
      return;
    }
    if (kIsWeb) {
      await showShareSheet(context, title: f.filename, filePath: f.url);
      return;
    }
    final result = await OpenFilex.open(f.url);
    if (!mounted) return;
    if (result.type != ResultType.done) {
      Toast.error(context, '打开失败：${result.message}');
    }
  }

  @override
  Widget build(BuildContext context) {
    // 本地配额按 1GB 展示存储条（仅展示比例）
    const int quota = 1024 * 1024 * 1024;
    final double ratio = (_totalSize / quota).clamp(0.0, 1.0);
    return Scaffold(
      appBar: AppBar(title: const Text('文件管理')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: '搜索文件',
                prefixIcon: Icon(Icons.search_outlined),
                isDense: true,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('本地文件 ${_files.length} 个',
                        style: const TextStyle(fontSize: 13)),
                    Text('${_fmtSize(_totalSize)} / 1 GB',
                        style:
                            const TextStyle(fontSize: 13, color: Colors.grey)),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 8,
                    backgroundColor: Colors.black12,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Colors.black87),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _filtered.isEmpty
                    ? const Center(child: Text('暂无文件'))
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: _filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final FileModel f = _filtered[i];
                          final bool exists = File(f.url).existsSync();
                          return Card(
                            margin: EdgeInsets.zero,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => _open(f, exists),
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 10, 4, 10),
                                child: Row(
                                  children: [
                                    FileTypeIcon(
                                        filename: f.filename, size: 42),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            f.filename,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w500),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            '${f.formattedSize} · ${FileTypeIcon.labelFor(f.filename)} · ${_fmtTime(f.createdAt)}${exists ? '' : ' · 本地文件缺失'}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 12,
                                                color: Colors.grey),
                                          ),
                                        ],
                                      ),
                                    ),
                                    // 下载/删除并排固定宽，文件名再长也不挤压按钮
                                    SizedBox(
                                      width: 84,
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.end,
                                        children: [
                                          IconButton(
                                            icon: const Icon(
                                                Icons.file_download_outlined),
                                            tooltip: '下载',
                                            constraints:
                                                const BoxConstraints.tightFor(
                                                    width: 40, height: 40),
                                            padding: EdgeInsets.zero,
                                            onPressed: () {
                                              if (!exists) {
                                                Toast.warning(
                                                    context, '本地文件不存在');
                                                return;
                                              }
                                              // 本地文件已在本机，下载即保存/分享出去
                                              showShareSheet(
                                                context,
                                                title: '下载文件',
                                                filePath: f.url,
                                                fileName: f.filename,
                                              );
                                            },
                                          ),
                                          IconButton(
                                            icon: const Icon(
                                                Icons.delete_outline,
                                                color: Color(0xFFE5484D)),
                                            tooltip: '删除',
                                            constraints:
                                                const BoxConstraints.tightFor(
                                                    width: 40, height: 40),
                                            padding: EdgeInsets.zero,
                                            onPressed: () => _delete(f),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
