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

/// 是否液态玻璃主题（块3：弹层据此决定毛玻璃/实色，不必逐处传 AppSettings）
class AppGlass extends ThemeExtension<AppGlass> {
  final bool enabled;
  const AppGlass(this.enabled);

  static bool of(BuildContext context) =>
      Theme.of(context).extension<AppGlass>()?.enabled ?? false;

  @override
  AppGlass copyWith({bool? enabled}) => AppGlass(enabled ?? this.enabled);

  @override
  AppGlass lerp(AppGlass? other, double t) =>
      AppGlass(t < 0.5 ? enabled : (other?.enabled ?? enabled));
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
    // 弹层底色（块3）：玻璃主题半透明但足够浓，配合 GlassSurface 的
    // BackdropFilter 毛玻璃，不让下层文字透出来干扰阅读；非玻璃实色。
    final Color popoverFill = glass
        ? (dark
            ? const Color(0xFF22243C).withValues(alpha: 0.78)
            : Colors.white.withValues(alpha: 0.72))
        : (dark ? const Color(0xFF1C1C1E) : Colors.white);
    final BorderSide popoverSide = glass
        ? BorderSide(
            color: dark
                ? Colors.white.withValues(alpha: 0.34)
                : Colors.white.withValues(alpha: 0.75),
          )
        : BorderSide(
            color: dark ? const Color(0xFF26262B) : const Color(0xFFECECF0),
          );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      extensions: [AppGlass(glass)],
      // 未逐个包裹毛玻璃的对话框/底弹层/菜单也走这套底色兜底，
      // 不再吃 colorScheme.surface 的低透明度穿帮。
      dialogTheme: DialogThemeData(
        backgroundColor: popoverFill,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: popoverSide,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: popoverFill,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius:
              const BorderRadius.vertical(top: Radius.circular(30)),
          side: popoverSide,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: popoverFill,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: popoverSide,
        ),
      ),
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

/// 玻璃背景：柔和蓝灰渐变 + 同色系光晕，配合 BackdropFilter 模糊
/// （块1：收敛为单/双色蓝灰，去掉蓝紫粉绿多色光晕，对齐原型 v3）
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
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: dark
                    ? const [
                        Color(0xFF0D1526),
                        Color(0xFF16233D),
                        Color(0xFF0B1220),
                      ]
                    : const [
                        Color(0xFFDBE7F7),
                        Color(0xFFE8EEF8),
                        Color(0xFFD7E3F2),
                      ],
              ),
            ),
          ),
        ),
        Positioned(
          top: -80,
          left: -70,
          child: _blob(280, dark ? const Color(0xFF1D3A66) : const Color(0xFF7AA7DD),
              dark ? 0.55 : 0.40),
        ),
        Positioned(
          top: 190,
          right: -100,
          child: _blob(240, dark ? const Color(0xFF274A7D) : const Color(0xFFA9C3E4),
              dark ? 0.45 : 0.35),
        ),
        Positioned(
          bottom: -100,
          left: 30,
          child: _blob(280, dark ? const Color(0xFF16304F) : const Color(0xFF8FB0D8),
              dark ? 0.45 : 0.32),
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

/// 玻璃卡片/胶囊容器（半透明 + 背景模糊 + 悬浮阴影）
/// [glass] 为 false 时退化为实色表面（默认浅/深主题），形状与阴影保持一致，
/// 供顶栏、输入框等悬浮胶囊在四套主题下共用同一套布局。
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double radius;
  final bool glass;
  const GlassCard({
    super.key,
    required this.child,
    this.padding,
    this.radius = 16,
    this.glass = true,
  });

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color fill = glass
        ? (dark
            ? const Color(0xFF22243C).withValues(alpha: 0.40)
            : Colors.white.withValues(alpha: 0.38))
        : (dark ? const Color(0xFF1A1A1D) : Colors.white);
    final Color borderColor = glass
        ? (dark
            ? Colors.white.withValues(alpha: 0.34)
            : Colors.white.withValues(alpha: 0.75))
        : (dark ? const Color(0xFF26262B) : const Color(0xFFECECF0));
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E285A).withValues(alpha: dark ? 0.28 : 0.14),
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: borderColor),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// 弹层毛玻璃面（块3）：液态玻璃主题下 BackdropFilter 模糊 + 较浓半透明底
/// （比顶栏/输入胶囊的 GlassCard 更实，保证浮在消息文字上也看得清）；
/// 非玻璃主题退化为实色。设备切换、@ 列表、三点菜单、长按菜单、
/// 附件弹层、对话框、底部弹层统一走它。
class GlassSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final BorderRadius borderRadius;

  /// null 时按当前主题自动判断（AppGlass 扩展）
  final bool? glass;

  const GlassSurface({
    super.key,
    required this.child,
    this.padding,
    this.borderRadius = const BorderRadius.all(Radius.circular(22)),
    this.glass,
  });

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final bool useGlass = glass ?? AppGlass.of(context);
    final Color fill = useGlass
        ? (dark
            ? const Color(0xFF22243C).withValues(alpha: 0.78)
            : Colors.white.withValues(alpha: 0.72))
        : (dark ? const Color(0xFF1C1C1E) : Colors.white);
    final Color borderColor = useGlass
        ? (dark
            ? Colors.white.withValues(alpha: 0.34)
            : Colors.white.withValues(alpha: 0.75))
        : (dark ? const Color(0xFF26262B) : const Color(0xFFECECF0));
    final Widget surface = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: borderRadius,
        border: Border.all(color: borderColor),
      ),
      child: child,
    );
    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E285A)
                .withValues(alpha: dark ? 0.32 : 0.16),
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: useGlass
            ? BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: surface,
              )
            : surface,
      ),
    );
  }
}

/// AlertDialog 的毛玻璃版（块3）：参数与现有用法一致（title/content/actions）。
/// 不能直接给 AlertDialog 套 BackdropFilter（其外层占满屏、会糊满屏），
/// 故 Dialog 透明 + GlassSurface 做内容面；非玻璃主题为实色面。
class GlassAlertDialog extends StatelessWidget {
  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  const GlassAlertDialog({super.key, this.title, this.content, this.actions});

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      child: GlassSurface(
        borderRadius: BorderRadius.circular(24),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (title != null)
                  DefaultTextStyle(
                    style: text.titleLarge ??
                        const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w600),
                    child: title!,
                  ),
                if (content != null) ...[
                  const SizedBox(height: 16),
                  Flexible(
                    child: SingleChildScrollView(
                      child: DefaultTextStyle(
                        style: text.bodyMedium ?? const TextStyle(fontSize: 14),
                        child: content!,
                      ),
                    ),
                  ),
                ],
                if (actions != null && actions!.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    children: actions!,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
