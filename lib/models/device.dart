/// 设备模型（本地表 + 模拟种子设备共用）
class Device {
  final String id;
  final String deviceId;
  final String deviceName;
  final String deviceType;
  final bool isMaster;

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
    this.isOnline = false,
    this.lastActive,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  String get initials {
    final String name = deviceName.trim();
    if (name.isEmpty) return '?';
    return name.substring(0, 1).toUpperCase();
  }

  Device copyWith({
    String? deviceName,
    bool? isOnline,
    DateTime? lastActive,
  }) {
    return Device(
      id: id,
      deviceId: deviceId,
      deviceName: deviceName ?? this.deviceName,
      deviceType: deviceType,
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
      'is_master': isMaster ? 1 : 0,
      'is_online': isOnline ? 1 : 0,
      'last_active': lastActive?.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory Device.fromMap(Map<String, dynamic> map) {
    return Device(
      id: map['id']?.toString() ?? '',
      deviceId: map['device_id']?.toString() ?? '',
      deviceName: map['device_name']?.toString() ?? '未知设备',
      deviceType: map['device_type']?.toString() ?? 'unknown',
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
