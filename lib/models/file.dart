/// 文件模型，url 存本地文件绝对路径
class FileModel {
  final String id;
  final String url;
  final String filename;
  final int size;
  final String mimeType;
  final String uploadedBy;
  final DateTime createdAt;

  /// 语音/音频时长（秒），块5 起录音落库时写入；旧文件为 null，气泡播放时探测
  final int? durationSeconds;

  FileModel({
    required this.id,
    required this.url,
    required this.filename,
    required this.size,
    required this.mimeType,
    required this.uploadedBy,
    DateTime? createdAt,
    this.durationSeconds,
  }) : createdAt = createdAt ?? DateTime.now();

  bool get isImage => mimeType.startsWith('image/');
  bool get isVideo => mimeType.startsWith('video/');
  bool get isAudio => mimeType.startsWith('audio/');

  String get extension {
    final int i = filename.lastIndexOf('.');
    return i >= 0 ? filename.substring(i + 1).toLowerCase() : '';
  }

  String get formattedSize {
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    if (size < 1024 * 1024 * 1024) {
      return '${(size / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(size / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'url': url,
      'filename': filename,
      'size': size,
      'mime_type': mimeType,
      'uploaded_by': uploadedBy,
      'created_at': createdAt.toIso8601String(),
      'duration_seconds': durationSeconds,
    };
  }

  factory FileModel.fromMap(Map<String, dynamic> map) {
    final Object? s = map['size'];
    return FileModel(
      id: map['id']?.toString() ?? '',
      url: map['url']?.toString() ?? '',
      filename: map['filename']?.toString() ?? '未命名文件',
      size: s is int ? s : int.tryParse(s?.toString() ?? '') ?? 0,
      mimeType: map['mime_type']?.toString() ?? 'application/octet-stream',
      uploadedBy: map['uploaded_by']?.toString() ?? '',
      createdAt:
          DateTime.tryParse(map['created_at']?.toString() ?? '') ??
              DateTime.now(),
      durationSeconds: map['duration_seconds'] is int
          ? map['duration_seconds'] as int
          : int.tryParse(map['duration_seconds']?.toString() ?? ''),
    );
  }
}
