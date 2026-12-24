/// Immutable representation of the device hardware capability profile.
class DeviceProfile {
  final bool isArm64;
  final int totalRamMb;
  final int cpuCores;
  final bool hasNeon;
  final bool hasFp16;
  final bool hasDotProd;
  final String socModel;

  // Optional desktop/cross-platform fields (defaults keep Android callers 100% compatible).
  final bool isDesktop;
  final bool hasAvx2;
  final String arch;
  final String osName;

  const DeviceProfile({
    required this.isArm64,
    required this.totalRamMb,
    required this.cpuCores,
    required this.hasNeon,
    required this.hasFp16,
    required this.hasDotProd,
    required this.socModel,
    this.isDesktop = false,
    this.hasAvx2 = false,
    this.arch = 'arm64',
    this.osName = 'android',
  });

  factory DeviceProfile.fromMap(Map<String, dynamic> map) {
    final isArm64 = map['isArm64'] as bool? ?? false;
    return DeviceProfile(
      isArm64: isArm64,
      totalRamMb: (map['totalRamMb'] as num?)?.toInt() ?? 0,
      cpuCores: (map['cpuCores'] as num?)?.toInt() ?? 1,
      hasNeon: map['hasNeon'] as bool? ?? false,
      hasFp16: map['hasFp16'] as bool? ?? false,
      hasDotProd: map['hasDotProd'] as bool? ?? false,
      socModel: map['socModel'] as String? ?? 'Unknown',
      isDesktop: map['isDesktop'] as bool? ?? false,
      hasAvx2: map['hasAvx2'] as bool? ?? false,
      arch: map['arch'] as String? ?? (isArm64 ? 'arm64' : 'x86'),
      osName: map['osName'] as String? ?? 'android',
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
        'isDesktop': isDesktop,
        'hasAvx2': hasAvx2,
        'arch': arch,
        'osName': osName,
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
          other.socModel == socModel &&
          other.isDesktop == isDesktop &&
          other.hasAvx2 == hasAvx2 &&
          other.arch == arch &&
          other.osName == osName);

  @override
  int get hashCode => Object.hash(
        isArm64,
        totalRamMb,
        cpuCores,
        hasNeon,
        hasFp16,
        hasDotProd,
        socModel,
        isDesktop,
        hasAvx2,
        arch,
        osName,
      );

  @override
  String toString() =>
      'DeviceProfile(os: $osName, arch: $arch, desktop: $isDesktop, arm64: $isArm64, '
      'ramMb: $totalRamMb, cores: $cpuCores, avx2: $hasAvx2, neon: $hasNeon, '
      'fp16: $hasFp16, dotProd: $hasDotProd, soc: $socModel)';
}
