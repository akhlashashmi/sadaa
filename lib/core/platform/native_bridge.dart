import 'package:flutter/services.dart';

import '../../features/hardware/domain/entities/device_profile.dart';
import '../constants/app_constants.dart';
import '../error/app_failure.dart';
import '../result/result.dart';

/// Returned by native `stopCapture` after flushing the 44-byte RIFF/WAVE header.
class CaptureStopResult {
  final String id;
  final String audioPath;
  final int durationMs;
  final int fileSizeBytes;
  final int createdAtMs;

  const CaptureStopResult({
    required this.id,
    required this.audioPath,
    required this.durationMs,
    required this.fileSizeBytes,
    this.createdAtMs = 0,
  });

  factory CaptureStopResult.fromMap(Map<dynamic, dynamic> map) {
    return CaptureStopResult(
      id: map['id'] as String? ?? '',
      audioPath: map['audioPath'] as String? ?? '',
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      fileSizeBytes: (map['fileSizeBytes'] as num?)?.toInt() ?? 0,
      createdAtMs: (map['createdAt'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

/// Snapshot of a recording item stored in the lock-free Android JSON spool.
class SpoolRecordingEvent {
  final String id;
  final String audioPath;
  final int durationMs;
  final int fileSizeBytes;
  final int createdAtMs;
  final int updatedAtMs;
  final String state;
  final int retryCount;
  final String? lastError;
  final String? modelId;
  final String? transcriptText;
  final String? primaryTag;
  final List<String> tags;

  const SpoolRecordingEvent({
    required this.id,
    required this.audioPath,
    required this.durationMs,
    required this.fileSizeBytes,
    required this.createdAtMs,
    required this.updatedAtMs,
    required this.state,
    this.retryCount = 0,
    this.lastError,
    this.modelId,
    this.transcriptText,
    this.primaryTag,
    this.tags = const [],
  });

  factory SpoolRecordingEvent.fromMap(Map<dynamic, dynamic> map) {
    final rawTags = map['tags'];
    final tags = rawTags is List
        ? rawTags.whereType<String>().toList(growable: false)
        : const <String>[];
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return SpoolRecordingEvent(
      id: map['id'] as String? ?? '',
      audioPath: map['audioPath'] as String? ?? '',
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      fileSizeBytes: (map['fileSizeBytes'] as num?)?.toInt() ?? 0,
      createdAtMs: (map['createdAt'] as num?)?.toInt() ?? nowMs,
      updatedAtMs: (map['updatedAt'] as num?)?.toInt() ?? nowMs,
      state: map['state'] as String? ?? 'queued',
      retryCount: (map['retryCount'] as num?)?.toInt() ?? 0,
      lastError: map['lastError'] as String?,
      modelId: map['modelId'] as String?,
      transcriptText: map['transcriptText'] as String?,
      primaryTag: map['primaryTag'] as String?,
      tags: tags,
    );
  }
}

class QueueDrainSnapshot {
  final List<SpoolRecordingEvent> pending;
  final List<SpoolRecordingEvent> completed;

  const QueueDrainSnapshot({
    this.pending = const [],
    this.completed = const [],
  });
}

class TranscriptionProgressStatus {
  final bool isTranscribing;
  final String? recordingId;
  final int chunkIndex;
  final int totalChunks;
  final int percent;
  final int lastProgressMs;

  const TranscriptionProgressStatus({
    this.isTranscribing = false,
    this.recordingId,
    this.chunkIndex = 0,
    this.totalChunks = 0,
    this.percent = 0,
    this.lastProgressMs = 0,
  });

  factory TranscriptionProgressStatus.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return const TranscriptionProgressStatus();
    return TranscriptionProgressStatus(
      isTranscribing: map['isTranscribing'] as bool? ?? false,
      recordingId: map['recordingId'] as String?,
      chunkIndex: (map['chunkIndex'] as num?)?.toInt() ?? 0,
      totalChunks: (map['totalChunks'] as num?)?.toInt() ?? 0,
      percent: (map['percent'] as num?)?.toInt() ?? 0,
      lastProgressMs: (map['lastProgressMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Event emitted over `com.localecho.app/capture_events` by native Android services.
class NativeCaptureEvent {
  final String type;
  final String? recordingId;
  final String? audioPath;
  final int? durationMs;
  final int? fileSizeBytes;
  final int? createdAtMs;
  final double? amplitude;
  final int? positionMs;
  final int? chunkIndex;
  final int? totalChunks;
  final int? percent;
  final String? message;

  const NativeCaptureEvent({
    required this.type,
    this.recordingId,
    this.audioPath,
    this.durationMs,
    this.fileSizeBytes,
    this.createdAtMs,
    this.amplitude,
    this.positionMs,
    this.chunkIndex,
    this.totalChunks,
    this.percent,
    this.message,
  });

  factory NativeCaptureEvent.fromMap(Map<dynamic, dynamic> map) {
    return NativeCaptureEvent(
      type: map['type'] as String? ?? 'unknown',
      recordingId: map['recordingId'] as String?,
      audioPath: map['audioPath'] as String?,
      durationMs: (map['durationMs'] as num?)?.toInt(),
      fileSizeBytes: (map['fileSizeBytes'] as num?)?.toInt(),
      createdAtMs: (map['createdAt'] as num?)?.toInt(),
      amplitude: (map['amplitude'] as num?)?.toDouble(),
      positionMs: (map['positionMs'] as num?)?.toInt(),
      chunkIndex: (map['chunkIndex'] as num?)?.toInt(),
      totalChunks: (map['totalChunks'] as num?)?.toInt(),
      percent: (map['percent'] as num?)?.toInt(),
      message: map['message'] as String?,
    );
  }
}

/// Typed Dart facade over Android MethodChannel & EventChannel (SRS Section 8.1).
class NativeBridge {
  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  Stream<NativeCaptureEvent>? _eventStream;

  NativeBridge({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel =
            methodChannel ?? const MethodChannel(AppConstants.methodChannelName),
        _eventChannel =
            eventChannel ?? const EventChannel(AppConstants.eventChannelName);

  Stream<NativeCaptureEvent> get events {
    return _eventStream ??= _eventChannel
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map((event) => NativeCaptureEvent.fromMap(event as Map));
  }

  Future<Result<DeviceProfile, AppFailure>> getDeviceProfile() async {
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getDeviceProfile',
      );
      if (raw == null) {
        return const Failure(
          NativeBridgeFailure('Native hardware profiler returned null.'),
        );
      }
      return Success(DeviceProfile.fromMap(raw));
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(
          e.message ?? 'Failed to read device hardware profile.',
          e,
        ),
      );
    } on MissingPluginException catch (e) {
      return Failure(
        NativeBridgeFailure(
          'Hardware profiler channel is unavailable on this platform.',
          e,
        ),
      );
    }
  }

  Future<Result<String, AppFailure>> startCapture() async {
    try {
      final recordingId =
          await _methodChannel.invokeMethod<String>('startCapture');
      if (recordingId == null || recordingId.isEmpty) {
        return const Failure(
          NativeBridgeFailure('Native service did not return a recording ID.'),
        );
      }
      return Success(recordingId);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(e.message ?? 'Failed to start capture.', e),
      );
    } on MissingPluginException catch (e) {
      return Failure(
        NativeBridgeFailure(
          'Voice capture service is unavailable on this platform.',
          e,
        ),
      );
    }
  }

  Future<Result<CaptureStopResult, AppFailure>> stopCapture() async {
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'stopCapture',
      );
      if (raw == null) {
        return const Failure(
          NativeBridgeFailure('No active capture session to stop.'),
        );
      }
      return Success(CaptureStopResult.fromMap(raw));
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(e.message ?? 'Failed to stop capture.', e),
      );
    } on MissingPluginException catch (e) {
      return Failure(
        NativeBridgeFailure(
          'Voice capture service is unavailable on this platform.',
          e,
        ),
      );
    }
  }

  Future<Result<bool, AppFailure>> enqueueTranscription({
    required String modelPath,
    required int threads,
    String? engineType,
  }) async {
    try {
      final enqueued = await _methodChannel.invokeMethod<bool>(
        'enqueueTranscription',
        {
          'modelPath': modelPath,
          'threads': threads,
          if (engineType != null) 'engineType': engineType,
        },
      );
      return Success(enqueued ?? false);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(
          e.message ?? 'Failed to enqueue background transcription.',
          e,
        ),
      );
    } on MissingPluginException catch (e) {
      return Failure(
        NativeBridgeFailure(
          'Transcription worker channel is unavailable on this platform.',
          e,
        ),
      );
    }
  }

  /// Writes a recording job into the native lock-free JSON spool and triggers WorkManager.
  Future<Result<bool, AppFailure>> enqueueRecordingJob({
    required String id,
    required String audioPath,
    required int durationMs,
    required int fileSizeBytes,
    required int createdAtMs,
    required String modelPath,
    required int threads,
    String? engineType,
  }) async {
    try {
      final enqueued = await _methodChannel.invokeMethod<bool>(
        'enqueueRecordingJob',
        {
          'id': id,
          'audioPath': audioPath,
          'durationMs': durationMs,
          'fileSizeBytes': fileSizeBytes,
          'createdAt': createdAtMs,
          'modelPath': modelPath,
          'threads': threads,
          if (engineType != null) 'engineType': engineType,
        },
      );
      return Success(enqueued ?? false);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(
          e.message ?? 'Failed to enqueue re-transcription job.',
          e,
        ),
      );
    } on MissingPluginException {
      return const Success(false);
    }
  }

  /// Reads all pending and completed recording updates from Android's lock-free JSON spool.
  Future<Result<QueueDrainSnapshot, AppFailure>> drainQueueEvents() async {
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'drainQueueEvents',
      );
      if (raw == null) {
        return const Success(QueueDrainSnapshot());
      }
      final pendingRaw = raw['pending'];
      final completedRaw = raw['completed'];
      final pending = pendingRaw is List
          ? pendingRaw
              .whereType<Map>()
              .map(SpoolRecordingEvent.fromMap)
              .where((e) => e.id.isNotEmpty)
              .toList(growable: false)
          : const <SpoolRecordingEvent>[];
      final completed = completedRaw is List
          ? completedRaw
              .whereType<Map>()
              .map(SpoolRecordingEvent.fromMap)
              .where((e) => e.id.isNotEmpty)
              .toList(growable: false)
          : const <SpoolRecordingEvent>[];
      return Success(
        QueueDrainSnapshot(pending: pending, completed: completed),
      );
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(e.message ?? 'Failed to drain native queue.', e),
      );
    } on MissingPluginException {
      return const Success(QueueDrainSnapshot());
    }
  }

  /// Acknowledges processed completed spool records so native deletes their `.json` files.
  Future<void> ackCompletedEvents(List<String> ids) async {
    if (ids.isEmpty) return;
    try {
      await _methodChannel.invokeMethod<void>(
        'ackCompletedEvents',
        {'ids': ids},
      );
    } catch (_) {
      // Safe to retry on next drain; upsert into Drift is idempotent.
    }
  }

  /// Removes a deleted recording from both pending and completed native spool queues
  /// so background workers or sync drains cannot resurrect it.
  Future<void> removeQueuedRecording(String id) async {
    if (id.isEmpty) return;
    try {
      await _methodChannel.invokeMethod<void>(
        'removeQueuedRecording',
        {'id': id},
      );
    } catch (_) {
      // Non-fatal if native plugin is unavailable (e.g. unit tests).
    }
  }

  Future<TranscriptionProgressStatus> getTranscriptionStatus() async {
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getTranscriptionStatus',
      );
      return TranscriptionProgressStatus.fromMap(raw);
    } catch (_) {
      return const TranscriptionProgressStatus();
    }
  }

  Future<void> cancelTranscription() async {
    try {
      await _methodChannel.invokeMethod<void>('cancelTranscription');
    } catch (_) {}
  }

  Future<Map<String, bool>> getQuickCaptureStatus() async {
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getQuickCaptureStatus',
      );
      return {
        'canDrawOverlays': raw?['canDrawOverlays'] as bool? ?? false,
        'micGranted': raw?['micGranted'] as bool? ?? false,
        'notificationsGranted': raw?['notificationsGranted'] as bool? ?? false,
        'batteryUnrestricted': raw?['batteryUnrestricted'] as bool? ?? false,
        'floatingBubbleEnabled':
            raw?['floatingBubbleEnabled'] as bool? ?? false,
        'persistentNotificationEnabled':
            raw?['persistentNotificationEnabled'] as bool? ?? false,
      };
    } catch (_) {
      return const {
        'canDrawOverlays': false,
        'micGranted': false,
        'notificationsGranted': false,
        'batteryUnrestricted': false,
        'floatingBubbleEnabled': false,
        'persistentNotificationEnabled': false,
      };
    }
  }

  Future<bool> setFloatingBubbleEnabled(bool enabled) async {
    try {
      final ok = await _methodChannel.invokeMethod<bool>(
        'setFloatingBubbleEnabled',
        {'enabled': enabled},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> requestOverlayPermission() async {
    try {
      await _methodChannel.invokeMethod<void>('requestOverlayPermission');
    } catch (_) {}
  }

  Future<bool> setPersistentNotificationEnabled(bool enabled) async {
    try {
      final ok = await _methodChannel.invokeMethod<bool>(
        'setPersistentNotificationEnabled',
        {'enabled': enabled},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openBatterySettings() async {
    try {
      await _methodChannel.invokeMethod<void>('openBatterySettings');
    } catch (_) {}
  }

  /// Opens Android 13+ native dialog to add Sadaa's Quick Settings tile.
  /// Returns 2 (added), 1 (already added), 0 (dismissed), -2 (API < 33), or -1 (unavailable).
  Future<int> requestAddQuickTile() async {
    try {
      final status = await _methodChannel.invokeMethod<int>('requestAddQuickTile');
      return status ?? -1;
    } catch (_) {
      return -1;
    }
  }

  Future<Result<bool, AppFailure>> isCapturing() async {
    try {
      final active = await _methodChannel.invokeMethod<bool>('isCapturing');
      return Success(active ?? false);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(
          e.message ?? 'Failed to query capture status.',
          e,
        ),
      );
    } on MissingPluginException {
      return const Success(false);
    }
  }

  // Native MediaPlayer audio playback helpers (avoids adding unapproved packages).
  Future<Result<int, AppFailure>> playAudio(String audioPath) async {
    try {
      final durationMs = await _methodChannel.invokeMethod<int>(
        'playAudio',
        {'audioPath': audioPath},
      );
      return Success(durationMs ?? 0);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(e.message ?? 'Failed to play audio.', e),
      );
    } on MissingPluginException catch (e) {
      return Failure(
        NativeBridgeFailure('Audio playback is unavailable.', e),
      );
    }
  }

  Future<Result<void, AppFailure>> pauseAudio() async {
    try {
      await _methodChannel.invokeMethod<void>('pauseAudio');
      return const Success(null);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(e.message ?? 'Failed to pause audio.', e),
      );
    } on MissingPluginException catch (e) {
      return Failure(
        NativeBridgeFailure('Audio playback is unavailable.', e),
      );
    }
  }

  Future<Result<void, AppFailure>> stopAudio() async {
    try {
      await _methodChannel.invokeMethod<void>('stopAudio');
      return const Success(null);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(e.message ?? 'Failed to stop audio.', e),
      );
    } on MissingPluginException {
      return const Success(null);
    }
  }

  Future<Result<void, AppFailure>> seekAudio(int positionMs) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'seekAudio',
        {'positionMs': positionMs},
      );
      return const Success(null);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(e.message ?? 'Failed to seek audio.', e),
      );
    } on MissingPluginException catch (e) {
      return Failure(
        NativeBridgeFailure('Audio playback is unavailable.', e),
      );
    }
  }

  Future<Result<Map<String, int>, AppFailure>> getAudioPlaybackState() async {
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getAudioPlaybackState',
      );
      return Success({
        'positionMs': (raw?['positionMs'] as num?)?.toInt() ?? 0,
        'durationMs': (raw?['durationMs'] as num?)?.toInt() ?? 0,
        'isPlaying': (raw?['isPlaying'] as bool? ?? false) ? 1 : 0,
      });
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(e.message ?? 'Failed to query playback state.', e),
      );
    } on MissingPluginException {
      return const Success({'positionMs': 0, 'durationMs': 0, 'isPlaying': 0});
    }
  }

  /// Syncs active model path, thread count, language, and settings to SharedPreferences
  /// so cold widget / tile captures transcribe without waking Flutter.
  Future<Result<void, AppFailure>> syncNativeConfig({
    String? modelPath,
    String? engineType,
    int? threads,
    bool? deleteAudioAfterTranscribe,
    String? language,
    bool? highAccuracy,
    String? dbPath,
  }) async {
    try {
      await _methodChannel.invokeMethod<void>('syncNativeConfig', {
        if (modelPath != null) 'modelPath': modelPath,
        if (engineType != null) 'engineType': engineType,
        if (threads != null) 'threads': threads,
        if (deleteAudioAfterTranscribe != null)
          'deleteAudioAfterTranscribe': deleteAudioAfterTranscribe,
        if (language != null) 'language': language,
        if (highAccuracy != null) 'highAccuracy': highAccuracy,
        if (dbPath != null) 'dbPath': dbPath,
      });
      return const Success(null);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(e.message ?? 'Failed to sync native config.', e),
      );
    } on MissingPluginException {
      return const Success(null);
    }
  }

  /// Opens Android's native document picker for a `.zip` backup and copies it to app cache.
  /// Returns the temporary local file path, or `null` if the user cancelled.
  Future<Result<String?, AppFailure>> pickBackupZip() async {
    try {
      final path = await _methodChannel.invokeMethod<String>('pickBackupZip');
      return Success(path);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(
          e.message ?? 'Could not open selected backup ZIP.',
          e,
        ),
      );
    } on MissingPluginException catch (e) {
      return Failure(
        NativeBridgeFailure('File picker is unavailable on this platform.', e),
      );
    }
  }

  /// Opens native desktop Save File dialog and copies [sourcePath] there.
  /// Returns saved path or `null` if cancelled.
  Future<Result<String?, AppFailure>> saveBackupZip({
    required String sourcePath,
    required String suggestedName,
  }) async {
    try {
      final path = await _methodChannel.invokeMethod<String>(
        'saveBackupZip',
        {'sourcePath': sourcePath, 'suggestedName': suggestedName},
      );
      return Success(path);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(e.message ?? 'Could not save backup ZIP.', e),
      );
    } on MissingPluginException catch (e) {
      return Failure(
        NativeBridgeFailure('Save dialog is unavailable on this platform.', e),
      );
    }
  }

  Future<Map<String, dynamic>> getDesktopCaptureStatus() async {
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getDesktopCaptureStatus',
      );
      return raw ?? const <String, dynamic>{};
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  Future<Result<void, AppFailure>> registerGlobalHotkey(
    String accelerator,
  ) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'registerGlobalHotkey',
        {'accelerator': accelerator},
      );
      return const Success(null);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(
          e.message ?? 'Shortcut could not be registered.',
          e,
        ),
      );
    } on MissingPluginException {
      return const Success(null);
    }
  }

  Future<Result<void, AppFailure>> setHotkeyMode(String mode) async {
    try {
      await _methodChannel.invokeMethod<void>('setHotkeyMode', {'mode': mode});
      return const Success(null);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(e.message ?? 'Failed to update shortcut mode.', e),
      );
    } on MissingPluginException {
      return const Success(null);
    }
  }

  Future<Result<void, AppFailure>> setDesktopPreferences({
    bool? launchAtLogin,
    bool? minimizeToTray,
    bool? autoCopyOnComplete,
    bool? autoPasteOnComplete,
    bool? showOverlayPill,
  }) async {
    try {
      await _methodChannel.invokeMethod<void>('setDesktopPreferences', {
        if (launchAtLogin != null) 'launchAtLogin': launchAtLogin,
        if (minimizeToTray != null) 'minimizeToTray': minimizeToTray,
        if (autoCopyOnComplete != null)
          'autoCopyOnComplete': autoCopyOnComplete,
        if (autoPasteOnComplete != null)
          'autoPasteOnComplete': autoPasteOnComplete,
        if (showOverlayPill != null) 'showOverlayPill': showOverlayPill,
      });
      return const Success(null);
    } on PlatformException catch (e) {
      return Failure(
        NativeBridgeFailure(
          e.message ?? 'Failed to update desktop preferences.',
          e,
        ),
      );
    } on MissingPluginException {
      return const Success(null);
    }
  }
}

/// Snapshot of desktop quick-capture state (hotkey, tray, display server, auto-copy/paste).
class DesktopCaptureStatus {
  final String hotkey;
  final String hotkeyMode;
  final bool hotkeyRegistered;
  final String? hotkeyError;
  final String displayServer; // 'win32' | 'x11' | 'wayland' | 'unknown'
  final bool launchAtLogin;
  final bool minimizeToTray;
  final bool autoCopyOnComplete;
  final bool autoPasteOnComplete;
  final bool showOverlayPill;
  final bool autoPasteSupported;

  const DesktopCaptureStatus({
    this.hotkey = 'Ctrl+Shift+Space',
    this.hotkeyMode = 'toggle',
    this.hotkeyRegistered = false,
    this.hotkeyError,
    this.displayServer = 'unknown',
    this.launchAtLogin = false,
    this.minimizeToTray = true,
    this.autoCopyOnComplete = true,
    this.autoPasteOnComplete = false,
    this.showOverlayPill = true,
    this.autoPasteSupported = true,
  });

  factory DesktopCaptureStatus.fromMap(Map<String, dynamic> map) {
    return DesktopCaptureStatus(
      hotkey: map['hotkey'] as String? ?? 'Ctrl+Shift+Space',
      hotkeyMode: map['hotkeyMode'] as String? ?? 'toggle',
      hotkeyRegistered: map['hotkeyRegistered'] as bool? ?? false,
      hotkeyError: map['hotkeyError'] as String?,
      displayServer: map['displayServer'] as String? ?? 'unknown',
      launchAtLogin: map['launchAtLogin'] as bool? ?? false,
      minimizeToTray: map['minimizeToTray'] as bool? ?? true,
      autoCopyOnComplete: map['autoCopyOnComplete'] as bool? ?? true,
      autoPasteOnComplete: map['autoPasteOnComplete'] as bool? ?? false,
      showOverlayPill: map['showOverlayPill'] as bool? ?? true,
      autoPasteSupported: map['autoPasteSupported'] as bool? ?? true,
    );
  }
}
