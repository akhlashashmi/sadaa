import 'dart:async';
import 'dart:io';

import 'package:permission_handler/permission_handler.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/platform/native_bridge.dart';
import '../../../../core/platform/platform_capabilities.dart';
import '../../../../core/result/result.dart';
import '../../../hardware/presentation/providers/hardware_provider.dart';
import '../../../models/presentation/providers/model_manager_provider.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../domain/entities/recording.dart';
import '../../domain/entities/recording_state.dart';
import '../../domain/repositories/recording_repository.dart';

part 'recordings_provider.g.dart';

const int kRecordingsPageSize = 20;

/// Abstract DI anchor overridden in `main.dart` so presentation never imports `data/`.
@Riverpod(keepAlive: true)
RecordingRepository recordingRepository(Ref ref) {
  throw UnimplementedError(
    'recordingRepositoryProvider must be overridden in main()',
  );
}

@riverpod
class SelectedTagFilter extends _$SelectedTagFilter {
  @override
  String? build() => null;

  void select(String? tag) {
    state = (state == tag) ? null : tag;
  }

  void clear() => state = null;
}

/// Tracks the active SQLite LIMIT window for smooth infinite-scroll pagination.
@riverpod
class RecordingsPageLimit extends _$RecordingsPageLimit {
  @override
  int build() {
    ref.watch(selectedTagFilterProvider);
    return kRecordingsPageSize;
  }

  void loadMore() {
    state = state + kRecordingsPageSize;
  }

  void reset() {
    state = kRecordingsPageSize;
  }
}

@riverpod
Stream<List<Recording>> recordingsStream(Ref ref) {
  final tagFilter = ref.watch(selectedTagFilterProvider);
  final limit = ref.watch(recordingsPageLimitProvider);
  return ref.watch(recordingRepositoryProvider).watchRecordingsPage(
        limit: limit,
        tagFilter: tagFilter,
      );
}

@riverpod
Stream<int> recordingsTotalCount(Ref ref) {
  final tagFilter = ref.watch(selectedTagFilterProvider);
  return ref.watch(recordingRepositoryProvider).watchRecordingsCount(
        tagFilter: tagFilter,
      );
}

@riverpod
Stream<Recording?> recordingDetail(Ref ref, String id) {
  return ref.watch(recordingRepositoryProvider).watchRecordingById(id);
}

class CaptureUiState {
  final bool isRecording;
  final bool isBusy;
  final String? activeRecordingId;
  final int elapsedMs;
  final double amplitude;
  final String? statusMessage;
  final String? transcribingRecordingId;
  final int transcribingChunk;
  final int transcribingTotalChunks;
  final int transcribingPercent;

  const CaptureUiState({
    this.isRecording = false,
    this.isBusy = false,
    this.activeRecordingId,
    this.elapsedMs = 0,
    this.amplitude = 0,
    this.statusMessage,
    this.transcribingRecordingId,
    this.transcribingChunk = 0,
    this.transcribingTotalChunks = 0,
    this.transcribingPercent = 0,
  });

  CaptureUiState copyWith({
    bool? isRecording,
    bool? isBusy,
    String? activeRecordingId,
    bool clearActiveRecordingId = false,
    int? elapsedMs,
    double? amplitude,
    String? statusMessage,
    bool clearMessage = false,
    String? transcribingRecordingId,
    bool clearTranscribing = false,
    int? transcribingChunk,
    int? transcribingTotalChunks,
    int? transcribingPercent,
  }) {
    return CaptureUiState(
      isRecording: isRecording ?? this.isRecording,
      isBusy: isBusy ?? this.isBusy,
      activeRecordingId: clearActiveRecordingId
          ? null
          : (activeRecordingId ?? this.activeRecordingId),
      elapsedMs: elapsedMs ?? this.elapsedMs,
      amplitude: amplitude ?? this.amplitude,
      statusMessage: clearMessage ? null : (statusMessage ?? this.statusMessage),
      transcribingRecordingId: clearTranscribing
          ? null
          : (transcribingRecordingId ?? this.transcribingRecordingId),
      transcribingChunk:
          clearTranscribing ? 0 : (transcribingChunk ?? this.transcribingChunk),
      transcribingTotalChunks: clearTranscribing
          ? 0
          : (transcribingTotalChunks ?? this.transcribingTotalChunks),
      transcribingPercent: clearTranscribing
          ? 0
          : (transcribingPercent ?? this.transcribingPercent),
    );
  }
}

@Riverpod(keepAlive: true)
class CaptureController extends _$CaptureController {
  StreamSubscription<dynamic>? _eventSub;
  bool _isDraining = false;
  bool _isReconciling = false;

  @override
  CaptureUiState build() {
    final bridge = ref.watch(nativeBridgeProvider);
    _eventSub?.cancel();
    _eventSub = bridge.events.listen((event) {
      switch (event.type) {
        case 'capture_started':
          state = state.copyWith(
            isRecording: true,
            isBusy: false,
            activeRecordingId: event.recordingId,
            elapsedMs: 0,
            amplitude: 0,
            clearMessage: true,
          );
        case 'capture_tick':
          state = state.copyWith(
            isRecording: true,
            elapsedMs: event.durationMs ?? state.elapsedMs,
            amplitude: event.amplitude ?? state.amplitude,
          );
        case 'capture_stopped':
          state = state.copyWith(
            isRecording: false,
            isBusy: false,
            clearActiveRecordingId: true,
            elapsedMs: 0,
            amplitude: 0,
            statusMessage: 'Saved & queued for offline transcription.',
          );
          unawaited(drainNativeQueue());
        case 'transcription_progress':
          state = state.copyWith(
            transcribingRecordingId: event.recordingId,
            transcribingChunk: event.chunkIndex ?? 0,
            transcribingTotalChunks: event.totalChunks ?? 0,
            transcribingPercent: event.percent ?? 0,
          );
        case 'transcription_updated':
          if (event.recordingId == state.transcribingRecordingId) {
            unawaited(_refreshTranscribingStatus());
          }
          unawaited(drainNativeQueue());
        case 'capture_aborted':
          state = state.copyWith(
            isRecording: false,
            isBusy: false,
            clearActiveRecordingId: true,
            elapsedMs: 0,
            amplitude: 0,
            statusMessage:
                event.message ?? 'Recording shorter than 0.5s discarded.',
          );
        case 'error':
          state = state.copyWith(
            isRecording: false,
            isBusy: false,
            statusMessage: event.message ?? 'Audio capture error.',
          );
      }
    });

    ref.onDispose(() {
      _eventSub?.cancel();
    });

    unawaited(_syncInitialCapturingState());
    unawaited(_refreshTranscribingStatus());
    unawaited(drainNativeQueue().then((_) => reconcileAndKickPending()));
    return const CaptureUiState();
  }

  Future<void> _syncInitialCapturingState() async {
    final result = await ref.read(nativeBridgeProvider).isCapturing();
    if (result.valueOrNull == true) {
      state = state.copyWith(isRecording: true);
    }
  }

  Future<void> _refreshTranscribingStatus() async {
    final st = await ref.read(nativeBridgeProvider).getTranscriptionStatus();
    if (st.isTranscribing) {
      state = state.copyWith(
        transcribingRecordingId: st.recordingId,
        transcribingChunk: st.chunkIndex,
        transcribingTotalChunks: st.totalChunks,
        transcribingPercent: st.percent,
      );
    } else if (state.transcribingRecordingId != null) {
      state = state.copyWith(clearTranscribing: true);
    }
  }

  /// Drains pending & completed capture events from Android's lock-free JSON spool
  /// into Drift inside a single atomic batch transaction (idempotent, at-least-once).
  Future<void> drainNativeQueue() async {
    if (_isDraining) return;
    _isDraining = true;
    try {
      final bridge = ref.read(nativeBridgeProvider);
      final snapshotResult = await bridge.drainQueueEvents();
      final snapshot = snapshotResult.valueOrNull;
      if (snapshot == null) return;
      if (snapshot.pending.isEmpty && snapshot.completed.isEmpty) return;

      final repo = ref.read(recordingRepositoryProvider);

      final merged = <String, Recording>{};
      for (final item in snapshot.pending) {
        final rec = _spoolToRecording(item);
        merged[rec.id] = rec;
      }
      final ackIds = <String>[];
      for (final item in snapshot.completed) {
        final rec = _spoolToRecording(item);
        merged[rec.id] = rec;
        // Ack terminal or updated states; pending_queue protects active jobs until terminal.
        ackIds.add(item.id);
      }

      if (merged.isEmpty) return;

      final saveResult = await repo.upsertRecordingsBatch(
        merged.values.toList(growable: false),
      );
      if (saveResult.isSuccess && ackIds.isNotEmpty) {
        await bridge.ackCompletedEvents(ackIds);
      }
    } catch (_) {
      // Safe to retry on next resume/event; spool files remain untouched until ack.
    } finally {
      _isDraining = false;
    }
  }

  /// Guarantees no recording is left silently stuck in `transcribing` or forgotten
  /// in `queued` if the OS killed a prior worker/service mid-run.
  Future<void> reconcileAndKickPending() async {
    if (_isReconciling) return;
    _isReconciling = true;
    try {
      final bridge = ref.read(nativeBridgeProvider);
      final status = await bridge.getTranscriptionStatus();
      await _refreshTranscribingStatus();
      if (status.isTranscribing) {
        return;
      }

      final repo = ref.read(recordingRepositoryProvider);
      final allRes = await repo.getAllRecordings();
      final all = allRes.valueOrNull ?? const <Recording>[];

      final toRequeue = all.where((r) {
        if (r.state != RecordingState.transcribing &&
            r.state != RecordingState.queued) {
          return false;
        }
        if (r.audioPath.isEmpty) return false;
        return File(r.audioPath).existsSync();
      }).toList(growable: false);

      if (toRequeue.isEmpty) return;

      final active = (await ref.read(modelRepositoryProvider).getActiveModel())
          .valueOrNull;
      final rec = await ref.read(optimalModelRecommendationProvider.future);
      final settings = await ref.read(settingsRepositoryProvider).loadSettings();
      final threads =
          settings.valueOrNull?.overrideThreads ?? rec.recommendedThreads;

      for (final item in toRequeue) {
        if (item.state == RecordingState.transcribing) {
          await repo.queueForRetranscription(item.id);
        }
        await bridge.enqueueRecordingJob(
          id: item.id,
          audioPath: item.audioPath,
          durationMs: item.durationMs,
          fileSizeBytes: item.fileSizeBytes,
          createdAtMs: item.createdAt.millisecondsSinceEpoch,
          modelPath: active?.localPath ?? '',
          engineType: active?.engine.nativeKey ?? '',
          threads: threads,
        );
      }
    } catch (_) {
    } finally {
      _isReconciling = false;
    }
  }

  Future<void> cancelActiveTranscription() async {
    await ref.read(nativeBridgeProvider).cancelTranscription();
    state = state.copyWith(clearTranscribing: true);
  }

  Recording _spoolToRecording(SpoolRecordingEvent event) {
    return Recording(
      id: event.id,
      audioPath: event.audioPath,
      durationMs: event.durationMs,
      fileSizeBytes: event.fileSizeBytes,
      createdAt: DateTime.fromMillisecondsSinceEpoch(event.createdAtMs),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(event.updatedAtMs),
      state: RecordingState.fromString(event.state),
      retryCount: event.retryCount,
      lastError: event.lastError,
      modelId: event.modelId,
      transcriptText: event.transcriptText,
      primaryTag: event.primaryTag,
      tags: event.tags,
      isPinned: false,
    );
  }

  Future<String?> toggleCapture() async {
    if (state.isBusy) return null;
    if (state.isRecording) {
      return await stopCapture();
    } else {
      return await startCapture();
    }
  }

  Future<String?> startCapture() async {
    state = state.copyWith(isBusy: true, clearMessage: true);

    if (PlatformCapabilities.supportsRuntimePermissions) {
      final micStatus = await Permission.microphone.request();
      if (!micStatus.isGranted) {
        const msg = 'Microphone permission is required for offline capture.';
        state = state.copyWith(isBusy: false, statusMessage: msg);
        return msg;
      }

      final notifStatus = await Permission.notification.status;
      if (notifStatus.isDenied) {
        await Permission.notification.request();
      }
    }

    final bridge = ref.read(nativeBridgeProvider);
    final result = await bridge.startCapture();
    return switch (result) {
      Success(:final value) => () {
          state = state.copyWith(
            isRecording: true,
            isBusy: false,
            activeRecordingId: value,
            elapsedMs: 0,
            amplitude: 0,
          );
          return null;
        }(),
      Failure(:final error) => () {
          state = state.copyWith(isBusy: false, statusMessage: error.message);
          return error.message;
        }(),
    };
  }

  Future<String?> stopCapture() async {
    state = state.copyWith(isBusy: true);
    final bridge = ref.read(nativeBridgeProvider);
    final result = await bridge.stopCapture();
    return switch (result) {
      Success(:final value) => () {
          final discarded = value.durationMs < 500 || value.audioPath.isEmpty;
          state = state.copyWith(
            isRecording: false,
            isBusy: false,
            clearActiveRecordingId: true,
            elapsedMs: 0,
            amplitude: 0,
            statusMessage: discarded
                ? 'Tap held under 0.5s — discarded.'
                : 'Saved & queued for offline transcription.',
          );
          if (!discarded) {
            unawaited(drainNativeQueue());
          }
          return null;
        }(),
      Failure(:final error) => () {
          state = state.copyWith(
            isRecording: false,
            isBusy: false,
            statusMessage: error.message,
          );
          return error.message;
        }(),
    };
  }

  Future<String?> retranscribe(String recordingId) async {
    final repo = ref.read(recordingRepositoryProvider);
    final existingResult = await repo.getRecordingById(recordingId);
    final existing = existingResult.valueOrNull;
    if (existing == null) {
      return 'Recording could not be found.';
    }

    final queueResult = await repo.queueForRetranscription(recordingId);
    if (queueResult.isFailure) {
      return queueResult.errorOrNull?.message;
    }

    final active = (await ref.read(modelRepositoryProvider).getActiveModel())
        .valueOrNull;
    if (active == null || active.localPath == null) {
      return 'Queued. Download a speech model in Models to start transcription.';
    }

    final rec = await ref.read(optimalModelRecommendationProvider.future);
    final settings = await ref.read(settingsRepositoryProvider).loadSettings();
    final threads = settings.valueOrNull?.overrideThreads ?? rec.recommendedThreads;

    final bridge = ref.read(nativeBridgeProvider);
    final enqueueResult = await bridge.enqueueRecordingJob(
      id: existing.id,
      audioPath: existing.audioPath,
      durationMs: existing.durationMs,
      fileSizeBytes: existing.fileSizeBytes,
      createdAtMs: existing.createdAt.millisecondsSinceEpoch,
      modelPath: active.localPath!,
      engineType: active.engine.nativeKey,
      threads: threads,
    );
    return switch (enqueueResult) {
      Success() => null,
      Failure(:final error) => error.message,
    };
  }

  Future<void> togglePin(String id, bool currentlyPinned) async {
    await ref.read(recordingRepositoryProvider).togglePin(id, !currentlyPinned);
  }

  Future<String?> deleteRecording(String id) async {
    await ref.read(nativeBridgeProvider).removeQueuedRecording(id);
    final result = await ref
        .read(recordingRepositoryProvider)
        .deleteRecording(id, deleteAudioFile: true);
    return result.errorOrNull?.message;
  }

  void clearStatusMessage() {
    state = state.copyWith(clearMessage: true);
  }
}
