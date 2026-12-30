import 'package:flutter/material.dart';

enum ToastType { success, error, warning, info }

/// 顶部胶囊 Toast：成功绿 / 错误红 / 警告黄 / 普通黑，可带操作按钮（如撤销）
class Toast {
  static OverlayEntry? _current;

  static void show(
    BuildContext context,
    String message, {
    ToastType type = ToastType.info,
    IconData? icon,
    Duration duration = const Duration(seconds: 3),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final overlay = Overlay.of(context);
    _current?.remove();
    _current = null;

    Color bg;
    IconData defaultIcon;
    switch (type) {
      case ToastType.success:
        bg = const Color(0xFF2E9E4F);
        defaultIcon = Icons.check_circle_outline;
      case ToastType.error:
        bg = const Color(0xFFE53935);
        defaultIcon = Icons.error_outline;
      case ToastType.warning:
        bg = const Color(0xFFF2B705);
        defaultIcon = Icons.warning_amber_outlined;
      case ToastType.info:
        bg = const Color(0xFF1C1C1E);
        defaultIcon = Icons.info_outline;
    }

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => Positioned(
        top: MediaQuery.of(ctx).padding.top + 12,
        left: 24,
        right: 24,
        child: Material(
          color: Colors.transparent,
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 480),
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon ?? defaultIcon, color: Colors.white, size: 18),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      message,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 14),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (actionLabel != null) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () {
                        entry.remove();
                        if (_current == entry) _current = null;
                        onAction?.call();
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        actionLabel,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          decoration: TextDecoration.underline,
                          decorationColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    _current = entry;
    overlay.insert(entry);
    Future.delayed(duration, () {
      if (_current == entry) {
        entry.remove();
        _current = null;
      }
    });
  }

  static void success(BuildContext context, String message, {IconData? icon}) {
    show(context, message, type: ToastType.success, icon: icon);
  }

  static void error(BuildContext context, String message, {IconData? icon}) {
    show(context, message, type: ToastType.error, icon: icon);
  }

  static void warning(BuildContext context, String message, {IconData? icon}) {
    show(context, message, type: ToastType.warning, icon: icon);
  }

  static void info(BuildContext context, String message, {IconData? icon}) {
    show(context, message, type: ToastType.info, icon: icon);
  }
}
