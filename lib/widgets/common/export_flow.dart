import 'package:flutter/material.dart';
import '../../services/local/data_service.dart';
import 'confirm_dialog.dart';
import 'share_sheet.dart';
import 'toast.dart';

/// 导出流程（块4）：先确认弹窗（含条数与文件名）→ 生成
/// backup_日期_流水号.zip（data.json + files/ 文件本体）→ App 内分享面板。
/// 设置页与三点菜单共用同一流程。
Future<void> runExportFlow(BuildContext context) async {
  final DataService service = DataService();
  try {
    final counts = await service.counts();
    final String fileName = await service.peekExportFileName();
    if (!context.mounted) return;
    final bool ok = await showConfirmDialog(
      context,
      title: '导出数据',
      content: '将导出 ${counts.messages} 条消息、${counts.files} 个文件记录和 '
          '${counts.devices} 台设备记录及文件本体，生成备份文件 $fileName。',
      confirmText: '导出',
      danger: false,
    );
    if (!ok || !context.mounted) return;
    final String path = await service.createExportFile();
    if (!context.mounted) return;
    await showShareSheet(
      context,
      title: '导出数据',
      filePath: path,
      subtitle: 'ZIP 备份（含文件本体）',
    );
  } catch (e) {
    if (context.mounted) Toast.error(context, '导出失败：$e');
  }
}
