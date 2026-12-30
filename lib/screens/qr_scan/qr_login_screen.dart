import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import '../../utils/mlkit_utils.dart';
import '../../utils/permission_util.dart';
import '../../widgets/common/toast.dart';

/// TG 式扫码登录独立页：标题 + 说明 + 取景框 + 闪光灯。
/// 主界面扫码（扫码/识字）仍走 ScanScreen，两页分开。
class QrLoginScreen extends StatefulWidget {
  const QrLoginScreen({super.key});

  @override
  State<QrLoginScreen> createState() => _QrLoginScreenState();
}

class _QrLoginScreenState extends State<QrLoginScreen> {
  CameraController? _controller;
  final BarcodeScanner _scanner = BarcodeScanner();
  bool _busy = false;
  bool _done = false;
  bool _flashOn = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_init);
  }

  Future<void> _init() async {
    final ok = await PermissionUtil().requestCameraPermission(context);
    if (!mounted) return;
    if (!ok) {
      Toast.warning(
          context, kIsWeb ? 'Web 预览暂不支持扫码登录' : '需要相机权限才能扫码登录');
      Navigator.of(context).pop();
      return;
    }
    final cameras = await availableCameras();
    if (cameras.isEmpty) return;
    final cam = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );
    final controller = CameraController(
      cam,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.nv21,
    );
    _controller = controller;
    await controller.initialize();
    if (!mounted) return;
    setState(() {});
    await controller.startImageStream(_onFrame);
  }

  Future<void> _onFrame(CameraImage image) async {
    if (_busy || _done) return;
    _busy = true;
    try {
      final input = MLKitUtils.convertCameraImage(
          image, _controller!.description);
      if (input == null) return;
      final barcodes = await _scanner.processImage(input);
      for (final b in barcodes) {
        final value = b.rawValue;
        if (value != null && value.isNotEmpty) {
          _done = true;
          await _controller?.stopImageStream();
          if (!mounted) return;
          Toast.success(context, '扫码成功，等待服务器确认登录');
          Navigator.of(context).pop(value);
          return;
        }
      }
    } catch (_) {
      // 单帧失败忽略，继续下一帧
    } finally {
      _busy = false;
    }
  }

  Future<void> _toggleFlash() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    _flashOn = !_flashOn;
    await c.setFlashMode(_flashOn ? FlashMode.torch : FlashMode.off);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller?.dispose();
    _scanner.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (controller != null && controller.value.isInitialized)
            CameraPreview(controller)
          else
            const Center(
                child: CircularProgressIndicator(color: Colors.white)),
          SafeArea(
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: _toggleFlash,
                      icon: Icon(
                        _flashOn ? Icons.flash_on : Icons.flash_off,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const Text(
                  '扫码登录',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 40),
                  child: Text(
                    '在已登录的设备上打开 Breeze，扫描登录二维码即可在此设备登录',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                ),
                const Spacer(),
                Container(
                  width: 260,
                  height: 260,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white, width: 2),
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
                const Spacer(flex: 2),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
