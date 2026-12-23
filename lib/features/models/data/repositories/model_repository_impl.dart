import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/error/app_failure.dart';
import '../../../../core/result/result.dart';
import '../../../recordings/data/database/app_database.dart';
import '../../../recordings/data/database/recordings_dao.dart';
import '../../domain/entities/whisper_model.dart';
import '../../domain/repositories/model_repository.dart';
import '../services/resumable_downloader.dart';

class ModelRepositoryImpl implements ModelRepository {
  final RecordingsDao _dao;
  final ResumableDownloader _downloader;
  final Future<Directory> Function()? _baseDirProvider;

  ModelRepositoryImpl({
    required RecordingsDao dao,
    required ResumableDownloader downloader,
    Future<Directory> Function()? baseDirProvider,
  })  : _dao = dao,
        _downloader = downloader,
        _baseDirProvider = baseDirProvider;

  Future<Directory> _modelsDirectory() async {
    final baseDir =
        await (_baseDirProvider?.call() ?? getApplicationSupportDirectory());
    final dir = Directory(p.join(baseDir.path, AppConstants.modelsSubdirectory));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<String> _resolveTargetPath(String fileName) async {
    final dir = await _modelsDirectory();
    return p.join(dir.path, fileName);
  }

  Future<bool> _modelArtifactsExist(WhisperModel model, String path) async {
    if (!model.isMultiFile) {
      final f = File(path);
      return await f.exists() && (await f.length()) > 0;
    }
    final dir = Directory(path);
    if (!await dir.exists()) return false;
    for (final artifact in model.effectiveFiles) {
      final file = File(p.join(path, artifact.fileName));
      if (!await file.exists()) return false;
      final len = await file.length();
      if (len <= 0) return false;
      if (artifact.sizeBytes > 0 && len != artifact.sizeBytes) return false;
    }
    return true;
  }

  WhisperModel _mapRow(ModelRow row) {
    final catalogMatch = WhisperModel.findById(row.id);
    if (catalogMatch != null) {
      return catalogMatch.copyWith(
        localPath: row.localPath,
        clearLocalPath: row.localPath == null,
        isDownloaded: row.isDownloaded,
        isActive: row.isActive,
      );
    }
    final supportsUrdu = WhisperModel.isUrduSupportedId(row.id);
    return WhisperModel(
      id: row.id,
      displayName: supportsUrdu ? row.displayName : '${row.displayName} (EN only)',
      fileName: row.fileName,
      sizeBytes: row.sizeBytes,
      sha256: row.sha256,
      downloadUrl: row.downloadUrl,
      localPath: row.localPath,
      isDownloaded: row.isDownloaded,
      isActive: row.isActive,
      targetTier: WhisperModel.tierForModelId(row.id),
      quantization: 'Q5_1',
      targetRtf: supportsUrdu ? 'UR + EN' : 'EN only',
      supportsUrdu: supportsUrdu,
      urduAccuracyLabel: supportsUrdu ? 'UR + EN' : 'EN only',
      engine: WhisperModel.engineForId(row.id),
      languagesLabel: supportsUrdu ? 'UR + EN · 99 langs' : 'English only',
    );
  }

  @override
  Future<Result<void, AppFailure>> ensureCatalogSeeded() async {
    try {
      final catalogIds = WhisperModel.catalog.map((m) => m.id).toSet();

      // Remove un-downloaded obsolete rows (keep any previously downloaded custom/legacy models).
      final existingAll = await _dao.getModels();
      for (final old in existingAll) {
        if (!catalogIds.contains(old.id) && !old.isDownloaded) {
          await (_dao.delete(_dao.models)..where((t) => t.id.equals(old.id)))
              .go();
        }
      }

      for (final model in WhisperModel.catalog) {
        final existing = await _dao.getModelById(model.id);
        final targetPath = await _resolveTargetPath(model.fileName);
        final targetExists = await _modelArtifactsExist(model, targetPath);

        if (existing == null) {
          await _dao.upsertModel(
            ModelsCompanion.insert(
              id: model.id,
              displayName: model.displayName,
              fileName: model.fileName,
              sizeBytes: model.sizeBytes,
              sha256: model.sha256,
              downloadUrl: model.downloadUrl,
              localPath: Value(targetExists ? targetPath : null),
              isDownloaded: Value(targetExists),
              isActive: const Value(false),
            ),
          );
        } else {
          final existingExists = existing.localPath != null &&
              await _modelArtifactsExist(model, existing.localPath!);
          final isActuallyDownloaded = existingExists || targetExists;
          final resolvedPath = existingExists
              ? existing.localPath
              : (targetExists ? targetPath : null);
          if (existing.isDownloaded != isActuallyDownloaded ||
              existing.localPath != resolvedPath ||
              existing.displayName != model.displayName ||
              existing.fileName != model.fileName ||
              existing.sha256 != model.sha256 ||
              existing.sizeBytes != model.sizeBytes ||
              existing.downloadUrl != model.downloadUrl) {
            await _dao.upsertModel(
              ModelsCompanion(
                id: Value(existing.id),
                displayName: Value(model.displayName),
                fileName: Value(model.fileName),
                sizeBytes: Value(model.sizeBytes),
                sha256: Value(model.sha256),
                downloadUrl: Value(model.downloadUrl),
                localPath: Value(resolvedPath),
                isDownloaded: Value(isActuallyDownloaded),
                isActive: Value(isActuallyDownloaded && existing.isActive),
              ),
            );
          }
        }
      }

      // If no model is marked active yet, prefer a downloaded UR+EN model.
      final active = await _dao.getActiveModel();
      if (active == null) {
        final savedId = await _dao.getSetting(AppConstants.settingActiveModelId);
        final allModels = await _dao.getModels();
        final downloaded = allModels.where((m) => m.isDownloaded).toList();
        if (downloaded.isNotEmpty) {
          final multilingual = downloaded
              .where((m) => WhisperModel.isUrduSupportedId(m.id))
              .toList();
          final pool = multilingual.isNotEmpty ? multilingual : downloaded;
          final preferred = pool.firstWhere(
            (m) => m.id == savedId,
            orElse: () => pool.first,
          );
          await _dao.setActiveModel(preferred.id);
        }
      }
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to seed speech model catalog.', e));
    }
  }

  int _modelSortCompare(WhisperModel a, WhisperModel b) {
    final engineCmp = a.engine.index.compareTo(b.engine.index);
    if (engineCmp != 0) return engineCmp;
    final tierCmp = a.targetTier.rank.compareTo(b.targetTier.rank);
    if (tierCmp != 0) return tierCmp;
    return a.sizeBytes.compareTo(b.sizeBytes);
  }

  @override
  Stream<List<WhisperModel>> watchModels() {
    return _dao.watchModels().map(
          (rows) => rows.map(_mapRow).toList(growable: false)..sort(_modelSortCompare),
        );
  }

  @override
  Future<Result<List<WhisperModel>, AppFailure>> getModels() async {
    try {
      final rows = await _dao.getModels();
      final mapped = rows.map(_mapRow).toList(growable: false)
        ..sort(_modelSortCompare);
      return Success(mapped);
    } catch (e) {
      return Failure(StorageFailure('Failed to load model catalog.', e));
    }
  }

  @override
  Future<Result<WhisperModel?, AppFailure>> getActiveModel() async {
    try {
      final row = await _dao.getActiveModel();
      if (row == null) return const Success(null);
      return Success(_mapRow(row));
    } catch (e) {
      return Failure(StorageFailure('Failed to load active model.', e));
    }
  }

  @override
  Stream<Result<ModelDownloadProgress, AppFailure>> downloadModel(
    String modelId,
  ) async* {
    final ModelRow? row;
    try {
      row = await _dao.getModelById(modelId);
    } catch (e) {
      yield Failure(
        StorageFailure(
          'Local storage could not read model metadata. Please restart the app or try again.',
          e,
        ),
      );
      return;
    }

    if (row == null) {
      await ensureCatalogSeeded();
      final reseeded = await _dao.getModelById(modelId);
      if (reseeded == null) {
        yield Failure(StorageFailure('Unknown model: $modelId'));
        return;
      }
      yield* _runDownload(reseeded);
      return;
    }

    yield* _runDownload(row);
  }

  Stream<Result<ModelDownloadProgress, AppFailure>> _runDownload(
    ModelRow row,
  ) async* {
    final model = _mapRow(row);
    final targetPath = await _resolveTargetPath(model.fileName);

    await for (final event in _downloader.download(
      model: model,
      targetPath: targetPath,
    )) {
      if (event is Success<ModelDownloadProgress, AppFailure> &&
          event.value.phase == ModelDownloadPhase.completed) {
        try {
          final currentActive = await _dao.getActiveModel();
          final shouldActivate = currentActive == null;
          await _dao.upsertModel(
            ModelsCompanion(
              id: Value(model.id),
              displayName: Value(model.displayName),
              fileName: Value(model.fileName),
              sizeBytes: Value(model.sizeBytes),
              sha256: Value(model.sha256),
              downloadUrl: Value(model.downloadUrl),
              localPath: Value(targetPath),
              isDownloaded: const Value(true),
              isActive: Value(shouldActivate || model.isActive),
            ),
          );
          if (shouldActivate) {
            await _dao.setActiveModel(model.id);
          }
        } catch (e) {
          yield Failure(
            StorageFailure(
              'Model verified on disk, but failed to save status locally. Please restart the app.',
              e,
            ),
          );
          return;
        }
      }
      yield event;
    }
  }

  @override
  void pauseDownload(String modelId) => _downloader.pause(modelId);

  @override
  Future<Result<void, AppFailure>> setActiveModel(String modelId) async {
    try {
      final row = await _dao.getModelById(modelId);
      if (row == null) {
        return Failure(StorageFailure('Model not found: $modelId'));
      }
      final model = _mapRow(row);
      if (!row.isDownloaded ||
          row.localPath == null ||
          !await _modelArtifactsExist(model, row.localPath!)) {
        return Failure(
          StorageFailure('Model ${row.displayName} is not downloaded yet.'),
        );
      }
      await _dao.setActiveModel(modelId);
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to activate model.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> deleteModel(String modelId) async {
    try {
      _downloader.pause(modelId);
      final row = await _dao.getModelById(modelId);
      if (row == null) return const Success(null);

      final model = _mapRow(row);
      final targetPath = row.localPath ?? await _resolveTargetPath(row.fileName);

      if (model.isMultiFile) {
        final dir = Directory(targetPath);
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      } else {
        final binFile = File(targetPath);
        final partFile = File('$targetPath.part');
        if (await binFile.exists()) await binFile.delete();
        if (await partFile.exists()) await partFile.delete();
      }

      await _dao.upsertModel(
        ModelsCompanion(
          id: Value(row.id),
          displayName: Value(row.displayName),
          fileName: Value(row.fileName),
          sizeBytes: Value(row.sizeBytes),
          sha256: Value(row.sha256),
          downloadUrl: Value(row.downloadUrl),
          localPath: const Value(null),
          isDownloaded: const Value(false),
          isActive: const Value(false),
        ),
      );
      if (row.isActive) {
        await _dao.deleteSetting(AppConstants.settingActiveModelId);
      }
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to delete model $modelId.', e));
    }
  }

  @override
  Future<int> getPartialDownloadedBytes(String modelId) async {
    try {
      final row = await _dao.getModelById(modelId);
      if (row == null) return 0;
      final model = _mapRow(row);
      final targetPath = await _resolveTargetPath(row.fileName);

      if (!model.isMultiFile) {
        final partFile = File('$targetPath.part');
        return await partFile.exists() ? await partFile.length() : 0;
      }

      final dir = Directory(targetPath);
      if (!await dir.exists()) return 0;
      int sum = 0;
      for (final artifact in model.effectiveFiles) {
        final finalPath = p.join(targetPath, artifact.fileName);
        final finalFile = File(finalPath);
        final partFile = File('$finalPath.part');
        if (await finalFile.exists()) {
          sum += await finalFile.length();
        } else if (await partFile.exists()) {
          sum += await partFile.length();
        }
      }
      return sum;
    } catch (_) {
      return 0;
    }
  }
}
