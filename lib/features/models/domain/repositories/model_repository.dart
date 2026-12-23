import '../../../../core/error/app_failure.dart';
import '../../../../core/result/result.dart';
import '../entities/whisper_model.dart';

abstract interface class ModelRepository {
  /// Ensures the deterministic model catalog is seeded in local storage.
  Future<Result<void, AppFailure>> ensureCatalogSeeded();

  /// Reactive stream of all catalog models and their download/active states.
  Stream<List<WhisperModel>> watchModels();

  /// Returns all catalog models once.
  Future<Result<List<WhisperModel>, AppFailure>> getModels();

  /// Returns the currently active downloaded model, if any.
  Future<Result<WhisperModel?, AppFailure>> getActiveModel();

  /// Downloads (or resumes a `.part` download) with background SHA-256 verification.
  Stream<Result<ModelDownloadProgress, AppFailure>> downloadModel(
    String modelId,
  );

  /// Pauses an active download, preserving its `.part` file for HTTP Range resume.
  void pauseDownload(String modelId);

  /// Marks a downloaded model as the active inference model.
  Future<Result<void, AppFailure>> setActiveModel(String modelId);

  /// Deletes a downloaded model file (and any partial file) and clears its local status.
  Future<Result<void, AppFailure>> deleteModel(String modelId);

  /// Returns partial byte count on disk for a paused/interrupted download.
  Future<int> getPartialDownloadedBytes(String modelId);
}
