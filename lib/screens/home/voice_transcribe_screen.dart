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

/// QQ 式右滑转文字的编辑页（第三轮）：
/// 上方原语音气泡可试听，下方文字编辑区。
/// 转文字尚未接入（占位说明，不假装识别）：可手动输入文字后点「发送」，
/// 或点「发送原语音」直接发语音条；返回则语音保留待发送。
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
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final bool canSendText = _textController.text.trim().isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('转文字'),
        actions: [
          PressScale(
            child: IconButton(
              icon: const Icon(Icons.delete_outline, color: Color(0xFFE5484D)),
              tooltip: '删除语音',
              onPressed: () => Navigator.pop(
                context,
                const VoiceTranscribeResult(VoiceTranscribeAction.delete),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Align(
                alignment: Alignment.centerRight,
                child: _voiceBubble(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0A84FF).withValues(alpha: 0.10),
                  border: Border.all(
                      color: const Color(0xFF0A84FF).withValues(alpha: 0.30)),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline,
                        size: 18, color: Color(0xFF0A84FF)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '转文字功能即将上线，当前为占位，暂不能自动识别这条语音。'
                        '你可以手动输入文字后发送，或直接发送原语音；'
                        '返回则保留语音待发送。',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color:
                              dark ? Colors.white70 : const Color(0xFF475467),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: TextField(
                  controller: _textController,
                  autofocus: true,
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  style: const TextStyle(fontSize: 16, height: 1.5),
                  decoration: const InputDecoration(
                    hintText: '输入文字…（转文字上线后将自动填入识别结果，可再编辑）',
                    border: InputBorder.none,
                    filled: false,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: PressScale(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.pop(
                          context,
                          const VoiceTranscribeResult(
                              VoiceTranscribeAction.sendVoice),
                        ),
                        icon: const Icon(Icons.mic_outlined, size: 19),
                        label: const Text('发送原语音'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PressScale(
                      child: FilledButton(
                        onPressed: canSendText
                            ? () => Navigator.pop(
                                  context,
                                  VoiceTranscribeResult(
                                    VoiceTranscribeAction.sendText,
                                    _textController.text.trim(),
                                  ),
                                )
                            : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0A84FF),
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const Text('发送', style: TextStyle(fontSize: 16)),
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

  /// 原语音气泡（QQ 蓝）：点按试听/暂停，波形 + 秒数。
  Widget _voiceBubble() {
    return PressScale(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _togglePlay,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: const BoxDecoration(
            color: Color(0xFF0A9CFF),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(6),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_playing ? Icons.pause : Icons.play_arrow,
                  color: Colors.white, size: 22),
              const SizedBox(width: 8),
              SizedBox(
                width: 130,
                height: 30,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    for (final double level in widget.waveLevels)
                      Expanded(
                        child: Container(
                          height: 4 + level * 24,
                          margin: const EdgeInsets.symmetric(horizontal: 1.1),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.95),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${widget.seconds}"',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
