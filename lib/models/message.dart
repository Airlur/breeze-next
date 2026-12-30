import 'package:uuid/uuid.dart';

/// 消息模型。type: text / file / voice（voice 的 content 为 file_id）
class Message {
  final String id;
  final String content;
  final String type;
  final String senderDeviceId;

  /// 目标设备 id，null 表示全部设备
  final String? targetDeviceId;
  final int timestamp;
  final bool isEncrypted;
  final bool isEdited;
  final bool isDeleted;
  final DateTime createdAt;

  Message({
    String? id,
    required this.content,
    required this.type,
    required this.senderDeviceId,
    this.targetDeviceId,
    DateTime? timestamp,
    this.isEncrypted = false,
    this.isEdited = false,
    this.isDeleted = false,
    DateTime? createdAt,
  })  : id = id ?? const Uuid().v4(),
        timestamp = (timestamp ?? DateTime.now()).millisecondsSinceEpoch,
        createdAt = createdAt ?? DateTime.now();

  bool get isText => type == 'text';
  bool get isFile => type == 'file' || type == 'voice';

  String get formattedTime {
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final now = DateTime.now();
    String hm(DateTime d) =>
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    if (date.year == now.year && date.month == now.month && date.day == now.day) {
      return hm(date);
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (date.year == yesterday.year &&
        date.month == yesterday.month &&
        date.day == yesterday.day) {
      return '昨天 ${hm(date)}';
    }
    if (date.year == now.year) {
      return '${date.month}月${date.day}日 ${hm(date)}';
    }
    return '${date.year}年${date.month}月${date.day}日 ${hm(date)}';
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'content': content,
      'type': type,
      'sender_device_id': senderDeviceId,
      'target_device_id': targetDeviceId,
      'timestamp': timestamp,
      'is_encrypted': isEncrypted ? 1 : 0,
      'is_edited': isEdited ? 1 : 0,
      'is_deleted': isDeleted ? 1 : 0,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory Message.fromMap(Map<String, dynamic> map) {
    final Object? ts = map['timestamp'];
    final int tsInt = ts is int
        ? ts
        : int.tryParse(ts?.toString() ?? '') ??
            DateTime.now().millisecondsSinceEpoch;
    return Message(
      id: map['id']?.toString(),
      content: map['content']?.toString() ?? '',
      type: map['type']?.toString() ?? 'text',
      senderDeviceId: map['sender_device_id']?.toString() ?? '',
      targetDeviceId: map['target_device_id']?.toString(),
      timestamp: DateTime.fromMillisecondsSinceEpoch(tsInt),
      isEncrypted: map['is_encrypted'] == 1 || map['is_encrypted'] == true,
      isEdited: map['is_edited'] == 1 || map['is_edited'] == true,
      isDeleted: map['is_deleted'] == 1 || map['is_deleted'] == true,
      createdAt:
          DateTime.tryParse(map['created_at']?.toString() ?? '') ??
              DateTime.now(),
    );
  }

  String toQrData() => isText ? content : '$type:$id';

  Message copyWith({
    String? id,
    String? content,
    String? type,
    String? senderDeviceId,
    String? targetDeviceId,
    bool clearTarget = false,
    int? timestamp,
    bool? isEncrypted,
    bool? isEdited,
    bool? isDeleted,
    DateTime? createdAt,
  }) {
    return Message(
      id: id ?? this.id,
      content: content ?? this.content,
      type: type ?? this.type,
      senderDeviceId: senderDeviceId ?? this.senderDeviceId,
      targetDeviceId: clearTarget ? null : (targetDeviceId ?? this.targetDeviceId),
      timestamp: DateTime.fromMillisecondsSinceEpoch(timestamp ?? this.timestamp),
      isEncrypted: isEncrypted ?? this.isEncrypted,
      isEdited: isEdited ?? this.isEdited,
      isDeleted: isDeleted ?? this.isDeleted,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
