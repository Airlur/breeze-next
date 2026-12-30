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
    final AppThemeMode mode = settings.themeMode;

    ThemeData theme;
    ThemeData darkTheme;
    ThemeMode themeMode;
    switch (mode) {
      case AppThemeMode.light:
        theme = AppTheme.lightTheme;
        darkTheme = AppTheme.lightTheme;
        themeMode = ThemeMode.light;
      case AppThemeMode.dark:
        theme = AppTheme.darkTheme;
        darkTheme = AppTheme.darkTheme;
        themeMode = ThemeMode.dark;
      case AppThemeMode.glassLight:
        theme = AppTheme.glassLightTheme;
        darkTheme = AppTheme.glassLightTheme;
        themeMode = ThemeMode.light;
      case AppThemeMode.glassDark:
        theme = AppTheme.glassDarkTheme;
        darkTheme = AppTheme.glassDarkTheme;
        themeMode = ThemeMode.dark;
      case AppThemeMode.system:
        theme = AppTheme.lightTheme;
        darkTheme = AppTheme.darkTheme;
        themeMode = ThemeMode.system;
    }

    return MaterialApp(
      title: 'Breeze',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: darkTheme,
      themeMode: themeMode,
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        if (!mode.isGlass) return child;
        return GlassBackground(
          dark: mode == AppThemeMode.glassDark,
          child: child,
        );
      },
      home: settings.loggedIn ? const HomeScreen() : const LoginScreen(),
    );
  }
}
