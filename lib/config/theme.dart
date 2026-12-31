import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:liquid_glass_simple/liquid_glass_simple.dart';

import 'app_route.dart';

/// 账号头像 Hero 标签：主页顶栏头像 ↔ 设置页顶部头像共用（第三轮动画）。
const String accountAvatarHeroTag = 'account-avatar';

/// 液态玻璃试验开关的运行时镜像（beta.5）。
/// 真值与持久化在 AppSettings.useLiquidGlassPkg，load/切换时同步到这里；
/// GlassCard 监听它即时切换实现。放 theme.dart 是为了避免
/// theme 反向 import app_settings 形成循环依赖。
final ValueNotifier<bool> liquidGlassPkgEnabled = ValueNotifier<bool>(true);

/// 明暗偏好（第二轮：与风格拆成两个独立开关，可任意组合）。
enum AppBrightnessMode { system, light, dark }

extension AppBrightnessModeX on AppBrightnessMode {
  String get label {
    switch (this) {
      case AppBrightnessMode.system:
        return '跟随系统';
      case AppBrightnessMode.light:
        return '浅色';
      case AppBrightnessMode.dark:
        return '深色';
    }
  }

  ThemeMode get materialThemeMode {
    switch (this) {
      case AppBrightnessMode.system:
        return ThemeMode.system;
      case AppBrightnessMode.light:
        return ThemeMode.light;
      case AppBrightnessMode.dark:
        return ThemeMode.dark;
    }
  }
}

/// 主题风格：经典实色 / 液态玻璃。
enum AppThemeStyle { classic, glass }

extension AppThemeStyleX on AppThemeStyle {
  String get label {
    switch (this) {
      case AppThemeStyle.classic:
        return '经典';
      case AppThemeStyle.glass:
        return '液态玻璃';
    }
  }

  bool get isGlass => this == AppThemeStyle.glass;
}

/// 旧版单枚举主题（第一阶段五值），保留做持久化迁移与旧代码兼容。
/// 新代码请用 [AppBrightnessMode] + [AppThemeStyle] 组合，
/// 「跟随系统 + 液态玻璃」旧枚举无法表达，映射时降级为 glassLight，
/// 真正的组合解析走 [AppTheme.resolve]。
enum AppThemeMode { light, dark, glassLight, glassDark, system }

extension AppThemeModeX on AppThemeMode {
  String get label {
    switch (this) {
      case AppThemeMode.light:
        return '经典浅色';
      case AppThemeMode.dark:
        return '经典深色';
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

  /// 旧值拆解为明暗 + 风格（持久化迁移用）。
  (AppBrightnessMode, AppThemeStyle) get split {
    switch (this) {
      case AppThemeMode.light:
        return (AppBrightnessMode.light, AppThemeStyle.classic);
      case AppThemeMode.dark:
        return (AppBrightnessMode.dark, AppThemeStyle.classic);
      case AppThemeMode.glassLight:
        return (AppBrightnessMode.light, AppThemeStyle.glass);
      case AppThemeMode.glassDark:
        return (AppBrightnessMode.dark, AppThemeStyle.glass);
      case AppThemeMode.system:
        return (AppBrightnessMode.system, AppThemeStyle.classic);
    }
  }

  /// 明暗 + 风格合成为旧枚举（旧代码/旧持久化键兼容用）。
  static AppThemeMode combine(
      AppBrightnessMode brightness, AppThemeStyle style) {
    if (style.isGlass) {
      return brightness == AppBrightnessMode.dark
          ? AppThemeMode.glassDark
          : AppThemeMode.glassLight;
    }
    switch (brightness) {
      case AppBrightnessMode.system:
        return AppThemeMode.system;
      case AppBrightnessMode.light:
        return AppThemeMode.light;
      case AppBrightnessMode.dark:
        return AppThemeMode.dark;
    }
  }
}

/// 是否液态玻璃主题（弹层据此决定毛玻璃/实色，不必逐处传 AppSettings）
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

/// 气泡层次色（第二轮四主题统一规则）：
/// 气泡为白色表面（深色为深灰表面），页面背景比气泡深/浅一档，
/// 气泡靠表面色差从背景里浮出来，不再用灰气泡压灰背景。
/// 消息气泡组件应读 [AppBubbleColors.of]，不要再硬编码灰底。
class AppBubbleColors extends ThemeExtension<AppBubbleColors> {
  /// 气泡表面色
  final Color bubble;

  /// 气泡描边（玻璃主题为高光边）
  final Color bubbleBorder;

  /// 页面背景色（玻璃主题为渐变底色参考，实际由 GlassBackground 绘制）
  final Color background;

  const AppBubbleColors({
    required this.bubble,
    required this.bubbleBorder,
    required this.background,
  });

  static AppBubbleColors of(BuildContext context) {
    final AppBubbleColors? ext = Theme.of(context).extension<AppBubbleColors>();
    if (ext != null) return ext;
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return dark
        ? const AppBubbleColors(
            bubble: Color(0xFF2C2C2E),
            bubbleBorder: Color(0xFF3A3A3C),
            background: Color(0xFF0B0B0D),
          )
        : const AppBubbleColors(
            bubble: Colors.white,
            bubbleBorder: Color(0xFFE3E5EA),
            background: Color(0xFFE9EBF0),
          );
  }

  @override
  AppBubbleColors copyWith({
    Color? bubble,
    Color? bubbleBorder,
    Color? background,
  }) {
    return AppBubbleColors(
      bubble: bubble ?? this.bubble,
      bubbleBorder: bubbleBorder ?? this.bubbleBorder,
      background: background ?? this.background,
    );
  }

  @override
  AppBubbleColors lerp(AppBubbleColors? other, double t) {
    if (other == null) return this;
    return AppBubbleColors(
      bubble: Color.lerp(bubble, other.bubble, t)!,
      bubbleBorder: Color.lerp(bubbleBorder, other.bubbleBorder, t)!,
      background: Color.lerp(background, other.background, t)!,
    );
  }
}

class AppTheme {
  static const primaryColor = Color(0xFF000000);
  static const errorColor = Color(0xFFE53935);
  static const successColor = Color(0xFF43A047);

  /// 选中态蓝（开关/分段/勾选统一）
  static const selectedColor = Color(0xFF0A84FF);

  static ThemeData get lightTheme => _build(Brightness.light, false);
  static ThemeData get darkTheme => _build(Brightness.dark, false);
  static ThemeData get glassLightTheme => _build(Brightness.light, true);
  static ThemeData get glassDarkTheme => _build(Brightness.dark, true);

  /// 按明暗 + 风格组合解析 MaterialApp 所需三件套。
  /// main.dart 应改用它（旧五值 switch 无法表达「跟随系统 + 玻璃」）：
  /// ```dart
  /// final r = AppTheme.resolve(settings.brightnessMode, settings.themeStyle);
  /// MaterialApp(theme: r.light, darkTheme: r.dark, themeMode: r.themeMode,
  ///   builder: (c, child) => r.isGlass
  ///       ? GlassBackground(dark: Theme.of(c).brightness == Brightness.dark,
  ///           child: child!)
  ///       : child!)
  /// ```
  static ({ThemeData light, ThemeData dark, ThemeMode themeMode, bool isGlass})
      resolve(AppBrightnessMode brightness, AppThemeStyle style) {
    final bool glass = style.isGlass;
    return (
      light: glass ? glassLightTheme : lightTheme,
      dark: glass ? glassDarkTheme : darkTheme,
      themeMode: brightness.materialThemeMode,
      isGlass: glass,
    );
  }

  static ThemeData _build(Brightness brightness, bool glass) {
    final bool dark = brightness == Brightness.dark;

    // ---- 四主题层次（第二轮）----
    // 经典浅：背景中灰一档，卡片/气泡纯白表面浮起。
    // 经典深：背景近黑，卡片/气泡深灰表面浮起。
    // 玻璃浅：清透降饱和蓝灰背景，气泡/卡片高透明白 + 高光边。
    // 玻璃深：降饱和深石板背景，气泡/卡片深灰半透明 + 高光边。
    // 注：卡片色 alpha 0.98 是有意为之——现有气泡组件只在卡片色
    // 半透明时才采用它（否则硬编码灰底），0.98 视觉等同实色白/深灰，
    // 同时让气泡跟随本层次；气泡改读 AppBubbleColors 后可恢复 1.0。
    final Color background = glass
        ? Colors.transparent
        : (dark ? const Color(0xFF0B0B0D) : const Color(0xFFE9EBF0));
    final Color surface = glass
        ? (dark
            ? const Color(0xFF2B2F36).withValues(alpha: 0.72)
            : Colors.white.withValues(alpha: 0.62))
        : (dark
            ? const Color(0xFF2C2C2E).withValues(alpha: 0.98)
            : Colors.white.withValues(alpha: 0.98));
    final Color surfaceBorder = glass
        ? Colors.white.withValues(alpha: dark ? 0.28 : 0.85)
        : (dark ? const Color(0xFF3A3A3C) : const Color(0xFFE3E5EA));
    final Color bubble = surface;
    final Color bubbleBackground = glass
        ? (dark ? const Color(0xFF12161E) : const Color(0xFFDCE5F0))
        : background;

    final ColorScheme scheme = dark
        ? ColorScheme.dark(
            primary: Colors.white,
            onPrimary: Colors.black,
            secondary: selectedColor,
            surface: surface,
            onSurface: Colors.white,
            onSurfaceVariant: const Color(0xFFAEAEB2),
            surfaceContainerLowest: const Color(0xFF0B0B0D),
            surfaceContainerLow: const Color(0xFF1C1C1E),
            surfaceContainer: const Color(0xFF2C2C2E),
            surfaceContainerHigh: const Color(0xFF3A3A3C),
            outline: const Color(0xFF48484A),
            outlineVariant: const Color(0xFF3A3A3C),
            error: errorColor,
          )
        : ColorScheme.light(
            primary: Colors.black,
            onPrimary: Colors.white,
            secondary: selectedColor,
            surface: surface,
            onSurface: const Color(0xFF111111),
            onSurfaceVariant: const Color(0xFF6E6E73),
            surfaceContainerLowest: Colors.white,
            surfaceContainerLow: const Color(0xFFF7F7F9),
            surfaceContainer: const Color(0xFFEEF0F3),
            surfaceContainerHigh: const Color(0xFFE3E5EA),
            outline: const Color(0xFFC7C7CC),
            outlineVariant: const Color(0xFFE3E5EA),
            error: errorColor,
          );
    // 弹层底色：玻璃主题半透明但足够浓，配合 GlassSurface 的
    // BackdropFilter 毛玻璃；降饱和去紫调，深色用中性深石板。
    final Color popoverFill = glass
        ? (dark
            ? const Color(0xFF1E222B).withValues(alpha: 0.86)
            : Colors.white.withValues(alpha: 0.78))
        : (dark ? const Color(0xFF2C2C2E) : Colors.white);
    final BorderSide popoverSide = BorderSide(color: surfaceBorder);
    // 输入框不发灰：浅色走白色面、深色走深灰面，玻璃下提高白/面不透明度，
    // 不再叠灰蓝底色把输入框染脏。
    final Color inputFill = glass
        ? (dark
            ? const Color(0xFF343943).withValues(alpha: 0.72)
            : Colors.white.withValues(alpha: 0.78))
        : (dark ? const Color(0xFF2C2C2E) : Colors.white);
    return ThemeData(
      useMaterial3: true,
      // 统一转场兜底：与 AppPageRoute 同款右滑淡入（页面跳转应走 AppPageRoute 拿 350ms）
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: AppPageTransitionsBuilder(),
          TargetPlatform.iOS: AppPageTransitionsBuilder(),
          TargetPlatform.macOS: AppPageTransitionsBuilder(),
          TargetPlatform.windows: AppPageTransitionsBuilder(),
          TargetPlatform.linux: AppPageTransitionsBuilder(),
          TargetPlatform.fuchsia: AppPageTransitionsBuilder(),
        },
      ),
      brightness: brightness,
      colorScheme: scheme,
      extensions: [
        AppGlass(glass),
        AppBubbleColors(
          bubble: bubble,
          bubbleBorder: surfaceBorder,
          background: bubbleBackground,
        ),
      ],
      // 未逐个包裹毛玻璃的对话框/底弹层/菜单也走这套底色兜底。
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
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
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
      scaffoldBackgroundColor: background,
      appBarTheme: AppBarTheme(
        backgroundColor: glass
            ? (dark
                ? const Color(0xFF12161E).withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: 0.35))
            : (dark ? const Color(0xFF161618) : Colors.white),
        foregroundColor: dark ? Colors.white : const Color(0xFF111111),
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: dark ? Colors.white : const Color(0xFF111111),
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: surfaceBorder),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: dark ? Colors.white12 : Colors.black.withValues(alpha: 0.06),
        thickness: 1,
        space: 1,
      ),
      // 选中蓝：开关开态、分段选中、勾选统一蓝色。
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return dark ? const Color(0xFFAEAEB2) : Colors.white;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return selectedColor;
          return dark ? const Color(0xFF48484A) : const Color(0xFFE3E5EA);
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return selectedColor;
            return Colors.transparent;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return Colors.white;
            return dark ? const Color(0xFFD1D1D6) : const Color(0xFF3A3A3C);
          }),
          side: WidgetStatePropertyAll(
            BorderSide(
              color: dark
                  ? Colors.white.withValues(alpha: 0.16)
                  : Colors.black.withValues(alpha: 0.10),
            ),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFill,
        hintStyle: TextStyle(
          color: dark ? const Color(0xFF8E8E93) : const Color(0xFFAEAEB2),
        ),
        // 全局不加边框：输入胶囊/搜索框已有外层容器边框，
        // 这里再加 enabled/focused 边框会形成嵌套双框（恢复 beta.1 无边框）。
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

/// 玻璃背景：中性浅灰/深灰渐变（beta.5 去掉彩色光晕与全屏
/// sigma60 BackdropFilter——全屏模糊是卡顿主因，且液态玻璃胶囊
/// 需要干净底色衬托折射；背景本身不再做任何模糊）。
/// 第三轮主题渐变保留：常驻挂载，[visible] 控制 300ms 淡入淡出，
/// 明暗切换时渐变颜色 300ms 插值，与 MaterialApp 的
/// themeAnimationDuration（300ms）同步，切主题不再硬跳。
class GlassBackground extends StatelessWidget {
  final bool dark;
  final Widget child;

  /// 是否液态玻璃风格；经典风格时背景层淡出（child 不重建、状态不丢）
  final bool visible;
  const GlassBackground({
    super.key,
    required this.dark,
    required this.child,
    this.visible = true,
  });

  static const Duration _fade = Duration(milliseconds: 300);

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: _fade,
              curve: Curves.easeInOut,
              child: AnimatedContainer(
                duration: _fade,
                curve: Curves.easeInOut,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    // 中性色阶、无蓝调：浅色白→浅灰，深色深灰→近黑
                    colors: dark
                        ? const [
                            Color(0xFF232325),
                            Color(0xFF171719),
                            Color(0xFF0B0B0D),
                          ]
                        : const [
                            Color(0xFFFFFFFF),
                            Color(0xFFF2F2F5),
                            Color(0xFFE9EBF0),
                          ],
                  ),
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// 玻璃卡片/胶囊容器，供顶栏、输入框等悬浮胶囊在四套主题下共用。
/// beta.5 小范围试液态玻璃：液态玻璃主题且试验开关开时改用
/// liquid_glass_simple 的 LiquidGlass（折射+边缘高光，Web/Skia
/// 自动降级为染色模糊）；开关关或经典主题走 [_LegacyGlassCard]
/// 旧实现（半透明 + BackdropFilter，经典为实色），形状布局不变。
/// interactive 不开（保持默认 false），避免玻璃抢顶栏/输入框手势。
/// beta.6 深色适配：参数按明暗分开（见 [_liquidSettings]），深色
/// 不再套浅色的白 tint + 正 veilAdapt（那会在深底上把胶囊刷成
/// 亮白），改用包内 dark 预设的深 tint + 负 veilAdapt。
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
    // 经典主题保持原实色，不进试验实现
    if (!glass) {
      return _LegacyGlassCard(
        padding: padding,
        radius: radius,
        glass: false,
        child: child,
      );
    }
    return ValueListenableBuilder<bool>(
      valueListenable: liquidGlassPkgEnabled,
      builder: (context, usePkg, _) {
        if (!usePkg) {
          return _LegacyGlassCard(
            padding: padding,
            radius: radius,
            glass: true,
            child: child,
          );
        }
        final bool dark = Theme.of(context).brightness == Brightness.dark;
        return LiquidGlass(
          radius: radius,
          settings: _liquidSettings(dark: dark, radius: radius),
          child: Padding(
            padding: padding ?? EdgeInsets.zero,
            child: child,
          ),
        );
      },
    );
  }
}

/// liquid_glass_simple 0.2.x 的 LiquidGlassSettings（pub.dev 文档
/// 核对：预设 regular/clear/dark/lens，copyWith 字段 rimWidth/depth/
/// curve/refractiveIndex/dispersion/frost/tint/veil/veilAdapt/
/// saturation/rimLight/rimLightWidth/innerGlow/outline/shadowColor）。
///
/// 明暗分开的原因：regular 预设 tint 纯白、veilAdapt +0.4（包文档：
/// 正值在深色内容上加厚 veil，专为浅色玻璃设计）。beta.5 深色也套
/// regular.copyWith(veil: 0.3)，白 veil 在深底上叠加自适应加厚，
/// 顶栏/输入胶囊因此亮白。深色改以 dark 预设为底（tint 0xFF14161F、
/// veil 0.62、veilAdapt -0.25 负值在亮内容上加厚、rimLight 0.32），
/// 胶囊呈深石板色，只靠边缘高光与细描边从深底里浮出来；Web/Skia
/// 降级的染色模糊同样吃 tint/veil，深色回退也不会发白。
///
/// 效果调明显（相对 beta.5 的 frost 6 / 其余全默认）：frost 降到
/// 3.5~4 让折射不被模糊糊掉，depth 34→52、refractiveIndex
/// 1.5→1.62、curve 3.6→4.2 加大边缘弯折，dispersion 0→0.12 给
/// 边缘一点色散，rimLight 提到 0.75~0.85、rimLightWidth 1.1→1.6、
/// innerGlow 0.04→0.08~0.10 让高光边看得见。rimWidth 包文档注明
/// 不超过圆角半径，按 radius 收（顶栏 26 / 输入 30 时约 24~26，
/// 默认 16 时约 14.7），不写死大值。
LiquidGlassSettings _liquidSettings(
    {required bool dark, required double radius}) {
  final double rimWidth = (radius * 0.92).clamp(12.0, 26.0).toDouble();
  if (dark) {
    return LiquidGlassSettings.dark.copyWith(
      rimWidth: rimWidth,
      depth: 52,
      curve: 4.2,
      refractiveIndex: 1.62,
      dispersion: 0.12,
      frost: 4,
      // 深 tint + 中等 veil：压得住滚过胶囊下方的亮消息，又不至于
      // 把折射全盖成实色；veilAdapt 保持 dark 预设的负值方向。
      tint: const Color(0xFF171A21),
      veil: 0.55,
      veilAdapt: -0.3,
      saturation: 1.2,
      rimLight: 0.75,
      rimLightWidth: 1.6,
      innerGlow: 0.08,
      outline: const Color(0x33FFFFFF),
      shadowColor: const Color(0x59000000),
    );
  }
  return LiquidGlassSettings.regular.copyWith(
    rimWidth: rimWidth,
    depth: 52,
    curve: 4.2,
    refractiveIndex: 1.62,
    dispersion: 0.12,
    frost: 3.5,
    tint: Colors.white,
    veil: 0.28,
    veilAdapt: 0.35,
    saturation: 1.35,
    rimLight: 0.85,
    rimLightWidth: 1.6,
    innerGlow: 0.10,
    outline: const Color(0x1F141830),
  );
}

/// 旧版玻璃卡片（beta.4 及以前）：半透明 + 背景模糊 + 高光边 + 悬浮阴影，
/// [glass] 为 false 时退化为实色表面（经典浅白/深深灰）。
/// beta.5 起仅作回退：试验开关关或经典主题时使用，勿删。
class _LegacyGlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double radius;
  final bool glass;
  const _LegacyGlassCard({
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
            ? const Color(0xFF2B2F36).withValues(alpha: 0.62)
            : Colors.white.withValues(alpha: 0.58))
        : (dark ? const Color(0xFF2C2C2E) : Colors.white);
    final Color borderColor = glass
        ? Colors.white.withValues(alpha: dark ? 0.30 : 0.88)
        : (dark ? const Color(0xFF3A3A3C) : const Color(0xFFE3E5EA));
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color:
                const Color(0xFF33415C).withValues(alpha: dark ? 0.26 : 0.10),
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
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

/// 弹层毛玻璃面：液态玻璃主题下 BackdropFilter 模糊 + 较浓半透明底
/// + 高光边；经典主题退化为白色/深灰实色面。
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
            ? const Color(0xFF1E222B).withValues(alpha: 0.86)
            : Colors.white.withValues(alpha: 0.78))
        : (dark ? const Color(0xFF2C2C2E) : Colors.white);
    final Color borderColor = useGlass
        ? Colors.white.withValues(alpha: dark ? 0.28 : 0.88)
        : (dark ? const Color(0xFF3A3A3C) : const Color(0xFFE3E5EA));
    final Widget surface = AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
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
            color:
                const Color(0xFF33415C).withValues(alpha: dark ? 0.30 : 0.12),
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

/// AlertDialog 的毛玻璃版：参数与现有用法一致（title/content/actions）。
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
