/// Strict ACID state machine for voice recordings per SRS Section 6.3.
enum RecordingState {
  recording,
  recorded,
  queued,
  transcribing,
  completed,
  failed;

  static RecordingState fromString(String value) =>
      RecordingState.values.firstWhere(
        (e) => e.name == value,
        orElse: () => RecordingState.failed,
      );

  /// Valid deterministic forward transitions enforcing state-machine integrity.
  bool canTransitionTo(RecordingState next) => switch (this) {
        RecordingState.recording =>
          next == RecordingState.recorded || next == RecordingState.failed,
        RecordingState.recorded =>
          next == RecordingState.queued || next == RecordingState.failed,
        RecordingState.queued =>
          next == RecordingState.transcribing || next == RecordingState.failed,
        RecordingState.transcribing => next == RecordingState.completed ||
            next == RecordingState.queued ||
            next == RecordingState.failed,
        RecordingState.completed => next == RecordingState.queued,
        RecordingState.failed => next == RecordingState.queued,
      };

  String get displayLabel => switch (this) {
        RecordingState.recording => 'Recording',
        RecordingState.recorded => 'Recorded',
        RecordingState.queued => 'Queued',
        RecordingState.transcribing => 'Transcribing',
        RecordingState.completed => 'Completed',
        RecordingState.failed => 'Failed',
      };

  bool get isTerminal =>
      this == RecordingState.completed || this == RecordingState.failed;
}
