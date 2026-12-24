import '../entities/device_profile.dart';

enum HardwareTier {
  lowEnd,
  midRange,
  flagship;

  String get displayLabel => switch (this) {
        HardwareTier.lowEnd => 'Tier 1 · Entry Hardware',
        HardwareTier.midRange => 'Tier 2 · Mid-Range',
        HardwareTier.flagship => 'Tier 3 · Flagship',
      };

  int get rank => switch (this) {
        HardwareTier.lowEnd => 1,
        HardwareTier.midRange => 2,
        HardwareTier.flagship => 3,
      };
}

class OptimalModelRecommendation {
  final HardwareTier tier;

  /// Top recommended model for Urdu + English (multilingual Whisper.cpp).
  final String recommendedModelId;

  /// Top recommended fast English model (Moonshine v2 / Zipformer / Parakeet TDT).
  final String recommendedFastEnglishModelId;

  /// Smallest instant-speed English model recommended when storage/RAM are tight.
  final String recommendedCompactEnglishModelId;

  final int recommendedThreads;
  final String rationale;
  final String fastEnglishRationale;

  const OptimalModelRecommendation({
    required this.tier,
    required this.recommendedModelId,
    required this.recommendedThreads,
    required this.rationale,
    this.recommendedFastEnglishModelId = 'moonshine-v2-tiny-en',
    this.recommendedCompactEnglishModelId = 'zipformer-small-en-int8',
    this.fastEnglishRationale =
        'Ultra-fast quantized Moonshine v2 for responsive English capture.',
  });

  /// Convenience set of all recommended model IDs for this device.
  Set<String> get allRecommendedIds => {
        recommendedModelId,
        recommendedFastEnglishModelId,
        recommendedCompactEnglishModelId,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OptimalModelRecommendation &&
          other.tier == tier &&
          other.recommendedModelId == recommendedModelId &&
          other.recommendedFastEnglishModelId ==
              recommendedFastEnglishModelId &&
          other.recommendedCompactEnglishModelId ==
              recommendedCompactEnglishModelId &&
          other.recommendedThreads == recommendedThreads &&
          other.rationale == rationale &&
          other.fastEnglishRationale == fastEnglishRationale);

  @override
  int get hashCode => Object.hash(
        tier,
        recommendedModelId,
        recommendedFastEnglishModelId,
        recommendedCompactEnglishModelId,
        recommendedThreads,
        rationale,
        fastEnglishRationale,
      );
}

/// Deterministic hardware-to-model selector covering both multilingual
/// Urdu + English (Whisper.cpp) and high-speed English (Moonshine / Zipformer / Parakeet TDT).
class SelectOptimalModelUseCase {
  const SelectOptimalModelUseCase();

  OptimalModelRecommendation execute(DeviceProfile profile) {
    if (profile.isDesktop) {
      final desktopThreads = (profile.cpuCores ~/ 2).clamp(2, 8);
      if (profile.totalRamMb >= 12288 &&
          (profile.hasAvx2 || profile.isArm64) &&
          profile.cpuCores >= 6) {
        return OptimalModelRecommendation(
          tier: HardwareTier.flagship,
          recommendedModelId: 'large-v3-turbo-q5_0',
          recommendedFastEnglishModelId: 'parakeet-tdt-0.6b-v2-int8',
          recommendedCompactEnglishModelId: 'moonshine-v2-base-en',
          recommendedThreads: desktopThreads.clamp(4, 8),
          rationale:
              'Desktop-grade Urdu + English precision powered by ${profile.totalRamMb ~/ 1024} GB RAM and ${profile.hasAvx2 ? 'AVX2' : 'ARM64'}.',
          fastEnglishRationale:
              'NVIDIA Parakeet TDT 0.6B delivers top punctuated English accuracy on desktop CPUs.',
        );
      }
      if (profile.totalRamMb >= 6144 && profile.cpuCores >= 4) {
        return OptimalModelRecommendation(
          tier: HardwareTier.midRange,
          recommendedModelId: 'small-q5_1',
          recommendedFastEnglishModelId: 'moonshine-v2-base-en',
          recommendedCompactEnglishModelId: 'moonshine-v2-tiny-en',
          recommendedThreads: desktopThreads.clamp(2, 6),
          rationale:
              'Balanced desktop Urdu + English model suited for ${profile.totalRamMb ~/ 1024} GB RAM.',
          fastEnglishRationale:
              'Moonshine v2 Base runs significantly faster than Whisper for English dictation.',
        );
      }
      return OptimalModelRecommendation(
        tier: HardwareTier.lowEnd,
        recommendedModelId: 'tiny-q5_1',
        recommendedFastEnglishModelId: 'moonshine-v2-tiny-en',
        recommendedCompactEnglishModelId: 'zipformer-small-en-int8',
        recommendedThreads: profile.cpuCores.clamp(1, 4),
        rationale:
            'Lightweight multilingual Urdu + English model for modest desktop hardware.',
        fastEnglishRationale:
            'Compact 42 MB Moonshine v2 model for instant offline English dictation.',
      );
    }

    if (!profile.isArm64 || profile.totalRamMb < 4096 || profile.cpuCores <= 4) {
      final compactFirst = !profile.isArm64 || profile.totalRamMb < 2560;
      return OptimalModelRecommendation(
        tier: HardwareTier.lowEnd,
        recommendedModelId: 'tiny-q5_1',
        recommendedFastEnglishModelId: compactFirst
            ? 'zipformer-small-en-int8'
            : 'moonshine-v2-tiny-en',
        recommendedCompactEnglishModelId: 'zipformer-small-en-int8',
        recommendedThreads: profile.cpuCores.clamp(1, 4),
        rationale:
            'Lightweight multilingual Urdu + English model for entry devices.',
        fastEnglishRationale: compactFirst
            ? 'Smallest 26 MB Zipformer model tailored for tight RAM or 32-bit CPUs.'
            : '42 MB Moonshine v2 quantized ORT — up to 5× faster than Whisper.',
      );
    }

    if (profile.totalRamMb >= 8192 &&
        profile.hasDotProd &&
        profile.cpuCores >= 8) {
      return const OptimalModelRecommendation(
        tier: HardwareTier.flagship,
        recommendedModelId: 'large-v3-turbo-q5_0',
        recommendedFastEnglishModelId: 'parakeet-tdt-0.6b-v2-int8',
        recommendedCompactEnglishModelId: 'moonshine-v2-base-en',
        recommendedThreads: 4,
        rationale:
            'Flagship Urdu + English accuracy enabled by 8GB+ RAM and DotProd.',
        fastEnglishRationale:
            'NVIDIA Parakeet TDT 0.6B delivers top punctuated English accuracy on flagship CPUs.',
      );
    }

    return OptimalModelRecommendation(
      tier: HardwareTier.midRange,
      recommendedModelId: 'small-q5_1',
      recommendedFastEnglishModelId: 'moonshine-v2-base-en',
      recommendedCompactEnglishModelId: 'moonshine-v2-tiny-en',
      recommendedThreads: (profile.cpuCores - 2).clamp(2, 4),
      rationale:
          'High-accuracy Urdu + English balance for 64-bit mid-range devices.',
      fastEnglishRationale:
          'Moonshine v2 Base (135 MB) gives crisp, fast English on mid-range hardware.',
    );
  }

  bool isAboveHardwareTier({
    required HardwareTier deviceTier,
    required HardwareTier modelTier,
  }) =>
      modelTier.rank > deviceTier.rank;
}
