import 'package:flutter/material.dart';
import '../../config/theme.dart';

/// 二次确认弹窗（块4）：删除/清除等危险操作统一走这里，
/// 危险按钮红色；非危险确认（如导出、导入）按钮为默认色。
/// 返回 true 表示确认，取消/点外关闭返回 false。
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String content,
  String confirmText = '确定',
  bool danger = true,
}) async {
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => _DialogEntryAnimation(
      child: GlassAlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              confirmText,
              style: danger ? const TextStyle(color: Colors.red) : null,
            ),
          ),
        ],
      ),
    ),
  );
  return ok == true;
}

/// 弹窗入场动画（beta.5）：200ms 缩放 0.92→1 + 淡入，
/// 只做变换不改变布局；关闭仍走路由默认（无退出动画）。
class _DialogEntryAnimation extends StatelessWidget {
  final Widget child;
  const _DialogEntryAnimation({required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
      ),
      child: child,
    );
  }
}
