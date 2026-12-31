import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../widgets/common/press_scale.dart';

/// 转文字编辑页的结果：发送原语音 / 发送手动输入的文字 / 删除语音。
/// 直接返回（null）表示先保留待发送，回到输入框上方的待发送状态。
enum VoiceTranscribeAction { sendVoice, sendText, delete }

class VoiceTranscribeResult {
  final VoiceTranscribeAction action;
  final String text;
  const VoiceTranscribeResult(this.action, [this.text = '']);
}

/// 微信式右滑转文字编辑页：深灰底（不随主题），左上 × 返回保留待发送，
/// 右上垃圾桶删除；中间宽蓝气泡可编辑文字，底部发送原语音 / 发送。
/// 转文字尚未接入（气泡内占位说明，不假装识别）：可手动输入文字后点
/// 「发送」，或点「发送原语音」直接发语音条；气泡右下可试听原语音。
class VoiceTranscribeScreen extends StatefulWidget {
  final String voicePath;
  final int seconds;
  final List<double> waveLevels;

  const VoiceTranscribeScreen({
    super.key,
    required this.voicePath,
    required this.seconds,
    required this.waveLevels,
  });

  @override
  State<VoiceTranscribeScreen> createState() => _VoiceTranscribeScreenState();
}

class _VoiceTranscribeScreenState extends State<VoiceTranscribeScreen> {
  final TextEditingController _textController = TextEditingController();
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<void>? _completeSub;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _completeSub = _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
    _textController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _completeSub?.cancel();
    _player.dispose();
    _textController.dispose();
    super.dispose();
  }

  Future<void> _togglePlay() async {
    if (_playing) {
      await _player.pause();
      if (mounted) setState(() => _playing = false);
      return;
    }
    await _player.play(DeviceFileSource(widget.voicePath));
    if (mounted) setState(() => _playing = true);
  }

  @override
  Widget build(BuildContext context) {
    final bool canSendText = _textController.text.trim().isNotEmpty;
    return Scaffold(
      // 深灰底固定，不随主题（对参考图编辑页）
      backgroundColor: const Color(0xFF3C3C3C),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶栏：左上 × 返回保留待发送，右上垃圾桶删除（克制）
            Row(
              children: [
                PressScale(
                  child: IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    iconSize: 28,
                    tooltip: '返回（保留待发送）',
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
                const Spacer(),
                PressScale(
                  child: IconButton(
                    icon: Icon(Icons.delete_outline,
                        color: Colors.white.withValues(alpha: 0.7)),
                    iconSize: 24,
                    tooltip: '删除语音',
                    onPressed: () => Navigator.pop(
                      context,
                      const VoiceTranscribeResult(
                          VoiceTranscribeAction.delete),
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(flex: 5),
            // 宽蓝气泡：可编辑文字 + 右下试听小波形
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: _editBubble(),
            ),
            const Spacer(flex: 4),
            // 底部：发送原语音（灰胶囊）/ 发送（白胶囊黑字，无文字禁用）
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
              child: Row(
                children: [
                  const Spacer(),
                  PressScale(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.pop(
                        context,
                        const VoiceTranscribeResult(
                            VoiceTranscribeAction.sendVoice),
                      ),
                      child: Container(
                        height: 54,
                        padding: const EdgeInsets.symmetric(horizontal: 26),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFF6B6B6B),
                          borderRadius: BorderRadius.circular(27),
                        ),
                        child: const Text(
                          '发送原语音',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  PressScale(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: canSendText
                          ? () => Navigator.pop(
                                context,
                                VoiceTranscribeResult(
                                  VoiceTranscribeAction.sendText,
                                  _textController.text.trim(),
                                ),
                              )
                          : null,
                      child: Container(
                        height: 54,
                        padding: const EdgeInsets.symmetric(horizontal: 44),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: canSendText
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(27),
                        ),
                        child: Text(
                          '发送',
                          style: TextStyle(
                            color: canSendText
                                ? Colors.black
                                : Colors.black.withValues(alpha: 0.38),
                            fontSize: 17,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 宽蓝气泡：文字可编辑，占位说明转文字未上线、需手动输入；
  /// 右下小波形+秒数点按试听/暂停原语音，右下带小尖角。
  Widget _editBubble() {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 96),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          decoration: BoxDecoration(
            color: const Color(0xFF0A9CFF),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _textController,
                autofocus: true,
                maxLines: null,
                minLines: 1,
                cursorColor: Colors.white,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  height: 1.4,
                ),
                decoration: InputDecoration(
                  hintText: '转文字未上线，手动输入文字…',
                  hintStyle: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 17,
                  ),
                  border: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: PressScale(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _togglePlay,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _playing ? Icons.pause : Icons.play_arrow,
                          color: Colors.white,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 54,
                          height: 16,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              for (final double level in widget.waveLevels)
                                Container(
                                  width: 2.4,
                                  height: 3 + level * 13,
                                  decoration: BoxDecoration(
                                    color: Colors.white
                                        .withValues(alpha: 0.9),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${widget.seconds}"',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [
                              FontFeature.tabularFigures()
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        // 气泡下尖角（右下）
        Positioned(
          right: 52,
          bottom: -6,
          child: Transform.rotate(
            angle: 0.7853981633974483, // 45 度
            child: Container(
              width: 14,
              height: 14,
              color: const Color(0xFF0A9CFF),
            ),
          ),
        ),
      ],
    );
  }
}
