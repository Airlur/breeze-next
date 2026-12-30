import 'dart:async';
import 'package:flutter/material.dart';

enum ToastType { success, error, warning, info }

/// 顶部胶囊 Toast（块5，按 BreezeUI.html 提示示例）：
/// 成功柔和绿 / 错误柔和红 / 警告柔和黄 / 普通柔和灰蓝，
/// 均为浅底 + 同色边框 + 同色图标与文字，不用艳色实底、不用黑底。
/// 带操作（如删除撤销）时按钮为同色实心胶囊，醒目且好点。
class Toast {
  static OverlayEntry? _current;
  static Timer? _timer;

  static void show(
    BuildContext context,
    String message, {
    ToastType type = ToastType.info,
    IconData? icon,
    Duration duration = const Duration(seconds: 3),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final OverlayState overlay = Overlay.of(context);
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    _timer?.cancel();
    _current?.remove();
    _current = null;

    // BreezeUI.html：green-50/200/500/600、red-50/200/500/600、
    // yellow-50/200/500/600；普通提示用同明度的灰蓝（slate）。
    // 深色主题换成同色系深底 + 浅字，保持柔和不刺眼。
    final _ToastPalette palette = switch (type) {
      ToastType.success => dark
          ? const _ToastPalette(
              bg: Color(0xFF14291B),
              border: Color(0xFF245C36),
              icon: Color(0xFF4ADE80),
              text: Color(0xFF86EFAC),
              actionBg: Color(0xFF22C55E),
            )
          : const _ToastPalette(
              bg: Color(0xFFF0FDF4),
              border: Color(0xFFBBF7D0),
              icon: Color(0xFF22C55E),
              text: Color(0xFF16A34A),
              actionBg: Color(0xFF16A34A),
            ),
      ToastType.error => dark
          ? const _ToastPalette(
              bg: Color(0xFF2E1717),
              border: Color(0xFF6B2A2A),
              icon: Color(0xFFF87171),
              text: Color(0xFFFCA5A5),
              actionBg: Color(0xFFDC2626),
            )
          : const _ToastPalette(
              bg: Color(0xFFFEF2F2),
              border: Color(0xFFFECACA),
              icon: Color(0xFFEF4444),
              text: Color(0xFFDC2626),
              actionBg: Color(0xFFDC2626),
            ),
      ToastType.warning => dark
          ? const _ToastPalette(
              bg: Color(0xFF2B2410),
              border: Color(0xFF66551A),
              icon: Color(0xFFFACC15),
              text: Color(0xFFFDE68A),
              actionBg: Color(0xFFCA8A04),
            )
          : const _ToastPalette(
              bg: Color(0xFFFEFCE8),
              border: Color(0xFFFEF08A),
              icon: Color(0xFFEAB308),
              text: Color(0xFFCA8A04),
              actionBg: Color(0xFFCA8A04),
            ),
      ToastType.info => dark
          ? const _ToastPalette(
              bg: Color(0xFF1E2430),
              border: Color(0xFF39445A),
              icon: Color(0xFF94A3B8),
              text: Color(0xFFCBD5E1),
              actionBg: Color(0xFF475569),
            )
          : const _ToastPalette(
              bg: Color(0xFFF8FAFC),
              border: Color(0xFFE2E8F0),
              icon: Color(0xFF64748B),
              text: Color(0xFF475569),
              actionBg: Color(0xFF475569),
            ),
    };
    final IconData defaultIcon = switch (type) {
      ToastType.success => Icons.check_circle,
      ToastType.error => Icons.error,
      ToastType.warning => Icons.warning_amber_rounded,
      ToastType.info => Icons.info_outline,
    };

    late OverlayEntry entry;
    bool removed = false;
    void dismiss() {
      if (removed) return;
      removed = true;
      _timer?.cancel();
      entry.remove();
      if (_current == entry) _current = null;
    }

    entry = OverlayEntry(
      builder: (ctx) => Positioned(
        top: MediaQuery.of(ctx).padding.top + 12,
        left: 20,
        right: 20,
        child: Material(
          color: Colors.transparent,
          child: Center(
            child: _ToastCapsule(
              message: message,
              icon: icon ?? defaultIcon,
              palette: palette,
              actionLabel: actionLabel,
              onAction: actionLabel == null
                  ? null
                  : () {
                      dismiss();
                      onAction?.call();
                    },
            ),
          ),
        ),
      ),
    );
    _current = entry;
    overlay.insert(entry);
    // 带撤销等操作的至少留 5 秒，别还没看清就消失
    final Duration effective = actionLabel != null &&
            duration < const Duration(seconds: 5)
        ? const Duration(seconds: 5)
        : duration;
    _timer = Timer(effective, dismiss);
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

class _ToastPalette {
  final Color bg;
  final Color border;
  final Color icon;
  final Color text;
  final Color actionBg;
  const _ToastPalette({
    required this.bg,
    required this.border,
    required this.icon,
    required this.text,
    required this.actionBg,
  });
}

/// 胶囊本体：顶部滑入 + 淡入
class _ToastCapsule extends StatefulWidget {
  final String message;
  final IconData icon;
  final _ToastPalette palette;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _ToastCapsule({
    required this.message,
    required this.icon,
    required this.palette,
    this.actionLabel,
    this.onAction,
  });

  @override
  State<_ToastCapsule> createState() => _ToastCapsuleState();
}

class _ToastCapsuleState extends State<_ToastCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _ToastPalette p = widget.palette;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final double t = Curves.easeOutCubic.transform(_controller.value);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, -14 * (1 - t)),
            child: child,
          ),
        );
      },
      child: Container(
        constraints: const BoxConstraints(maxWidth: 480),
        padding: EdgeInsets.fromLTRB(
            16, 8, widget.actionLabel != null ? 8 : 16, 8),
        decoration: BoxDecoration(
          color: p.bg,
          border: Border.all(color: p.border),
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.10),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(widget.icon, color: p.icon, size: 19),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                widget.message,
                style: TextStyle(
                  color: p.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  height: 1.3,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (widget.actionLabel != null) ...[
              const SizedBox(width: 10),
              // 撤销按钮：红底白字（删除撤销醒目）；其他操作同色实心
              Material(
                color: widget.actionLabel == '撤销'
                    ? const Color(0xFFDC2626)
                    : p.actionBg,
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  onTap: widget.onAction,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 36),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    alignment: Alignment.center,
                    child: Text(
                      widget.actionLabel!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
