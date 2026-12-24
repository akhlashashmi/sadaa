import 'package:flutter_test/flutter_test.dart';
import 'package:local_echo/features/recordings/domain/entities/recording.dart';
import 'package:local_echo/features/recordings/domain/entities/recording_state.dart';

void main() {
  group('RecordingState state machine', () {
    test('parses valid names and defaults unknown strings to failed', () {
      expect(RecordingState.fromString('recording'), RecordingState.recording);
      expect(RecordingState.fromString('queued'), RecordingState.queued);
      expect(
        RecordingState.fromString('transcribing'),
        RecordingState.transcribing,
      );
      expect(RecordingState.fromString('completed'), RecordingState.completed);
      expect(RecordingState.fromString('unknown_state'), RecordingState.failed);
    });

    test('allows valid forward lifecycle transitions', () {
      expect(
        RecordingState.recording.canTransitionTo(RecordingState.recorded),
        isTrue,
      );
      expect(
        RecordingState.recorded.canTransitionTo(RecordingState.queued),
        isTrue,
      );
      expect(
        RecordingState.queued.canTransitionTo(RecordingState.transcribing),
        isTrue,
      );
      expect(
        RecordingState.transcribing.canTransitionTo(RecordingState.completed),
        isTrue,
      );
      expect(
        RecordingState.transcribing.canTransitionTo(RecordingState.queued),
        isTrue,
      );
      expect(
        RecordingState.transcribing.canTransitionTo(RecordingState.failed),
        isTrue,
      );
      expect(
        RecordingState.completed.canTransitionTo(RecordingState.queued),
        isTrue,
      );
      expect(
        RecordingState.failed.canTransitionTo(RecordingState.queued),
        isTrue,
      );
    });

    test('rejects invalid state jumps', () {
      expect(
        RecordingState.recording.canTransitionTo(RecordingState.completed),
        isFalse,
      );
      expect(
        RecordingState.recorded.canTransitionTo(RecordingState.transcribing),
        isFalse,
      );
      expect(
        RecordingState.queued.canTransitionTo(RecordingState.completed),
        isFalse,
      );
      expect(
        RecordingState.completed.canTransitionTo(RecordingState.recording),
        isFalse,
      );
    });

    test('exports clean Markdown from Recording entity', () {
      final rec = Recording(
        id: 'rec-123',
        audioPath: '/data/raw_rec-123.wav',
        durationMs: 4200,
        fileSizeBytes: 134444,
        createdAt: DateTime.utc(2026, 12, 22, 10, 0),
        updatedAt: DateTime.utc(2026, 12, 22, 10, 1),
        state: RecordingState.completed,
        modelId: 'base.en-q5_1',
        transcriptText: 'Buy coffee and schedule dentist.',
        primaryTag: 'reminder',
        tags: const ['reminder', 'shopping'],
      );

      final md = rec.toMarkdown();
      expect(md, contains('# Sadaa Recording'));
      expect(md, contains('rec-123'));
      expect(md, contains('4.2s'));
      expect(md, contains('#reminder #shopping'));
      expect(md, contains('Buy coffee and schedule dentist.'));
    });
  });
}
