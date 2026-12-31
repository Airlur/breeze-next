import '../../platform/io_shim.dart';
import '../../config/app_route.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:breeze/widgets/common/device_avatar.dart';
import '../../models/device.dart';
import '../../models/file.dart';
import '../../models/message.dart';
import '../common/file_type_icon.dart';
import '../common/share_sheet.dart';
import '../common/toast.dart';
import 'image_viewer_screen.dart';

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
  final void Function(LongPressStartDetails)? onLongPressStart;
  final VoidCallback? onAvatarDoubleTap;

  /// 发送设备（有则头像统一用 DeviceAvatar，无则首字母兜底）
  final Device? device;

  /// 气泡本体 GlobalKey：主页长按菜单按气泡 RenderBox 对齐底边
  final GlobalKey? bubbleKey;
  final VoidCallback? onAvatarLongPress;

  /// 点图片打开 App 内查看页（块5，含删除撤销由主页接线）；为空时气泡自己打开（无删除）
  final void Function(Message message, FileModel file)? onOpenImage;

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
    this.onLongPressStart,
    this.onAvatarDoubleTap,
    this.device,
    this.bubbleKey,
    this.onAvatarLongPress,
    this.onOpenImage,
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
      child: device != null
          ? DeviceAvatar(device: device!, size: 40, circle: avatarCircle)
          : Container(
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

    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Widget meta = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          deviceName,
          style: TextStyle(
            fontSize: 12,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          message.formattedTime,
          style: TextStyle(
            fontSize: 11,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
          ),
        ),
        if (message.isEdited)
          Text(
            ' · 已编辑',
            style: TextStyle(
              fontSize: 11,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
            ),
          ),
        if (targetName != null)
          Text(
            ' · → $targetName',
            style: TextStyle(fontSize: 11, color: scheme.primary),
          ),
      ],
    );

    final Widget bubble = GestureDetector(
      key: bubbleKey,
      onTap: onTap,
      onLongPress: onLongPress,
      onLongPressStart: onLongPressStart,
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

    final Widget row = Container(
      color: selected
          ? scheme.primary.withValues(alpha: 0.12)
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
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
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

    // 新消息飞入（beta.5）：仅时间戳在最近 3 秒内的消息播
    // 250ms 上移 + 淡入；旧消息与滚动回看不播，避免列表乱跳。
    // 只做透明度/位移变换、不改变布局尺寸，列表高度不受影响。
    final int ageMs =
        DateTime.now().millisecondsSinceEpoch - message.timestamp;
    if (ageMs < 0 || ageMs >= 3000) return row;
    return TweenAnimationBuilder<double>(
      // 以消息 id 为 key：新消息插入列表头部时拿到全新动画状态，
      // 不会复用上一条消息已播完的动画而直接静止出现
      key: ValueKey<String>('msg-entry-${message.id}'),
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: child,
        ),
      ),
      child: row,
    );
  }

  /// 气泡白色表面：用 Theme 的 surface（浅色为白）与页面背景拉开层次，
  /// 深色用 surfaceContainerHigh；玻璃主题 surface 半透明时沿用卡片色透光。
  /// 不写死灰色，配合主题（子任务 B）调整背景/表面色阶。
  static Color bubbleColor(BuildContext context, bool dark) {
    final ThemeData theme = Theme.of(context);
    final Color? card = theme.cardTheme.color;
    if (card != null && card.a < 0.99) return card;
    final ColorScheme scheme = theme.colorScheme;
    return dark ? scheme.surfaceContainerHigh : scheme.surface;
  }

  static Color bubbleBorder(BuildContext context) =>
      Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.7);

  /// 轻投影让白气泡从背景上浮起来，层次分明
  static List<BoxShadow> bubbleShadow(BuildContext context, bool dark) => [
        BoxShadow(
          color: Theme.of(context)
              .colorScheme
              .shadow
              .withValues(alpha: dark ? 0.35 : 0.08),
          blurRadius: 10,
          offset: const Offset(0, 2),
        ),
      ];

  Widget _content(BuildContext context, bool dark) {
    if (message.isText) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: bubbleColor(context, dark),
          border: Border.all(color: bubbleBorder(context)),
          boxShadow: bubbleShadow(context, dark),
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(isSelf ? 18 : 6),
            topRight: Radius.circular(isSelf ? 6 : 18),
            bottomLeft: const Radius.circular(18),
            bottomRight: const Radius.circular(18),
          ),
        ),
        child: _LinkText(
          text: message.content,
          color: Theme.of(context).colorScheme.onSurface,
          linkColor: Theme.of(context).colorScheme.primary,
        ),
      );
    }

    final FileModel? f = file;
    if (f == null) {
      return _fileCard(context, dark, '文件信息缺失', '');
    }
    if (message.type == 'voice' || f.isAudio) {
      return _VoiceBubble(file: f, isSelf: isSelf);
    }
    if (f.isImage && File(f.url).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: GestureDetector(
          onTap: () {
            if (multiMode) {
              onTap?.call();
            } else if (onOpenImage != null) {
              onOpenImage!(message, f);
            } else {
              Navigator.push(
                context,
                AppPageRoute(builder: (_) => ImageViewerScreen(file: f)),
              );
            }
          },
          child: Hero(
            tag: 'image_${f.id}',
            child: Image(
              image: localImageProvider(f.url),
              width: 220,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) =>
                  _fileCard(context, dark, f.filename, f.formattedSize),
            ),
          ),
        ),
      );
    }
    return GestureDetector(
      onTap: () => _openFile(context, f),
      child: _fileCard(context, dark, f.filename, f.formattedSize),
    );
  }

  /// 文件卡片：左侧 TG 折角格式图标（块2，与文件管理列表共用）
  Widget _fileCard(BuildContext context, bool dark, String name, String size) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bubbleColor(context, dark),
        border: Border.all(color: bubbleBorder(context)),
        boxShadow: bubbleShadow(context, dark),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FileTypeIcon(filename: name, size: 46),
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
                      style: TextStyle(
                          fontSize: 12,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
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
    if (kIsWeb) {
      // Web 无本地打开，走分享面板保存/分享本体
      await showShareSheet(context, title: f.filename, filePath: f.url);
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
    final RegExp regExp =
        RegExp(r'((https?:\/\/)?([a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}(\/\S*)?)');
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

/// 语音气泡（块5）：波形 + 秒数（不显示文件大小），点击播放/暂停（暂停可续播），
/// 播放进度在波形上点亮。时长优先用落库的 durationSeconds，
/// 旧语音/音频附件无时长时用播放器探测。
/// 转文字接口见 services/local/voice_transcription.dart（本块不做转写）。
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
  bool _started = false;
  Duration _position = Duration.zero;
  Duration? _duration;

  int? get _seconds => widget.file.durationSeconds ?? _duration?.inSeconds;

  @override
  void initState() {
    super.initState();
    _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _playing = false;
          _started = false;
          _position = Duration.zero;
        });
      }
    });
    _player.onPositionChanged.listen((pos) {
      if (mounted) setState(() => _position = pos);
    });
    _player.onDurationChanged.listen((dur) {
      if (mounted) setState(() => _duration = dur);
    });
    if (widget.file.durationSeconds == null) _probeDuration();
  }

  Future<void> _probeDuration() async {
    try {
      if (!File(widget.file.url).existsSync()) return;
      await _player.setSource(await _source());
      final Duration? dur = await _player.getDuration();
      if (mounted && dur != null) setState(() => _duration = dur);
    } catch (_) {
      // 探测失败就只显示「语音」，不打扰用户
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  /// Web 本体在内存文件系统，按字节播放；原生按文件路径。
  Future<Source> _source() async => kIsWeb
      ? BytesSource(await File(widget.file.url).readAsBytes())
      : DeviceFileSource(widget.file.url);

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
        if (_started) {
          await _player.resume();
        } else {
          await _player.play(await _source());
          _started = true;
        }
        if (mounted) setState(() => _playing = true);
      }
    } catch (e) {
      if (mounted) Toast.error(context, '播放失败：$e');
    }
  }

  String get _secondsLabel {
    final int? sec = _seconds;
    if (sec == null) return '语音';
    if (sec < 60) return '$sec"';
    return "${sec ~/ 60}'${(sec % 60).toString().padLeft(2, '0')}\"";
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    // 与文本气泡一致：白色表面（Theme surface，自己/他人同色）
    final Color bg = MessageBubble.bubbleColor(context, dark);
    final Color fg = Theme.of(context).colorScheme.onSurface;
    final int sec = _seconds ?? 6;
    // 气泡宽度随时长伸缩（微信式），封顶避免占满屏
    final double width = (150 + sec * 4).clamp(150, 240).toDouble();
    const int barCount = 18;
    final double progress = _duration == null || _duration!.inMilliseconds == 0
        ? 0
        : (_position.inMilliseconds / _duration!.inMilliseconds)
            .clamp(0.0, 1.0);
    // 波形高度由文件名稳定生成，同一条语音每次长得一样
    final int seed = widget.file.filename.hashCode;
    return GestureDetector(
      onTap: _toggle,
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          border: Border.all(color: MessageBubble.bubbleBorder(context)),
          boxShadow: MessageBubble.bubbleShadow(context, dark),
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(widget.isSelf ? 18 : 6),
            topRight: Radius.circular(widget.isSelf ? 6 : 18),
            bottomLeft: const Radius.circular(18),
            bottomRight: const Radius.circular(18),
          ),
        ),
        child: Row(
          children: [
            Icon(
                _playing
                    ? Icons.pause_circle_outline
                    : Icons.play_circle_outline,
                color: fg,
                size: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Row(
                children: List.generate(barCount, (i) {
                  final int h = 6 + ((seed >> (i % 12)) + i * 7) % 16;
                  final bool lit =
                      _playing || _started ? i / barCount <= progress : false;
                  return Expanded(
                    child: Container(
                      height: h.toDouble(),
                      margin: const EdgeInsets.symmetric(horizontal: 1.2),
                      decoration: BoxDecoration(
                        color: fg.withValues(alpha: lit ? 0.95 : 0.40),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(width: 10),
            Text(_secondsLabel,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: fg.withValues(alpha: 0.75))),
          ],
        ),
      ),
    );
  }
}
