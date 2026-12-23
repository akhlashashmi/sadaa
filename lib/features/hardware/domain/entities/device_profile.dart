/// Immutable representation of the device hardware capability profile.
class DeviceProfile {
  final bool isArm64;
  final int totalRamMb;
  final int cpuCores;
  final bool hasNeon;
  final bool hasFp16;
  final bool hasDotProd;
  final String socModel;

  const DeviceProfile({
    required this.isArm64,
    required this.totalRamMb,
    required this.cpuCores,
    required this.hasNeon,
    required this.hasFp16,
    required this.hasDotProd,
    required this.socModel,
  });

  factory DeviceProfile.fromMap(Map<String, dynamic> map) {
    return DeviceProfile(
      isArm64: map['isArm64'] as bool? ?? false,
      totalRamMb: (map['totalRamMb'] as num?)?.toInt() ?? 0,
      cpuCores: (map['cpuCores'] as num?)?.toInt() ?? 1,
      hasNeon: map['hasNeon'] as bool? ?? false,
      hasFp16: map['hasFp16'] as bool? ?? false,
      hasDotProd: map['hasDotProd'] as bool? ?? false,
      socModel: map['socModel'] as String? ?? 'Unknown',
    );
  }

  Map<String, dynamic> toMap() => {
        'isArm64': isArm64,
        'totalRamMb': totalRamMb,
        'cpuCores': cpuCores,
        'hasNeon': hasNeon,
        'hasFp16': hasFp16,
        'hasDotProd': hasDotProd,
        'socModel': socModel,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeviceProfile &&
          other.isArm64 == isArm64 &&
          other.totalRamMb == totalRamMb &&
          other.cpuCores == cpuCores &&
          other.hasNeon == hasNeon &&
          other.hasFp16 == hasFp16 &&
          other.hasDotProd == hasDotProd &&
          other.socModel == socModel);

  @override
  int get hashCode => Object.hash(
        isArm64,
        totalRamMb,
        cpuCores,
        hasNeon,
        hasFp16,
        hasDotProd,
        socModel,
      );

  @override
  String toString() =>
      'DeviceProfile(arm64: $isArm64, ramMb: $totalRamMb, cores: $cpuCores, '
      'neon: $hasNeon, fp16: $hasFp16, dotProd: $hasDotProd, soc: $socModel)';
}
