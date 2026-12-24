import 'recording_state.dart';

/// Pure Dart Domain Entity representing a captured voice memo and its transcript.
class Recording {
  final String id;
  final String audioPath;
  final int durationMs;
  final int fileSizeBytes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final RecordingState state;
  final int retryCount;
  final String? lastError;
  final String? modelId;
  final String? transcriptText;
  final String? primaryTag;
  final List<String> tags;
  final bool isPinned;

  const Recording({
    required this.id,
    required this.audioPath,
    required this.durationMs,
    required this.fileSizeBytes,
    required this.createdAt,
    required this.updatedAt,
    required this.state,
    this.retryCount = 0,
    this.lastError,
    this.modelId,
    this.transcriptText,
    this.primaryTag,
    this.tags = const [],
    this.isPinned = false,
  });

  bool get hasTranscript =>
      transcriptText != null && transcriptText!.trim().isNotEmpty;

  String get titleSnippet {
    if (hasTranscript) {
      final cleaned = transcriptText!.trim().replaceAll(RegExp(r'\s+'), ' ');
      return cleaned.length > 72 ? '${cleaned.substring(0, 72)}…' : cleaned;
    }
    return switch (state) {
      RecordingState.recording => 'Capturing audio…',
      RecordingState.recorded => 'Finalizing capture…',
      RecordingState.queued => 'Queued for offline transcription',
      RecordingState.transcribing => 'Transcribing locally with Whisper…',
      RecordingState.completed => 'Empty transcript',
      RecordingState.failed => lastError ?? 'Transcription failed',
    };
  }

  /// Renders a clean Markdown document suitable for copy/share or `.zip` export.
  String toMarkdown() {
    final buffer = StringBuffer()
      ..writeln('# Sadaa Recording')
      ..writeln()
      ..writeln('- **ID:** `$id`')
      ..writeln('- **Created:** ${createdAt.toIso8601String()}')
      ..writeln('- **Duration:** ${(durationMs / 1000).toStringAsFixed(1)}s')
      ..writeln('- **Status:** ${state.displayLabel}');
    if (modelId != null && modelId!.isNotEmpty) {
      buffer.writeln('- **Model:** `$modelId`');
    }
    if (tags.isNotEmpty) {
      buffer.writeln('- **Tags:** ${tags.map((t) => '#$t').join(' ')}');
    } else if (primaryTag != null && primaryTag!.isNotEmpty) {
      buffer.writeln('- **Tags:** #$primaryTag');
    }
    buffer
      ..writeln()
      ..writeln('## Transcript')
      ..writeln()
      ..writeln(hasTranscript ? transcriptText!.trim() : '_No transcript available._');
    return buffer.toString();
  }

  Recording copyWith({
    String? id,
    String? audioPath,
    int? durationMs,
    int? fileSizeBytes,
    DateTime? createdAt,
    DateTime? updatedAt,
    RecordingState? state,
    int? retryCount,
    String? lastError,
    bool clearLastError = false,
    String? modelId,
    String? transcriptText,
    String? primaryTag,
    bool clearPrimaryTag = false,
    List<String>? tags,
    bool? isPinned,
  }) {
    return Recording(
      id: id ?? this.id,
      audioPath: audioPath ?? this.audioPath,
      durationMs: durationMs ?? this.durationMs,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      state: state ?? this.state,
      retryCount: retryCount ?? this.retryCount,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      modelId: modelId ?? this.modelId,
      transcriptText: transcriptText ?? this.transcriptText,
      primaryTag: clearPrimaryTag ? null : (primaryTag ?? this.primaryTag),
      tags: tags ?? this.tags,
      isPinned: isPinned ?? this.isPinned,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Recording &&
          other.id == id &&
          other.audioPath == audioPath &&
          other.durationMs == durationMs &&
          other.fileSizeBytes == fileSizeBytes &&
          other.updatedAt == updatedAt &&
          other.state == state &&
          other.retryCount == retryCount &&
          other.lastError == lastError &&
          other.modelId == modelId &&
          other.transcriptText == transcriptText &&
          other.primaryTag == primaryTag &&
          other.isPinned == isPinned);

  @override
  int get hashCode => Object.hash(
        id,
        audioPath,
        durationMs,
        fileSizeBytes,
        updatedAt,
        state,
        retryCount,
        lastError,
        modelId,
        transcriptText,
        primaryTag,
        isPinned,
      );
}
