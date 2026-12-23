import '../../../../core/error/app_failure.dart';
import '../../../../core/result/result.dart';
import '../entities/recording.dart';
import '../entities/recording_state.dart';

abstract interface class RecordingRepository {
  /// Streams all recordings ordered by pinned first, then newest first.
  Stream<List<Recording>> watchRecordings({String? tagFilter});

  /// Streams a paginated slice (`LIMIT`) of recordings ordered by pinned, then newest.
  Stream<List<Recording>> watchRecordingsPage({
    required int limit,
    String? tagFilter,
  });

  /// Streams total matching recordings count for smooth pagination footers.
  Stream<int> watchRecordingsCount({String? tagFilter});

  /// Streams a single recording by ID.
  Stream<Recording?> watchRecordingById(String id);

  /// Performs FTS5 full-text search across transcripts and tags.
  Future<Result<List<Recording>, AppFailure>> searchRecordings(
    String query, {
    String? tagFilter,
    int limit = 50,
  });

  /// Loads all recordings once (used for backup export).
  Future<Result<List<Recording>, AppFailure>> getAllRecordings();

  /// Loads a single recording by ID.
  Future<Result<Recording?, AppFailure>> getRecordingById(String id);

  /// Inserts or replaces a recording metadata record.
  Future<Result<void, AppFailure>> upsertRecording(Recording recording);

  /// Atomically upserts a batch of recordings (used for native spool drainage).
  Future<Result<void, AppFailure>> upsertRecordingsBatch(
    List<Recording> recordings,
  );

  /// Transitions a recording's state atomically with retry/error tracking.
  Future<Result<void, AppFailure>> updateState({
    required String id,
    required RecordingState state,
    int? retryCount,
    String? lastError,
    bool clearError = false,
  });

  /// Saves transcript text and deterministic tags, marking the row completed.
  Future<Result<void, AppFailure>> completeTranscription({
    required String id,
    required String transcriptText,
    required String modelId,
    required List<String> tags,
    String? primaryTag,
  });

  /// Queues an existing recording for re-transcription (resets retryCount to 0).
  Future<Result<void, AppFailure>> queueForRetranscription(String id);

  /// Toggles pinned status on a recording.
  Future<Result<void, AppFailure>> togglePin(String id, bool isPinned);

  /// Deletes the recording row (and cascades tags + FTS5) and optionally deletes its WAV file.
  Future<Result<void, AppFailure>> deleteRecording(
    String id, {
    bool deleteAudioFile = true,
  });

  /// Reconciles any rows stuck in `transcribing` back to `queued` after crash/restart.
  Future<Result<int, AppFailure>> reconcileStuckRecordings();
}
