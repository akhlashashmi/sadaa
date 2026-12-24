import 'package:flutter_test/flutter_test.dart';
import 'package:local_echo/features/hardware/domain/entities/device_profile.dart';
import 'package:local_echo/features/hardware/domain/usecases/select_optimal_model_usecase.dart';

void main() {
  const useCase = SelectOptimalModelUseCase();

  group('SelectOptimalModelUseCase (Urdu + English multilingual)', () {
    test('selects tiny-q5_1 for 32-bit devices regardless of RAM', () {
      const profile = DeviceProfile(
        isArm64: false,
        totalRamMb: 6144,
        cpuCores: 8,
        hasNeon: true,
        hasFp16: false,
        hasDotProd: false,
        socModel: 'armv7',
      );

      final rec = useCase.execute(profile);
      expect(rec.tier, HardwareTier.lowEnd);
      expect(rec.recommendedModelId, 'tiny-q5_1');
      expect(rec.recommendedFastEnglishModelId, 'zipformer-small-en-int8');
      expect(rec.recommendedThreads, 4);
    });

    test('selects tiny-q5_1 and moonshine-v2-tiny-en when RAM is 3GB arm64', () {
      const profile = DeviceProfile(
        isArm64: true,
        totalRamMb: 3072,
        cpuCores: 8,
        hasNeon: true,
        hasFp16: false,
        hasDotProd: false,
        socModel: 'snapdragon-680',
      );

      final rec = useCase.execute(profile);
      expect(rec.tier, HardwareTier.lowEnd);
      expect(rec.recommendedModelId, 'tiny-q5_1');
      expect(rec.recommendedFastEnglishModelId, 'moonshine-v2-tiny-en');
      expect(rec.recommendedThreads, 4);
    });

    test('selects tiny-q5_1 when cpuCores <= 4 and clamps threads', () {
      const profile = DeviceProfile(
        isArm64: true,
        totalRamMb: 8192,
        cpuCores: 2,
        hasNeon: true,
        hasFp16: true,
        hasDotProd: true,
        socModel: 'dual-core',
      );

      final rec = useCase.execute(profile);
      expect(rec.tier, HardwareTier.lowEnd);
      expect(rec.recommendedModelId, 'tiny-q5_1');
      expect(rec.recommendedFastEnglishModelId, 'moonshine-v2-tiny-en');
      expect(rec.recommendedThreads, 2);
    });

    test('selects small-q5_1 and moonshine-v2-base-en for 64-bit mid-range devices', () {
      const profile = DeviceProfile(
        isArm64: true,
        totalRamMb: 6144,
        cpuCores: 8,
        hasNeon: true,
        hasFp16: true,
        hasDotProd: false,
        socModel: 'snapdragon-778g',
      );

      final rec = useCase.execute(profile);
      expect(rec.tier, HardwareTier.midRange);
      expect(rec.recommendedModelId, 'small-q5_1');
      expect(rec.recommendedFastEnglishModelId, 'moonshine-v2-base-en');
      expect(rec.recommendedCompactEnglishModelId, 'moonshine-v2-tiny-en');
      expect(rec.recommendedThreads, 4);
    });

    test('selects small-q5_1 when RAM >= 8GB but lacks DotProd', () {
      const profile = DeviceProfile(
        isArm64: true,
        totalRamMb: 12288,
        cpuCores: 8,
        hasNeon: true,
        hasFp16: true,
        hasDotProd: false,
        socModel: 'legacy-octa',
      );

      final rec = useCase.execute(profile);
      expect(rec.tier, HardwareTier.midRange);
      expect(rec.recommendedModelId, 'small-q5_1');
      expect(rec.recommendedFastEnglishModelId, 'moonshine-v2-base-en');
      expect(rec.recommendedThreads, 4);
    });

    test('selects large-v3-turbo-q5_0 and parakeet-tdt-0.6b-v2-int8 for flagship 8GB+ arm64 DotProd octa-core',
        () {
      const profile = DeviceProfile(
        isArm64: true,
        totalRamMb: 12288,
        cpuCores: 8,
        hasNeon: true,
        hasFp16: true,
        hasDotProd: true,
        socModel: 'snapdragon-8-gen-3',
      );

      final rec = useCase.execute(profile);
      expect(rec.tier, HardwareTier.flagship);
      expect(rec.recommendedModelId, 'large-v3-turbo-q5_0');
      expect(rec.recommendedFastEnglishModelId, 'parakeet-tdt-0.6b-v2-int8');
      expect(rec.recommendedCompactEnglishModelId, 'moonshine-v2-base-en');
      expect(rec.recommendedThreads, 4);
    });

    test('flags models above device tier accurately', () {
      expect(
        useCase.isAboveHardwareTier(
          deviceTier: HardwareTier.lowEnd,
          modelTier: HardwareTier.midRange,
        ),
        isTrue,
      );
      expect(
        useCase.isAboveHardwareTier(
          deviceTier: HardwareTier.midRange,
          modelTier: HardwareTier.flagship,
        ),
        isTrue,
      );
      expect(
        useCase.isAboveHardwareTier(
          deviceTier: HardwareTier.flagship,
          modelTier: HardwareTier.midRange,
        ),
        isFalse,
      );
      expect(
        useCase.isAboveHardwareTier(
          deviceTier: HardwareTier.midRange,
          modelTier: HardwareTier.midRange,
        ),
        isFalse,
      );
    });

    test('selects large-v3-turbo-q5_0 for x86_64 desktop with AVX2 and >=12GB RAM',
        () {
      const profile = DeviceProfile(
        isArm64: false,
        isDesktop: true,
        hasAvx2: true,
        arch: 'x86_64',
        osName: 'windows',
        totalRamMb: 16384,
        cpuCores: 12,
        hasNeon: false,
        hasFp16: false,
        hasDotProd: false,
        socModel: 'AMD Ryzen 5 5600',
      );

      final rec = useCase.execute(profile);
      expect(rec.tier, HardwareTier.flagship);
      expect(rec.recommendedModelId, 'large-v3-turbo-q5_0');
      expect(rec.recommendedFastEnglishModelId, 'parakeet-tdt-0.6b-v2-int8');
      expect(rec.recommendedThreads, 6);
    });

    test('selects small-q5_1 for 8GB quad-core Linux desktop', () {
      const profile = DeviceProfile(
        isArm64: false,
        isDesktop: true,
        hasAvx2: true,
        arch: 'x86_64',
        osName: 'linux',
        totalRamMb: 8192,
        cpuCores: 4,
        hasNeon: false,
        hasFp16: false,
        hasDotProd: false,
        socModel: 'Intel Core i5-8250U',
      );

      final rec = useCase.execute(profile);
      expect(rec.tier, HardwareTier.midRange);
      expect(rec.recommendedModelId, 'small-q5_1');
      expect(rec.recommendedFastEnglishModelId, 'moonshine-v2-base-en');
    });
  });
}
