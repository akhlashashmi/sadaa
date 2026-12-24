import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/platform/platform_capabilities.dart';
import '../../../../core/result/result.dart';
import '../../../hardware/presentation/providers/hardware_provider.dart';
import '../../../models/presentation/providers/model_manager_provider.dart';
import '../../../recordings/domain/entities/recording.dart';
import '../../../recordings/domain/entities/recording_state.dart';
import '../../../recordings/domain/usecases/export_backup_usecase.dart';
import '../../../recordings/presentation/providers/recordings_provider.dart';
import '../../domain/entities/app_settings_entity.dart';

part 'settings_provider.g.dart';

enum BackupBusyState { idle, exporting, importing }

/// Abstract DI anchor overridden in `main.dart` so presentation never imports `data/`.
@Riverpod(keepAlive: true)
SettingsRepository settingsRepository(Ref ref) {
  throw UnimplementedError(
    'settingsRepositoryProvider must be overridden in main()',
  );
}

@riverpod
Stream<AppSettingsEntity> appSettings(Ref ref) {
  return ref.watch(settingsRepositoryProvider).watchSettings();
}

@riverpod
class SettingsController extends _$SettingsController {
  @override
  bool build() => false; // true while exporting or importing ZIP backup

  Future<void> setDeleteAudioAfterTranscribe(bool enabled) async {
    await ref
        .read(settingsRepositoryProvider)
        .setDeleteAudioAfterTranscribe(enabled);
    await ref
        .read(nativeBridgeProvider)
        .syncNativeConfig(deleteAudioAfterTranscribe: enabled);
  }

  Future<void> setOverrideThreads(int? threads) async {
    await ref.read(settingsRepositoryProvider).setOverrideThreads(threads);
    final rec = await ref.read(optimalModelRecommendationProvider.future);
    await ref
        .read(nativeBridgeProvider)
        .syncNativeConfig(threads: threads ?? rec.recommendedThreads);
  }

  Future<void> setTranscriptionLanguage(String language) async {
    await ref
        .read(settingsRepositoryProvider)
        .setTranscriptionLanguage(language);
    await ref.read(nativeBridgeProvider).syncNativeConfig(language: language);
  }

  Future<void> setHighAccuracyDecoding(bool enabled) async {
    await ref
        .read(settingsRepositoryProvider)
        .setHighAccuracyDecoding(enabled);
    await ref
        .read(nativeBridgeProvider)
        .syncNativeConfig(highAccuracy: enabled);
  }

  Future<void> setThemeMode(String mode) async {
    await ref.read(settingsRepositoryProvider).setThemeMode(mode);
  }

  /// Generates a streaming `.zip` backup (with optional audio recordings and
  /// downloaded model weights) inside a background isolate.
  Future<String?> exportBackupZip({
    bool includeAudio = false,
    bool includeModels = false,
  }) async {
    if (state) return null;
    state = true;
    try {
      final repo = ref.read(recordingRepositoryProvider);
      final recordingsResult = await repo.getAllRecordings();
      if (recordingsResult is Failure) {
        return recordingsResult.errorOrNull?.message ??
            'Failed to read recordings for backup.';
      }

      final recordings = recordingsResult.valueOrNull ?? const [];

      final modelBundles = <Map<String, dynamic>>[];
      if (includeModels) {
        final modelsResult = await ref.read(modelRepositoryProvider).getModels();
        final models = modelsResult.valueOrNull ?? const [];
        for (final m in models) {
          if (!m.isDownloaded || m.localPath == null) continue;
          modelBundles.add({
            'id': m.id,
            'fileName': m.fileName,
            'localPath': m.localPath!,
            'isMultiFile': m.isMultiFile,
            'relativeFiles': m.effectiveFiles
                .map((f) => f.fileName)
                .toList(growable: false),
          });
        }
      }

      if (recordings.isEmpty && modelBundles.isEmpty) {
        return includeModels
            ? 'No transcripts or downloaded models to export.'
            : 'No recordings available to export yet.';
      }

      final serialized = recordings
          .map(
            (r) => <String, dynamic>{
              'id': r.id,
              'audioPath': r.audioPath,
              'durationMs': r.durationMs,
              'fileSizeBytes': r.fileSizeBytes,
              'createdAt': r.createdAt.toIso8601String(),
              'updatedAt': r.updatedAt.toIso8601String(),
              'state': r.state.name,
              'modelId': r.modelId,
              'transcriptText': r.transcriptText,
              'primaryTag': r.primaryTag,
              'tags': r.tags,
              'isPinned': r.isPinned,
              'markdown': r.toMarkdown(),
            },
          )
          .toList(growable: false);

      final tempDir = await getTemporaryDirectory();
      final backupDir = Directory(
        p.join(tempDir.path, AppConstants.backupsSubdirectory),
      );
      await backupDir.create(recursive: true);

      final stamp = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final zipPath = p.join(backupDir.path, 'sadaa_backup_$stamp.zip');

      final summary = await Isolate.run(
        () => ExportBackupUseCase.encodeBackupZipToFile(
          outputZipPath: zipPath,
          serializedRecordings: serialized,
          modelBundles: modelBundles,
          includeAudio: includeAudio,
        ),
      );

      final parts = <String>[];
      if (summary.recordingCount > 0) {
        parts.add('${summary.recordingCount} transcript(s)');
      }
      if (summary.audioCount > 0) {
        parts.add('${summary.audioCount} audio file(s)');
      }
      if (summary.modelCount > 0) {
        parts.add('${summary.modelCount} model(s)');
      }

      if (PlatformCapabilities.supportsNativeSaveDialog) {
        final saveRes = await ref.read(nativeBridgeProvider).saveBackupZip(
              sourcePath: summary.zipPath,
              suggestedName: 'sadaa_backup_$stamp.zip',
            );
        return switch (saveRes) {
          Success(:final value) => value == null
              ? null
              : 'Saved backup (${parts.join(', ')}) to $value',
          Failure(:final error) => error.message,
        };
      }

      await Share.shareXFiles(
        [XFile(summary.zipPath, mimeType: 'application/zip')],
        subject: 'Sadaa Offline Backup ($stamp)',
        text: 'Exported ${parts.join(', ')}.',
      );
      return null;
    } catch (e) {
      return 'Backup export failed: $e';
    } finally {
      state = false;
    }
  }

  /// Opens the native document picker, restores transcripts (idempotent upsert +
  /// FTS5 re-index), extracts bundled audio files into `recordings/` with path
  /// remapping, extracts bundled model weights offline, and auto-resumes pending jobs.
  Future<({bool isError, String message})?> importBackupZip() async {
    if (state) return null;
    state = true;
    String? tempZipPath;
    try {
      final pickResult = await ref.read(nativeBridgeProvider).pickBackupZip();
      if (pickResult is Failure) {
        return (
          isError: true,
          message: pickResult.errorOrNull?.message ?? 'Could not open backup.',
        );
      }
      tempZipPath = pickResult.valueOrNull;
      if (tempZipPath == null || tempZipPath.isEmpty) {
        return null; // User cancelled picker
      }

      final supportDir = await getApplicationSupportDirectory();
      final modelsDir = p.join(supportDir.path, AppConstants.modelsSubdirectory);
      final recordingsDir =
          p.join(supportDir.path, AppConstants.recordingsSubdirectory);
      final zipPathForIsolate = tempZipPath;

      final summary = await Isolate.run(
        () => ExportBackupUseCase.importBackupZipFromFile(
          zipPath: zipPathForIsolate,
          modelsTargetDir: modelsDir,
          audioTargetDir: recordingsDir,
        ),
      );

      var importedCount = 0;
      if (summary.recordings.isNotEmpty) {
        final entities = <Recording>[];
        for (final raw in summary.recordings) {
          final id = raw['id'] as String?;
          if (id == null || id.trim().isEmpty) continue;
          final createdAt = DateTime.tryParse(raw['createdAt'] as String? ?? '') ??
              DateTime.now();
          final updatedAt = DateTime.tryParse(raw['updatedAt'] as String? ?? '') ??
              createdAt;
          final rawTags = raw['tags'];
          final tags = rawTags is List
              ? rawTags.whereType<String>().toList(growable: false)
              : const <String>[];

          // Remap audio path to the extracted file on this device/package ID.
          final archiveAudioKey = raw['audioArchivePath'] as String?;
          final rawAudioPath = raw['audioPath'] as String? ?? '';
          var resolvedAudioPath = rawAudioPath;
          if (archiveAudioKey != null &&
              summary.audioPathsByArchivePath.containsKey(archiveAudioKey)) {
            resolvedAudioPath = summary.audioPathsByArchivePath[archiveAudioKey]!;
          } else if (rawAudioPath.isNotEmpty && !File(rawAudioPath).existsSync()) {
            final localFallback = p.join(recordingsDir, p.basename(rawAudioPath));
            if (File(localFallback).existsSync()) {
              resolvedAudioPath = localFallback;
            }
          }

          final rawState =
              RecordingState.fromString(raw['state'] as String? ?? 'completed');
          final safeState =
              rawState == RecordingState.transcribing ? RecordingState.queued : rawState;

          entities.add(
            Recording(
              id: id,
              audioPath: resolvedAudioPath,
              durationMs: (raw['durationMs'] as num?)?.toInt() ?? 0,
              fileSizeBytes: (raw['fileSizeBytes'] as num?)?.toInt() ?? 0,
              createdAt: createdAt,
              updatedAt: updatedAt,
              state: safeState,
              modelId: raw['modelId'] as String?,
              transcriptText: raw['transcriptText'] as String?,
              primaryTag: raw['primaryTag'] as String?,
              tags: tags,
              isPinned: raw['isPinned'] as bool? ?? false,
            ),
          );
        }

        if (entities.isNotEmpty) {
          final saveResult = await ref
              .read(recordingRepositoryProvider)
              .upsertRecordingsBatch(entities);
          if (saveResult is Failure) {
            return (
              isError: true,
              message: saveResult.errorOrNull?.message ??
                  'Failed saving imported transcripts.',
            );
          }
          importedCount = entities.length;
        }
      }

      var restoredModels = 0;
      if (summary.extractedModelFiles > 0) {
        final modelRepo = ref.read(modelRepositoryProvider);
        await modelRepo.ensureCatalogSeeded();
        restoredModels = summary.modelIds.isNotEmpty
            ? summary.modelIds.length
            : 1;
        final active = (await modelRepo.getActiveModel()).valueOrNull;
        if (active?.localPath != null) {
          await ref.read(nativeBridgeProvider).syncNativeConfig(
                modelPath: active!.localPath,
                engineType: active.engine.nativeKey,
              );
        }
      }

      ref.invalidate(recordingsStreamProvider);
      ref.invalidate(recordingsTotalCountProvider);

      // Re-enqueue any imported queued recordings that have valid local audio.
      await ref
          .read(captureControllerProvider.notifier)
          .reconcileAndKickPending();

      final parts = <String>[];
      if (importedCount > 0) {
        parts.add('$importedCount transcript${importedCount == 1 ? '' : 's'}');
      }
      if (summary.extractedAudioFiles > 0) {
        parts.add(
          '${summary.extractedAudioFiles} audio file${summary.extractedAudioFiles == 1 ? '' : 's'}',
        );
      }
      if (restoredModels > 0) {
        parts.add('$restoredModels model${restoredModels == 1 ? '' : 's'}');
      }
      return (
        isError: false,
        message: 'Imported ${parts.join(', ')}.',
      );
    } on FormatException catch (e) {
      return (isError: true, message: e.message);
    } catch (e) {
      return (isError: true, message: 'Backup import failed: $e');
    } finally {
      if (tempZipPath != null) {
        try {
          final f = File(tempZipPath);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      state = false;
    }
  }
}
