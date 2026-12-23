import 'dart:io';

import 'package:drift/drift.dart';

import '../../../../core/error/app_failure.dart';
import '../../../../core/result/result.dart';
import '../../domain/entities/recording.dart';
import '../../domain/entities/recording_state.dart';
import '../../domain/repositories/recording_repository.dart';
import '../database/app_database.dart';
import '../database/recordings_dao.dart';

class RecordingRepositoryImpl implements RecordingRepository {
  final RecordingsDao _dao;

  const RecordingRepositoryImpl(this._dao);

  Recording _map(RecordingWithTags item) {
    final row = item.recording;
    return Recording(
      id: row.id,
      audioPath: row.audioPath,
      durationMs: row.durationMs,
      fileSizeBytes: row.fileSizeBytes,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
      state: RecordingState.fromString(row.state),
      retryCount: row.retryCount,
      lastError: row.lastError,
      modelId: row.modelId,
      transcriptText: row.transcriptText,
      primaryTag: row.primaryTag,
      tags: item.tags,
      isPinned: row.isPinned,
    );
  }

  RecordingsCompanion _toCompanion(Recording recording) {
    return RecordingsCompanion.insert(
      id: recording.id,
      audioPath: recording.audioPath,
      durationMs: Value(recording.durationMs),
      fileSizeBytes: Value(recording.fileSizeBytes),
      createdAt: recording.createdAt.millisecondsSinceEpoch,
      updatedAt: recording.updatedAt.millisecondsSinceEpoch,
      state: recording.state.name,
      retryCount: Value(recording.retryCount),
      lastError: Value(recording.lastError),
      modelId: Value(recording.modelId),
      transcriptText: Value(recording.transcriptText),
      primaryTag: Value(recording.primaryTag),
      isPinned: Value(recording.isPinned),
    );
  }

  @override
  Stream<List<Recording>> watchRecordings({String? tagFilter}) {
    return _dao
        .watchRecordings(tagFilter: tagFilter)
        .map((items) => items.map(_map).toList(growable: false));
  }

  @override
  Stream<List<Recording>> watchRecordingsPage({
    required int limit,
    String? tagFilter,
  }) {
    return _dao
        .watchRecordings(tagFilter: tagFilter, limit: limit)
        .map((items) => items.map(_map).toList(growable: false));
  }

  @override
  Stream<int> watchRecordingsCount({String? tagFilter}) {
    return _dao.watchRecordingsCount(tagFilter: tagFilter);
  }

  @override
  Stream<Recording?> watchRecordingById(String id) {
    return _dao
        .watchRecordingById(id)
        .map((item) => item == null ? null : _map(item));
  }

  @override
  Future<Result<List<Recording>, AppFailure>> searchRecordings(
    String query, {
    String? tagFilter,
    int limit = 50,
  }) async {
    try {
      final rows =
          await _dao.searchFts(query, tagFilter: tagFilter, limit: limit);
      return Success(rows.map(_map).toList(growable: false));
    } catch (e) {
      return Failure(StorageFailure('Full-text search failed.', e));
    }
  }

  @override
  Future<Result<List<Recording>, AppFailure>> getAllRecordings() async {
    try {
      final rows = await _dao.getAllRecordings();
      return Success(rows.map(_map).toList(growable: false));
    } catch (e) {
      return Failure(StorageFailure('Failed to load recordings.', e));
    }
  }

  @override
  Future<Result<Recording?, AppFailure>> getRecordingById(String id) async {
    try {
      final item = await _dao.getRecordingById(id);
      return Success(item == null ? null : _map(item));
    } catch (e) {
      return Failure(StorageFailure('Failed to load recording $id.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> upsertRecording(Recording recording) async {
    try {
      await _dao.upsertRecordingWithTags(
        _toCompanion(recording),
        recording.tags,
      );
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to save recording.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> upsertRecordingsBatch(
    List<Recording> recordings,
  ) async {
    try {
      final batch = recordings
          .map((r) => (entry: _toCompanion(r), tags: r.tags))
          .toList(growable: false);
      await _dao.upsertRecordingsBatch(batch);
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to sync recordings batch.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> updateState({
    required String id,
    required RecordingState state,
    int? retryCount,
    String? lastError,
    bool clearError = false,
  }) async {
    try {
      await _dao.updateRecordingState(
        id: id,
        state: state.name,
        retryCount: retryCount,
        lastError: lastError,
        clearError: clearError,
      );
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to update recording state.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> completeTranscription({
    required String id,
    required String transcriptText,
    required String modelId,
    required List<String> tags,
    String? primaryTag,
  }) async {
    try {
      await _dao.completeRecordingTranscription(
        id: id,
        transcriptText: transcriptText,
        modelId: modelId,
        tags: tags,
        primaryTag: primaryTag,
      );
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to save completed transcript.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> queueForRetranscription(String id) async {
    try {
      final item = await _dao.getRecordingById(id);
      if (item == null) {
        return Failure(StorageFailure('Recording not found: $id'));
      }
      final audioFile = File(item.recording.audioPath);
      if (!await audioFile.exists()) {
        return const Failure(
          StorageFailure(
            'Audio file is no longer on disk (it may have been auto-deleted after transcription).',
          ),
        );
      }
      await _dao.queueForRetranscription(id);
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to queue re-transcription.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> togglePin(String id, bool isPinned) async {
    try {
      await _dao.togglePin(id, isPinned);
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to update pin state.', e));
    }
  }

  @override
  Future<Result<void, AppFailure>> deleteRecording(
    String id, {
    bool deleteAudioFile = true,
  }) async {
    try {
      final existing = await _dao.getRecordingById(id);
      await _dao.deleteRecordingById(id);
      if (deleteAudioFile && existing != null) {
        final audioFile = File(existing.recording.audioPath);
        if (await audioFile.exists()) {
          await audioFile.delete();
        }
      }
      return const Success(null);
    } catch (e) {
      return Failure(StorageFailure('Failed to delete recording.', e));
    }
  }

  @override
  Future<Result<int, AppFailure>> reconcileStuckRecordings() async {
    try {
      final count = await _dao.reconcileStuckRecordings();
      return Success(count);
    } catch (e) {
      return Failure(
        StorageFailure('Failed to reconcile stuck recordings.', e),
      );
    }
  }
}
