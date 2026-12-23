import '../../../../core/constants/app_constants.dart';
import '../../../../core/error/app_failure.dart';
import '../../../../core/result/result.dart';
import '../../../recordings/data/database/app_database.dart';
import '../../../recordings/data/database/recordings_dao.dart';
import '../../domain/entities/app_settings_entity.dart';

class SettingsRepositoryImpl implements SettingsRepository {
  final RecordingsDao _dao;

  const SettingsRepositoryImpl(this._dao);

  AppSettingsEntity _mapRows(List<AppSettingRow> rows) {
    final map = <String, String>{for (final r in rows) r.key: r.value};
    return AppSettingsEntity(
      deleteAudioAfterTranscribe:
          map[AppConstants.settingDeleteAudioAfterTranscribe] == 'true',
      activeModelId: map[AppConstants.settingActiveModelId],
      overrideThreads:
          int.tryParse(map[AppConstants.settingOverrideThreads] ?? ''),
      transcriptionLanguage:
          map[AppConstants.settingTranscriptionLanguage] ??
              AppConstants.langAutoEnUr,
      highAccuracyDecoding:
          map[AppConstants.settingHighAccuracyDecoding] != 'false',
      themeMode: map[AppConstants.settingThemeMode] ?? 'system',
    );
  }

  @override
  Stream<AppSettingsEntity> watchSettings() {
    return _dao.watchAllSettings().map(_mapRows);
  }

  @override
  Future<Result<AppSettingsEntity, AppFailure>> loadSettings() async {
    try {
      final rows = await _dao.getAllSettings();
      return Success(_mapRows(rows));
    } catch (e) {
      return Failure(StorageFailure('Failed to load settings.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> setDeleteAudioAfterTranscribe(
    bool enabled,
  ) async {
    try {
      await _dao.setSetting(
        AppConstants.settingDeleteAudioAfterTranscribe,
        enabled ? 'true' : 'false',
      );
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to save auto-delete setting.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> setActiveModelId(String modelId) async {
    try {
      await _dao.setSetting(AppConstants.settingActiveModelId, modelId);
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to save active model setting.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> setOverrideThreads(int? threads) async {
    try {
      if (threads == null) {
        await _dao.deleteSetting(AppConstants.settingOverrideThreads);
      } else {
        await _dao.setSetting(
          AppConstants.settingOverrideThreads,
          threads.clamp(1, 8).toString(),
        );
      }
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to save thread count setting.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> setTranscriptionLanguage(
    String language,
  ) async {
    try {
      await _dao.setSetting(
        AppConstants.settingTranscriptionLanguage,
        language,
      );
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to save language setting.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> setHighAccuracyDecoding(
    bool enabled,
  ) async {
    try {
      await _dao.setSetting(
        AppConstants.settingHighAccuracyDecoding,
        enabled ? 'true' : 'false',
      );
      return const Success(null);
    } catch (e) {
      return Failure(
        StorageFailure('Failed to save high-accuracy setting.', e),
      );
    }
  }

  @override
  Future<Result<void, AppFailure>> setThemeMode(String mode) async {
    try {
      await _dao.setSetting(AppConstants.settingThemeMode, mode);
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to save theme mode.', e));
    }
  }
}
