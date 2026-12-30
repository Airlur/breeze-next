import 'package:flutter/material.dart';

/// 统一页面路由（第三轮动画）：从右滑入 + 淡入，350ms。
///
/// 全 App 页面跳转都走 [AppPageRoute]，不要再直接用 MaterialPageRoute，
/// 保证进/退动画一致；主题里另有同款 PageTransitionsTheme 兜底，
/// 万一有漏网的 MaterialPageRoute 也是同一套动画（时长为系统默认）。
class AppPageRoute<T> extends PageRouteBuilder<T> {
  AppPageRoute({required WidgetBuilder builder, super.settings})
      : super(
          transitionDuration: const Duration(milliseconds: 350),
          reverseTransitionDuration: const Duration(milliseconds: 350),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: appPageTransition,
        );
}

/// 右滑淡入转场：新页从右侧偏移 22% 滑入并淡入，Material 3 缓动。
Widget appPageTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  final Animation<Offset> slide = Tween<Offset>(
    begin: const Offset(0.22, 0),
    end: Offset.zero,
  ).animate(CurvedAnimation(
    parent: animation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  ));
  final Animation<double> fade = CurvedAnimation(
    parent: animation,
    curve: const Interval(0, 0.7, curve: Curves.easeOut),
    reverseCurve: const Interval(0.3, 1, curve: Curves.easeIn),
  );
  return SlideTransition(
    position: slide,
    child: FadeTransition(opacity: fade, child: child),
  );
}

/// 同款转场的 PageTransitionsBuilder，供主题兜底所有平台。
class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return appPageTransition(context, animation, secondaryAnimation, child);
  }
}
