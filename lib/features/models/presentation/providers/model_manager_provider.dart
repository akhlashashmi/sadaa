import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/result/result.dart';
import '../../../hardware/presentation/providers/hardware_provider.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../domain/entities/whisper_model.dart';
import '../../domain/repositories/model_repository.dart';

part 'model_manager_provider.g.dart';

/// Abstract DI anchor overridden in `main.dart` so presentation never imports `data/`.
@Riverpod(keepAlive: true)
ModelRepository modelRepository(Ref ref) {
  throw UnimplementedError('modelRepositoryProvider must be overridden in main()');
}

@riverpod
Stream<List<WhisperModel>> modelsStream(Ref ref) {
  return ref.watch(modelRepositoryProvider).watchModels();
}

@riverpod
WhisperModel? activeModel(Ref ref) {
  final models = ref.watch(modelsStreamProvider).value;
  if (models == null) return null;
  for (final model in models) {
    if (model.isActive && model.isDownloaded) return model;
  }
  return null;
}

class ModelManagerState {
  final Map<String, ModelDownloadProgress> progressByModelId;
  final String? lastError;

  const ModelManagerState({
    this.progressByModelId = const {},
    this.lastError,
  });

  ModelManagerState copyWith({
    Map<String, ModelDownloadProgress>? progressByModelId,
    String? lastError,
    bool clearError = false,
  }) {
    return ModelManagerState(
      progressByModelId: progressByModelId ?? this.progressByModelId,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

@Riverpod(keepAlive: true)
class ModelManagerController extends _$ModelManagerController {
  final Map<String, StreamSubscription<dynamic>> _subscriptions = {};

  @override
  ModelManagerState build() {
    ref.onDispose(() {
      for (final sub in _subscriptions.values) {
        sub.cancel();
      }
      _subscriptions.clear();
    });
    unawaited(_hydratePartialDownloads());
    return const ModelManagerState();
  }

  Future<void> _hydratePartialDownloads() async {
    final repo = ref.read(modelRepositoryProvider);
    final modelsResult = await repo.getModels();
    final models = modelsResult.valueOrNull;
    if (models == null) return;

    final hydrated = <String, ModelDownloadProgress>{};
    for (final model in models) {
      if (model.isDownloaded) continue;
      final partialBytes = await repo.getPartialDownloadedBytes(model.id);
      if (partialBytes > 0) {
        hydrated[model.id] = ModelDownloadProgress(
          modelId: model.id,
          phase: ModelDownloadPhase.paused,
          receivedBytes: partialBytes,
          totalBytes: model.sizeBytes,
        );
      }
    }

    if (hydrated.isNotEmpty) {
      state = state.copyWith(
        progressByModelId: {
          ...hydrated,
          ...state.progressByModelId,
        },
      );
    }
  }

  String _sanitizeErrorMessage(String raw) {
    if (raw.contains('SqliteException') || raw.contains('Causing statement')) {
      return 'Local database could not complete that update. Please restart the app and retry.';
    }
    if (raw.contains('SocketException') || raw.contains('Failed host lookup')) {
      return 'No internet connection. Connect to Wi-Fi or mobile data and resume.';
    }
    return raw;
  }

  Future<void> startOrResumeDownload(String modelId) async {
    final repo = ref.read(modelRepositoryProvider);
    await _subscriptions[modelId]?.cancel();

    state = state.copyWith(clearError: true);

    final sub = repo.downloadModel(modelId).listen(
      (result) async {
        switch (result) {
          case Success(:final value):
            final updated = Map<String, ModelDownloadProgress>.from(
              state.progressByModelId,
            )..[modelId] = value;
            state = state.copyWith(progressByModelId: updated);

            if (value.phase == ModelDownloadPhase.completed) {
              await _syncActiveModelToNative();
            }
          case Failure(:final error):
            final friendly = _sanitizeErrorMessage(error.message);
            final updated = Map<String, ModelDownloadProgress>.from(
              state.progressByModelId,
            )..[modelId] = ModelDownloadProgress(
                modelId: modelId,
                phase: ModelDownloadPhase.failed,
                errorMessage: friendly,
              );
            state = state.copyWith(
              progressByModelId: updated,
              lastError: friendly,
            );
        }
      },
      onError: (Object error) {
        final friendly = _sanitizeErrorMessage(error.toString());
        final updated = Map<String, ModelDownloadProgress>.from(
          state.progressByModelId,
        )..[modelId] = ModelDownloadProgress(
            modelId: modelId,
            phase: ModelDownloadPhase.failed,
            errorMessage: friendly,
          );
        state = state.copyWith(
          progressByModelId: updated,
          lastError: friendly,
        );
      },
    );

    _subscriptions[modelId] = sub;
  }

  void pauseDownload(String modelId) {
    ref.read(modelRepositoryProvider).pauseDownload(modelId);
  }

  Future<String?> activateModel(String modelId) async {
    final repo = ref.read(modelRepositoryProvider);
    final result = await repo.setActiveModel(modelId);
    return switch (result) {
      Success() => () {
          unawaited(_syncActiveModelToNative());
          return null;
        }(),
      Failure(:final error) => () {
          final friendly = _sanitizeErrorMessage(error.message);
          state = state.copyWith(lastError: friendly);
          return friendly;
        }(),
    };
  }

  Future<String?> deleteModel(String modelId) async {
    await _subscriptions.remove(modelId)?.cancel();
    final repo = ref.read(modelRepositoryProvider);
    final result = await repo.deleteModel(modelId);
    final updated = Map<String, ModelDownloadProgress>.from(
      state.progressByModelId,
    )..remove(modelId);
    state = state.copyWith(progressByModelId: updated, clearError: true);
    return switch (result) {
      Success() => null,
      Failure(:final error) => () {
          final friendly = _sanitizeErrorMessage(error.message);
          state = state.copyWith(lastError: friendly);
          return friendly;
        }(),
    };
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  Future<void> _syncActiveModelToNative() async {
    final repo = ref.read(modelRepositoryProvider);
    final activeResult = await repo.getActiveModel();
    final active = activeResult.valueOrNull;
    if (active == null || active.localPath == null) return;

    final rec = await ref.read(optimalModelRecommendationProvider.future);
    final settings = await ref.read(settingsRepositoryProvider).loadSettings();
    final threads = settings.valueOrNull?.overrideThreads ?? rec.recommendedThreads;

    final bridge = ref.read(nativeBridgeProvider);
    await bridge.syncNativeConfig(
      modelPath: active.localPath,
      engineType: active.engine.nativeKey,
      threads: threads,
    );
    await bridge.enqueueTranscription(
      modelPath: active.localPath!,
      engineType: active.engine.nativeKey,
      threads: threads,
    );
  }
}
