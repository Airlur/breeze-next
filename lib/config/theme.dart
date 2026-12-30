import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// 主题模式：默认浅/深、液态玻璃浅/深、跟随系统（默认浅深对）
enum AppThemeMode { light, dark, glassLight, glassDark, system }

extension AppThemeModeX on AppThemeMode {
  String get label {
    switch (this) {
      case AppThemeMode.light:
        return '默认浅色';
      case AppThemeMode.dark:
        return '默认深色';
      case AppThemeMode.glassLight:
        return '液态玻璃浅色';
      case AppThemeMode.glassDark:
        return '液态玻璃深色';
      case AppThemeMode.system:
        return '跟随系统';
    }
  }

  bool get isGlass =>
      this == AppThemeMode.glassLight || this == AppThemeMode.glassDark;
}

class AppTheme {
  static const primaryColor = Color(0xFF000000);
  static const errorColor = Color(0xFFE53935);
  static const successColor = Color(0xFF43A047);

  static ThemeData get lightTheme => _build(Brightness.light, false);
  static ThemeData get darkTheme => _build(Brightness.dark, false);
  static ThemeData get glassLightTheme => _build(Brightness.light, true);
  static ThemeData get glassDarkTheme => _build(Brightness.dark, true);

  static ThemeData _build(Brightness brightness, bool glass) {
    final bool dark = brightness == Brightness.dark;
    final ColorScheme scheme = dark
        ? ColorScheme.dark(
            primary: Colors.white,
            onPrimary: Colors.black,
            surface: glass
                ? Colors.white.withValues(alpha: 0.10)
                : const Color(0xFF1C1C1E),
            onSurface: Colors.white,
            error: errorColor,
          )
        : ColorScheme.light(
            primary: Colors.black,
            onPrimary: Colors.white,
            surface: glass
                ? Colors.white.withValues(alpha: 0.45)
                : Colors.white,
            onSurface: Colors.black87,
            error: errorColor,
          );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: glass
          ? Colors.transparent
          : (dark ? const Color(0xFF000000) : const Color(0xFFF2F2F4)),
      appBarTheme: AppBarTheme(
        backgroundColor: glass
            ? (dark
                ? Colors.black.withValues(alpha: 0.25)
                : Colors.white.withValues(alpha: 0.35))
            : (dark ? const Color(0xFF111111) : Colors.white),
        foregroundColor: dark ? Colors.white : Colors.black87,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: dark ? Colors.white : Colors.black87,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
      cardTheme: CardThemeData(
        color: glass
            ? (dark
                ? Colors.white.withValues(alpha: 0.10)
                : Colors.white.withValues(alpha: 0.55))
            : (dark ? const Color(0xFF1C1C1E) : Colors.white),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: glass
              ? BorderSide(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.18)
                      : Colors.white.withValues(alpha: 0.7),
                )
              : BorderSide.none,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: dark ? Colors.white12 : Colors.black.withValues(alpha: 0.06),
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: glass
            ? (dark
                ? Colors.white.withValues(alpha: 0.10)
                : Colors.white.withValues(alpha: 0.55))
            : (dark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F4)),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

/// 玻璃背景：渐变 + 彩色光晕，配合 BackdropFilter 模糊
class GlassBackground extends StatelessWidget {
  final bool dark;
  final Widget child;
  const GlassBackground({super.key, required this.dark, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: dark
                    ? const [
                        Color(0xFF0B1026),
                        Color(0xFF141A33),
                        Color(0xFF0A0A12),
                      ]
                    : const [
                        Color(0xFFE8F1FF),
                        Color(0xFFF6EEFF),
                        Color(0xFFE6FFF4),
                      ],
              ),
            ),
          ),
        ),
        Positioned(
          top: -80,
          left: -60,
          child: _blob(260, const Color(0xFF7FB2FF), dark ? 0.35 : 0.45),
        ),
        Positioned(
          top: 220,
          right: -90,
          child: _blob(300, const Color(0xFFC39BFF), dark ? 0.30 : 0.40),
        ),
        Positioned(
          bottom: -100,
          left: 40,
          child: _blob(280, const Color(0xFF7FE8C3), dark ? 0.25 : 0.38),
        ),
        Positioned.fill(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 60, sigmaY: 60),
            child: const SizedBox.expand(),
          ),
        ),
        child,
      ],
    );
  }

  Widget _blob(double size, Color color, double alpha) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: alpha),
      ),
    );
  }
}

/// 玻璃卡片容器（半透明 + 背景模糊）
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double radius;
  const GlassCard({
    super.key,
    required this.child,
    this.padding,
    this.radius = 16,
  });

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.10)
                : Colors.white.withValues(alpha: 0.50),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.18)
                  : Colors.white.withValues(alpha: 0.7),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}
