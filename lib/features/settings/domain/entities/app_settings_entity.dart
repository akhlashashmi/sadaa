import '../../../../core/error/app_failure.dart';
import '../../../../core/result/result.dart';

/// Pure Dart representation of user-configurable Sada preferences.
class AppSettingsEntity {
  final bool deleteAudioAfterTranscribe;
  final String? activeModelId;
  final int? overrideThreads;

  /// 'en_ur' (Auto Urdu/English), 'ur' (Urdu only), or 'en' (English only).
  final String transcriptionLanguage;

  /// Enables beam search (size=3) on small/medium/large models for higher Urdu accuracy.
  final bool highAccuracyDecoding;

  /// 'system', 'light', or 'dark'.
  final String themeMode;

  const AppSettingsEntity({
    this.deleteAudioAfterTranscribe = false,
    this.activeModelId,
    this.overrideThreads,
    this.transcriptionLanguage = 'en_ur',
    this.highAccuracyDecoding = true,
    this.themeMode = 'system',
  });

  AppSettingsEntity copyWith({
    bool? deleteAudioAfterTranscribe,
    String? activeModelId,
    bool clearActiveModelId = false,
    int? overrideThreads,
    bool clearOverrideThreads = false,
    String? transcriptionLanguage,
    bool? highAccuracyDecoding,
    String? themeMode,
  }) {
    return AppSettingsEntity(
      deleteAudioAfterTranscribe:
          deleteAudioAfterTranscribe ?? this.deleteAudioAfterTranscribe,
      activeModelId:
          clearActiveModelId ? null : (activeModelId ?? this.activeModelId),
      overrideThreads:
          clearOverrideThreads ? null : (overrideThreads ?? this.overrideThreads),
      transcriptionLanguage:
          transcriptionLanguage ?? this.transcriptionLanguage,
      highAccuracyDecoding: highAccuracyDecoding ?? this.highAccuracyDecoding,
      themeMode: themeMode ?? this.themeMode,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AppSettingsEntity &&
          other.deleteAudioAfterTranscribe == deleteAudioAfterTranscribe &&
          other.activeModelId == activeModelId &&
          other.overrideThreads == overrideThreads &&
          other.transcriptionLanguage == transcriptionLanguage &&
          other.highAccuracyDecoding == highAccuracyDecoding &&
          other.themeMode == themeMode);

  @override
  int get hashCode => Object.hash(
        deleteAudioAfterTranscribe,
        activeModelId,
        overrideThreads,
        transcriptionLanguage,
        highAccuracyDecoding,
        themeMode,
      );
}

/// Pure Dart repository contract for persisting settings.
abstract interface class SettingsRepository {
  Stream<AppSettingsEntity> watchSettings();
  Future<Result<AppSettingsEntity, AppFailure>> loadSettings();
  Future<Result<void, AppFailure>> setDeleteAudioAfterTranscribe(bool enabled);
  Future<Result<void, AppFailure>> setActiveModelId(String modelId);
  Future<Result<void, AppFailure>> setOverrideThreads(int? threads);
  Future<Result<void, AppFailure>> setTranscriptionLanguage(String language);
  Future<Result<void, AppFailure>> setHighAccuracyDecoding(bool enabled);
  Future<Result<void, AppFailure>> setThemeMode(String mode);
}
