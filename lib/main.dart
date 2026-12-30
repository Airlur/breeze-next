import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'config/theme.dart';
import 'screens/home/home_controller.dart';
import 'screens/home/home_screen.dart';
import 'screens/login/login_screen.dart';
import 'services/local/app_settings.dart';
import 'services/local/db_service.dart';
import 'services/local/storage_service.dart';
import 'utils/logger.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final stopwatch = Stopwatch()..start();
  final settings = AppSettings();
  await settings.load();
  stopwatch.stop();
  AppLogger.info('启动设置加载耗时: ${stopwatch.elapsedMilliseconds}ms');

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AppSettings>.value(value: settings),
        ChangeNotifierProvider(
          create: (_) => HomeController(DBService(), StorageService()),
        ),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final resolved =
        AppTheme.resolve(settings.brightnessMode, settings.themeStyle);
    final ThemeData theme = resolved.light;
    final ThemeData darkTheme = resolved.dark;
    final ThemeMode themeMode = resolved.themeMode;
    final bool isGlass = resolved.isGlass;

    return MaterialApp(
      title: 'Breeze',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: darkTheme,
      themeMode: themeMode,
      // 主题切换 300ms 渐变（明暗/风格都走 AnimatedTheme 插值）
      themeAnimationDuration: const Duration(milliseconds: 300),
      themeAnimationCurve: Curves.easeInOut,
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        // 玻璃背景常驻、按风格淡入淡出，切主题不重建页面、不丢状态
        return GlassBackground(
          dark: Theme.of(context).brightness == Brightness.dark,
          visible: isGlass,
          child: child,
        );
      },
      home: settings.loggedIn ? const HomeScreen() : const LoginScreen(),
    );
  }
}
