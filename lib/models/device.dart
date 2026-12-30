/// 设备模型（本地表 + 模拟种子设备共用）
class Device {
  final String id;
  final String deviceId;
  final String deviceName;
  final String deviceType;
  final bool isMaster;
  final String category;
  final String? avatar;

  /// 在线状态（第一阶段为模拟）
  final bool isOnline;
  final DateTime? lastActive;
  final DateTime createdAt;

  Device({
    required this.id,
    required this.deviceId,
    required this.deviceName,
    required this.deviceType,
    this.isMaster = false,
    String? category,
    this.avatar,
    this.isOnline = false,
    this.lastActive,
    DateTime? createdAt,
  }) : category = category ?? inferCategory(deviceType),
       createdAt = createdAt ?? DateTime.now();

  /// 类别只有手机 / 电脑 / 平板 / Web（已去掉服务器）。
  static const List<String> categories = ['手机', '电脑', '平板', 'Web'];

  static String inferCategory(String type) {
    final t = type.toLowerCase();
    if (t.startsWith('web') || t.contains('browser')) return 'Web';
    if (t.contains('tablet') || t.contains('ipad')) return '平板';
    if (t.contains('windows') || t.contains('mac') || t.contains('linux') || t.contains('desktop') || t.contains('server')) return '电脑';
    return '手机';
  }

  /// 旧数据归一：服务器→电脑，未知类别按类型推断。
  static String normalizeCategory(String? category, String type) {
    if (category == '服务器') return '电脑';
    if (category != null && categories.contains(category)) return category;
    return inferCategory(type);
  }

  String get initials {
    final String name = deviceName.trim();
    if (name.isEmpty) return '?';
    return name.substring(0, 1).toUpperCase();
  }

  Device copyWith({
    String? deviceName,
    String? category,
    String? avatar,
    bool? isOnline,
    DateTime? lastActive,
  }) {
    return Device(
      id: id,
      deviceId: deviceId,
      deviceName: deviceName ?? this.deviceName,
      deviceType: deviceType,
      category: category ?? this.category,
      avatar: avatar ?? this.avatar,
      isMaster: isMaster,
      isOnline: isOnline ?? this.isOnline,
      lastActive: lastActive ?? this.lastActive,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'device_id': deviceId,
      'device_name': deviceName,
      'device_type': deviceType,
      'category': category,
      'avatar': avatar,
      'is_master': isMaster ? 1 : 0,
      'is_online': isOnline ? 1 : 0,
      'last_active': lastActive?.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
    };
  }

  static String? _normalizeAvatar(String? avatar) {
    if (avatar == null || avatar.isEmpty || avatar == 'server') return null;
    return avatar;
  }

  factory Device.fromMap(Map<String, dynamic> map) {
    return Device(
      id: map['id']?.toString() ?? '',
      deviceId: map['device_id']?.toString() ?? '',
      deviceName: (map['device_name']?.toString() ?? '未知设备').replaceAll('（模拟）', ''),
      deviceType: map['device_type']?.toString() ?? 'unknown',
      category: normalizeCategory(
        map['category']?.toString(),
        map['device_type']?.toString() ?? 'unknown',
      ),
      avatar: _normalizeAvatar(map['avatar']?.toString()),
      isMaster: map['is_master'] == 1 || map['is_master'] == true,
      isOnline: map['is_online'] == 1 || map['is_online'] == true,
      lastActive: map['last_active'] != null
          ? DateTime.tryParse(map['last_active'].toString())
          : null,
      createdAt:
          DateTime.tryParse(map['created_at']?.toString() ?? '') ??
              DateTime.now(),
    );
  }
}
