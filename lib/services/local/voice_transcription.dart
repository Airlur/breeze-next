/// 语音转文字接口预留（块5 只留接口，不做转写）：
/// 后续接本地模型或服务端 ASR 时实现 [VoiceTranscriptionService]，
/// 语音气泡拿到结果后在气泡下方展示文字即可，录音/播放链路不用改。
abstract class VoiceTranscriptionService {
  /// 把本地语音文件转成文字；无法转写时返回 null。
  Future<String?> transcribe(String filePath, {String language = 'zh-CN'});

  /// 当前实现是否可用（模型未下载/服务未配置时为 false，UI 不展示入口）
  bool get isAvailable;
}

/// 占位实现：尚未接入转写，恒不可用。
class NoopVoiceTranscriptionService implements VoiceTranscriptionService {
  const NoopVoiceTranscriptionService();

  @override
  bool get isAvailable => false;

  @override
  Future<String?> transcribe(String filePath,
          {String language = 'zh-CN'}) async =>
      null;
}

/// 全局转写服务（后续替换为真实实现）
const VoiceTranscriptionService voiceTranscription =
    NoopVoiceTranscriptionService();
