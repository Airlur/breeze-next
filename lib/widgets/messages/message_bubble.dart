import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/file.dart';
import '../../models/message.dart';
import '../common/toast.dart';

/// 单条消息：自己右对齐、其他设备左对齐，含头像/设备名/时间
class MessageBubble extends StatelessWidget {
  final Message message;
  final bool isSelf;
  final String deviceName;
  final String? targetName;
  final bool avatarCircle;
  final FileModel? file;
  final bool multiMode;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onAvatarDoubleTap;
  final VoidCallback? onAvatarLongPress;

  const MessageBubble({
    super.key,
    required this.message,
    required this.isSelf,
    required this.deviceName,
    this.targetName,
    required this.avatarCircle,
    this.file,
    this.multiMode = false,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.onAvatarDoubleTap,
    this.onAvatarLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final String initial = deviceName.trim().isEmpty
        ? '?'
        : deviceName.trim().substring(0, 1).toUpperCase();

    final Widget avatar = GestureDetector(
      onDoubleTap: onAvatarDoubleTap,
      onLongPress: onAvatarLongPress,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: isSelf
              ? (dark ? Colors.white : Colors.black87)
              : (dark ? Colors.white24 : Colors.black54),
          borderRadius: BorderRadius.circular(avatarCircle ? 20 : 11),
        ),
        alignment: Alignment.center,
        child: Text(
          initial,
          style: TextStyle(
            color: isSelf && dark ? Colors.black : Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );

    final Widget meta = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          deviceName,
          style: TextStyle(
            fontSize: 12,
            color: dark ? Colors.white60 : Colors.black54,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          message.formattedTime,
          style: TextStyle(
            fontSize: 11,
            color: dark ? Colors.white38 : Colors.black38,
          ),
        ),
        if (message.isEdited)
          Text(
            ' · 已编辑',
            style: TextStyle(
              fontSize: 11,
              color: dark ? Colors.white38 : Colors.black38,
            ),
          ),
        if (targetName != null)
          Text(
            ' · → $targetName',
            style: const TextStyle(fontSize: 11, color: Color(0xFF4A90D9)),
          ),
      ],
    );

    final Widget bubble = GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: _content(context, dark),
    );

    final Widget column = Column(
      crossAxisAlignment:
          isSelf ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        meta,
        const SizedBox(height: 4),
        bubble,
      ],
    );

    return Container(
      color: selected
          ? const Color(0xFF4A90D9).withValues(alpha: 0.12)
          : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        mainAxisAlignment:
            isSelf ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (multiMode) ...[
            Icon(
              selected
                  ? Icons.check_circle
                  : Icons.radio_button_unchecked_outlined,
              color: selected ? const Color(0xFF4A90D9) : Colors.grey,
              size: 22,
            ),
            const SizedBox(width: 8),
          ],
          if (!isSelf) ...[avatar, const SizedBox(width: 8)],
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.72,
              ),
              child: column,
            ),
          ),
          if (isSelf) ...[const SizedBox(width: 8), avatar],
        ],
      ),
    );
  }

  /// 气泡底色：自己与他人统一灰底（块1，去掉黑底白字）；
  /// 玻璃主题下卡片色为半透明，沿用它以保留透光感。
  static Color bubbleColor(BuildContext context, bool dark) {
    final Color? card = Theme.of(context).cardTheme.color;
    if (card != null && card.a < 0.99) return card;
    return dark ? const Color(0xFF26262B) : const Color(0xFFEEF0F3);
  }

  static Color bubbleBorder(bool dark) => dark
      ? Colors.white.withValues(alpha: 0.08)
      : Colors.black.withValues(alpha: 0.04);

  Widget _content(BuildContext context, bool dark) {
    if (message.isText) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: bubbleColor(context, dark),
          border: Border.all(color: bubbleBorder(dark)),
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(isSelf ? 18 : 6),
            topRight: Radius.circular(isSelf ? 6 : 18),
            bottomLeft: const Radius.circular(18),
            bottomRight: const Radius.circular(18),
          ),
        ),
        child: _LinkText(
          text: message.content,
          color: dark ? Colors.white : const Color(0xFF111111),
          linkColor: const Color(0xFF4A90D9),
        ),
      );
    }

    final FileModel? f = file;
    if (f == null) {
      return _fileCard(context, dark, '文件信息缺失', '', Icons.broken_image_outlined);
    }
    if (message.type == 'voice' || f.isAudio) {
      return _VoiceBubble(file: f, isSelf: isSelf);
    }
    if (f.isImage && File(f.url).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: GestureDetector(
          onTap: () => _openFile(context, f),
          child: Image.file(
            File(f.url),
            width: 220,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _fileCard(
                context, dark, f.filename, f.formattedSize, Icons.image_outlined),
          ),
        ),
      );
    }
    return GestureDetector(
      onTap: () => _openFile(context, f),
      child: _fileCard(
        context,
        dark,
        f.filename,
        f.formattedSize,
        f.isVideo ? Icons.movie_outlined : Icons.insert_drive_file_outlined,
      ),
    );
  }

  Widget _fileCard(
      BuildContext context, bool dark, String name, String size, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bubbleColor(context, dark),
        border: Border.all(color: bubbleBorder(dark)),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: dark ? Colors.white12 : Colors.black.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 22),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w500)),
                if (size.isNotEmpty)
                  Text(size,
                      style:
                          const TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openFile(BuildContext context, FileModel f) async {
    if (!File(f.url).existsSync()) {
      Toast.warning(context, '本地文件不存在');
      return;
    }
    final result = await OpenFilex.open(f.url);
    if (!context.mounted) return;
    if (result.type != ResultType.done) {
      Toast.error(context, '打开失败：${result.message}');
    }
  }
}

/// 带链接识别的文本
class _LinkText extends StatefulWidget {
  final String text;
  final Color color;
  final Color linkColor;
  const _LinkText(
      {required this.text, required this.color, required this.linkColor});

  @override
  State<_LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<_LinkText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    final RegExp regExp = RegExp(
        r'((https?:\/\/)?([a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}(\/\S*)?)');
    final List<TextSpan> spans = [];
    int start = 0;
    for (final match in regExp.allMatches(widget.text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: widget.text.substring(start, match.start)));
      }
      final String urlText = match.group(0)!;
      final recognizer = TapGestureRecognizer()
        ..onTap = () async {
          final Uri uri = Uri.parse(
              urlText.startsWith('http') ? urlText : 'https://$urlText');
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        };
      _recognizers.add(recognizer);
      spans.add(TextSpan(
        text: urlText,
        style: TextStyle(
          color: widget.linkColor,
          decoration: TextDecoration.underline,
          decorationColor: widget.linkColor,
        ),
        recognizer: recognizer,
      ));
      start = match.end;
    }
    if (start < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(start)));
    }
    return Text.rich(
      TextSpan(
        style: TextStyle(fontSize: 15, height: 1.45, color: widget.color),
        children: spans,
      ),
    );
  }
}

/// 语音气泡：点击播放/暂停
class _VoiceBubble extends StatefulWidget {
  final FileModel file;
  final bool isSelf;
  const _VoiceBubble({required this.file, required this.isSelf});

  @override
  State<_VoiceBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends State<_VoiceBubble> {
  final AudioPlayer _player = AudioPlayer();
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    try {
      if (_playing) {
        await _player.pause();
        if (mounted) setState(() => _playing = false);
      } else {
        if (!File(widget.file.url).existsSync()) {
          if (mounted) Toast.warning(context, '语音文件不存在');
          return;
        }
        await _player.play(DeviceFileSource(widget.file.url));
        if (mounted) setState(() => _playing = true);
      }
    } catch (e) {
      if (mounted) Toast.error(context, '播放失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    // 与文本气泡一致：统一灰底
    final Color bg = MessageBubble.bubbleColor(context, dark);
    final Color fg = dark ? Colors.white : const Color(0xFF111111);
    return GestureDetector(
      onTap: _toggle,
      child: Container(
        width: 180,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          border: Border.all(color: MessageBubble.bubbleBorder(dark)),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Icon(_playing ? Icons.pause_circle_outline : Icons.play_circle_outline,
                color: fg, size: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Row(
                children: List.generate(
                  14,
                  (i) => Container(
                    width: 3,
                    height: 8 + (i % 4) * 4.0,
                    margin: const EdgeInsets.only(right: 3),
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: _playing ? 0.9 : 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
            Text(widget.file.formattedSize,
                style: TextStyle(fontSize: 11, color: fg.withValues(alpha: 0.7))),
          ],
        ),
      ),
    );
  }
}
