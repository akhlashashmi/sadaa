import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/platform/native_bridge.dart';
import 'features/hardware/domain/usecases/select_optimal_model_usecase.dart';
import 'features/models/data/repositories/model_repository_impl.dart';
import 'features/models/data/services/resumable_downloader.dart';
import 'features/models/presentation/providers/model_manager_provider.dart';
import 'features/recordings/data/database/app_database.dart';
import 'features/recordings/data/repositories/recording_repository_impl.dart';
import 'features/recordings/presentation/providers/recordings_provider.dart';
import 'features/settings/data/repositories/settings_repository_impl.dart';
import 'features/settings/presentation/providers/settings_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Verify database integrity (and self-heal any legacy corrupt file) before opening streams.
  AppDatabase database;
  try {
    database = await AppDatabase.openHealthy();
  } catch (e, st) {
    debugPrint('LocalEcho openHealthy fallback: $e\n$st');
    database = AppDatabase();
  }

  final dao = database.recordingsDao;
  final recordingRepository = RecordingRepositoryImpl(dao);
  final modelRepository = ModelRepositoryImpl(
    dao: dao,
    downloader: ResumableDownloader(),
  );
  final settingsRepository = SettingsRepositoryImpl(dao);

  runApp(
    ProviderScope(
      // Disable Riverpod 3 infinite error auto-retry so errors surface cleanly
      // instead of leaving views stuck on loading skeleton cards.
      retry: (retryCount, error) => null,
      overrides: [
        recordingRepositoryProvider.overrideWithValue(recordingRepository),
        modelRepositoryProvider.overrideWithValue(modelRepository),
        settingsRepositoryProvider.overrideWithValue(settingsRepository),
      ],
      child: const LocalEchoApp(),
    ),
  );

  // Seed catalog, reconcile interrupted rows, and sync active model config asynchronously.
  unawaited(
    _bootstrapBackground(
      modelRepository: modelRepository,
      recordingRepository: recordingRepository,
      settingsRepository: settingsRepository,
    ),
  );
}

Future<void> _bootstrapBackground({
  required ModelRepositoryImpl modelRepository,
  required RecordingRepositoryImpl recordingRepository,
  required SettingsRepositoryImpl settingsRepository,
}) async {
  try {
    await modelRepository.ensureCatalogSeeded();
  } catch (e, st) {
    debugPrint('LocalEcho ensureCatalogSeeded failed: $e\n$st');
  }

  try {
    await recordingRepository.reconcileStuckRecordings();
  } catch (e, st) {
    debugPrint('LocalEcho reconcileStuckRecordings failed: $e\n$st');
  }

  try {
    await _syncNativeEnvironment(
      modelRepository: modelRepository,
      settingsRepository: settingsRepository,
    );
  } catch (e, st) {
    debugPrint('LocalEcho _syncNativeEnvironment failed: $e\n$st');
  }
}

Future<void> _syncNativeEnvironment({
  required ModelRepositoryImpl modelRepository,
  required SettingsRepositoryImpl settingsRepository,
}) async {
  final bridge = NativeBridge();
  final activeModel = (await modelRepository.getActiveModel()).valueOrNull;
  final settings = (await settingsRepository.loadSettings()).valueOrNull;
  final profileResult = await bridge.getDeviceProfile();
  final recommendedThreads = profileResult.fold(
    onSuccess: (profile) =>
        const SelectOptimalModelUseCase().execute(profile).recommendedThreads,
    onFailure: (_) => 4,
  );
  final threads = settings?.overrideThreads ?? recommendedThreads;

  await bridge.syncNativeConfig(
    modelPath: activeModel?.localPath,
    engineType: activeModel?.engine.nativeKey,
    threads: threads,
    deleteAudioAfterTranscribe: settings?.deleteAudioAfterTranscribe ?? false,
    language: settings?.transcriptionLanguage ?? 'en_ur',
    highAccuracy: settings?.highAccuracyDecoding ?? true,
  );

  if (activeModel?.localPath != null) {
    await bridge.enqueueTranscription(
      modelPath: activeModel!.localPath!,
      engineType: activeModel.engine.nativeKey,
      threads: threads,
    );
  }
}
