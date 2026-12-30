import 'package:flutter/material.dart';

/// 按钮按压缩放（第三轮动画）：按下缩到 0.94，松开/取消回弹。
///
/// 只用 Listener 旁听指针，不参与手势竞技场，
/// 包在 IconButton / GestureDetector / FilledButton 外都不影响原点击、
/// 长按与波纹；禁用态按钮按下也会缩一下（无副作用，可接受）。
class PressScale extends StatefulWidget {
  final Widget child;

  /// 按下时的缩放比
  final double pressedScale;

  const PressScale({super.key, required this.child, this.pressedScale = 0.94});

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
