import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/file.dart';
import '../../services/local/db_service.dart';
import '../../services/local/storage_service.dart';
import '../../widgets/common/confirm_dialog.dart';
import '../../widgets/common/toast.dart';
import '../home/home_controller.dart';

/// 云端存储：用量/分类为模拟，清理大文件真实删除本地文件（布局块6再对原型）
class CloudStorageScreen extends StatefulWidget {
  const CloudStorageScreen({super.key});

  @override
  State<CloudStorageScreen> createState() => _CloudStorageScreenState();
}

class _CloudStorageScreenState extends State<CloudStorageScreen> {
  List<FileModel> _files = [];
  bool _loading = true;

  // 模拟云端配额 10GB
  static const int _quota = 10 * 1024 * 1024 * 1024;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final files = await DBService().getAllFiles();
    files.sort((a, b) => b.size.compareTo(a.size));
    if (!mounted) return;
    setState(() {
      _files = files;
      _loading = false;
    });
  }

  int get _used => _files.fold(0, (s, f) => s + f.size);

  Map<String, int> get _byCategory {
    final map = <String, int>{'图片': 0, '视频': 0, '文件': 0, '音频': 0};
    for (final f in _files) {
      if (f.isImage) {
        map['图片'] = map['图片']! + f.size;
      } else if (f.isVideo) {
        map['视频'] = map['视频']! + f.size;
      } else if (f.isAudio) {
        map['音频'] = map['音频']! + f.size;
      } else {
        map['文件'] = map['文件']! + f.size;
      }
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

  @override
  Widget build(BuildContext context) {
    final double ratio = (_used / _quota).clamp(0.0, 1.0);
    final categories = _byCategory;
    const colors = <String, Color>{
      '图片': Color(0xFF4A90D9),
      '视频': Color(0xFF9B6DD6),
      '音频': Color(0xFF43A047),
      '文件': Color(0xFFF2B705),
    };
    return Scaffold(
      appBar: AppBar(title: const Text('云端存储')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('云端用量（模拟）',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 12),
                        Text('${_fmt(_used)} / 10 GB',
                            style: const TextStyle(fontSize: 22)),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 10,
                            backgroundColor: Colors.black12,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                                Colors.black87),
                          ),
                        ),
                        const SizedBox(height: 16),
                        for (final entry in categories.entries)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: colors[entry.key],
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(entry.key),
                                const Spacer(),
                                Text(_fmt(entry.value),
                                    style: const TextStyle(color: Colors.grey)),
                              ],
                            ),
                          ),
                        const SizedBox(height: 8),
                        const Text(
                          '注：云端用量为模拟展示，数值按本地文件统计；服务器接入后以云端为准。',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text('清理大文件（真实删除本地文件）',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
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
                        for (int i = 0;
                            i < _files.length && i < 20;
                            i++) ...[
                          if (i > 0) const Divider(indent: 16),
                          ListTile(
                            title: Text(_files[i].filename,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(_files[i].formattedSize),
                            trailing: TextButton(
                              onPressed: () => _deleteFile(_files[i]),
                              child: const Text('清理',
                                  style: TextStyle(color: Colors.red)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
