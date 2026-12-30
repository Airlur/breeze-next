import 'package:flutter/material.dart';
import '../../config/app_route.dart';
import 'package:provider/provider.dart';
import '../../services/local/app_settings.dart';
import '../../widgets/common/press_scale.dart';
import '../../widgets/common/toast.dart';
import '../home/home_screen.dart';
import '../qr_scan/qr_login_screen.dart';

/// 登录页（第一阶段本地模拟校验：非空即可）
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _serverController;
  late final TextEditingController _accountController;
  final TextEditingController _passwordController = TextEditingController();
  bool _obscure = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final settings = context.read<AppSettings>();
    _serverController = TextEditingController(
      text:
          settings.server.isEmpty ? AppSettings.defaultServer : settings.server,
    );
    _accountController = TextEditingController(text: settings.account);
  }

  @override
  void dispose() {
    _serverController.dispose();
    _accountController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final String server = _serverController.text.trim();
    final String account = _accountController.text.trim();
    final String password = _passwordController.text;
    if (server.isEmpty || account.isEmpty || password.isEmpty) {
      Toast.warning(context, '请填写服务器地址、账号和密码');
      return;
    }
    setState(() => _busy = true);
    // 本地模拟校验：不发网络请求
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    await context.read<AppSettings>().login(account, server);
    if (!mounted) return;
    Toast.success(context, '登录成功（本地模拟）');
    Navigator.pushReplacement(
      context,
      AppPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  Future<void> _scanLogin() async {
    final dynamic result = await Navigator.push(
      context,
      AppPageRoute(builder: (_) => const QrLoginScreen()),
    );
    if (!mounted) return;
    if (result is String && result.isNotEmpty) {
      Toast.info(context, '扫码内容：$result');
      // 若扫到的是服务器地址则填入
      if (result.startsWith('http')) {
        _serverController.text = result;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Image.asset(
                        'assets/images/icon.png',
                        width: 96,
                        height: 96,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Breeze',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '登录到你的服务器',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: dark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                  const SizedBox(height: 32),
                  TextField(
                    controller: _serverController,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: '服务器地址',
                      prefixIcon: Icon(Icons.dns_outlined),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _accountController,
                    decoration: const InputDecoration(
                      labelText: '账号',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _passwordController,
                    obscureText: _obscure,
                    decoration: InputDecoration(
                      labelText: '密码',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(_obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                    onSubmitted: (_) => _login(),
                  ),
                  const SizedBox(height: 24),
                  PressScale(
                    child: FilledButton(
                      onPressed: _busy ? null : _login,
                      style: FilledButton.styleFrom(
                        backgroundColor: dark ? Colors.white : Colors.black,
                        foregroundColor: dark ? Colors.black : Colors.white,
                        minimumSize: const Size.fromHeight(52),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: _busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('登录', style: TextStyle(fontSize: 16)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  PressScale(
                    child: OutlinedButton.icon(
                      onPressed: _scanLogin,
                      icon: const Icon(Icons.center_focus_weak),
                      label: const Text('扫码登录'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '第一阶段为本地模拟登录，不连接服务器校验',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: dark ? Colors.white38 : Colors.black38,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
