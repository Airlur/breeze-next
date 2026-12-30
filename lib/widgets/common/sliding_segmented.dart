import 'package:flutter/material.dart';

import '../../config/theme.dart';
import 'press_scale.dart';

/// 分段开关（第三轮动画）：选中蓝 pill 在各段之间滑动（260ms），
/// 而不是逐段瞬间变色；文字颜色同步渐变。
///
/// 各段宽度按文字实测（「跟随系统」比「浅色」宽），首帧测量完成前
/// 先按旧样式给选中段上蓝底，避免白字闪一下。
class SlidingSegmented<T> extends StatefulWidget {
  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  const SlidingSegmented({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
  });

  @override
  State<SlidingSegmented<T>> createState() => _SlidingSegmentedState<T>();
}

class _SlidingSegmentedState<T> extends State<SlidingSegmented<T>> {
  final List<GlobalKey> _keys = [];
  List<double> _offsets = const [];
  List<double> _widths = const [];

  bool get _measured =>
      _widths.length == widget.values.length && _widths.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _syncKeys();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(SlidingSegmented<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.values.length != widget.values.length) {
      _syncKeys();
      _offsets = const [];
      _widths = const [];
    }
    // 文字/字号变化后重新测量，pill 位置才准
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _syncKeys() {
    while (_keys.length < widget.values.length) {
      _keys.add(GlobalKey());
    }
    if (_keys.length > widget.values.length) {
      _keys.removeRange(widget.values.length, _keys.length);
    }
  }

  void _measure() {
    if (!mounted) return;
    final List<double> widths = [];
    for (final GlobalKey key in _keys) {
      final RenderObject? ro = key.currentContext?.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize) return;
      widths.add(ro.size.width);
    }
    final List<double> offsets = [];
    double x = 0;
    for (final double w in widths) {
      offsets.add(x);
      x += w;
    }
    bool same = widths.length == _widths.length;
    if (same) {
      for (int i = 0; i < widths.length; i++) {
        if ((widths[i] - _widths[i]).abs() > 0.5) same = false;
      }
    }
    if (!same) {
      setState(() {
        _widths = widths;
        _offsets = offsets;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final int selectedIndex = widget.values.indexOf(widget.selected);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.10)
            : const Color(0xFFEEF0F3),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Stack(
        children: [
          // 滑动的选中 pill（测量完成前不画，选中段自带蓝底兜底）
          if (_measured && selectedIndex >= 0)
            AnimatedPositioned(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              left: _offsets[selectedIndex],
              top: 0,
              bottom: 0,
              width: _widths[selectedIndex],
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.selectedColor,
                  borderRadius: BorderRadius.all(Radius.circular(999)),
                ),
              ),
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < widget.values.length; i++)
                PressScale(
                  pressedScale: 0.96,
                  child: GestureDetector(
                    key: _keys[i],
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.onChanged(widget.values[i]),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: !_measured && i == selectedIndex
                            ? AppTheme.selectedColor
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 200),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: i == selectedIndex
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: i == selectedIndex
                              ? Colors.white
                              : (dark
                                  ? const Color(0xFFD1D1D6)
                                  : const Color(0xFF3A3A3C)),
                        ),
                        child: Text(widget.labelOf(widget.values[i])),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
