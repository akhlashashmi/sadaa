import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_echo/core/result/result.dart';
import 'package:local_echo/features/models/data/services/resumable_downloader.dart';
import 'package:local_echo/features/recordings/data/database/app_database.dart';
import 'package:local_echo/features/recordings/data/database/recordings_dao.dart';
import 'package:local_echo/features/recordings/data/repositories/recording_repository_impl.dart';
import 'package:local_echo/features/recordings/domain/entities/recording.dart';
import 'package:local_echo/features/recordings/domain/entities/recording_state.dart';
import 'package:local_echo/features/recordings/domain/usecases/export_backup_usecase.dart';

void main() {
  late AppDatabase db;
  late RecordingsDao dao;
  late RecordingRepositoryImpl repository;

  setUp(() {
    db = AppDatabase.forTesting();
    dao = db.recordingsDao;
    repository = RecordingRepositoryImpl(dao);
  });

  tearDown(() async {
    await db.close();
  });

  group('Drift AppDatabase + FTS5 + WAL reconciliation', () {
    test('reconciles stuck transcribing rows back to queued', () async {
      final now = DateTime.utc(2026, 12, 22, 10, 0);
      await repository.upsertRecording(
        Recording(
          id: 'stuck-1',
          audioPath: '/tmp/stuck-1.wav',
          durationMs: 2500,
          fileSizeBytes: 80044,
          createdAt: now,
          updatedAt: now,
          state: RecordingState.transcribing,
        ),
      );

      final result = await repository.reconcileStuckRecordings();
      expect(result, const Success<int, dynamic>(1));

      final loaded = await repository.getRecordingById('stuck-1');
      expect(loaded.valueOrNull?.state, RecordingState.queued);
    });

    test('indexes completed recordings in FTS5 and handles special characters',
        () async {
      final now = DateTime.utc(2026, 12, 22, 10, 0);
      await repository.upsertRecording(
        Recording(
          id: 'rec-1',
          audioPath: '/tmp/rec-1.wav',
          durationMs: 3000,
          fileSizeBytes: 96044,
          createdAt: now,
          updatedAt: now,
          state: RecordingState.queued,
        ),
      );

      await repository.completeTranscription(
        id: 'rec-1',
        transcriptText: 'Schedule dentist appointment and buy organic coffee.',
        modelId: 'base.en-q5_1',
        tags: const ['reminder', 'shopping'],
        primaryTag: 'reminder',
      );

      final dentistHits = await repository.searchRecordings('dent');
      expect(dentistHits.valueOrNull?.map((r) => r.id), ['rec-1']);

      final tagFiltered =
          await repository.searchRecordings('coffee', tagFilter: 'shopping');
      expect(tagFiltered.valueOrNull?.map((r) => r.id), ['rec-1']);

      final wrongTag =
          await repository.searchRecordings('coffee', tagFilter: 'idea');
      expect(wrongTag.valueOrNull, isEmpty);

      // Should not throw FTS5 syntax error on unbalanced quotes or operators.
      final crazyQuery = await repository.searchRecordings('"dentist* AND (OR');
      expect(crazyQuery.isSuccess, isTrue);
      expect(crazyQuery.valueOrNull?.map((r) => r.id), ['rec-1']);
    });

    test('cascades delete to recording_tags and recordings_fts', () async {
      final now = DateTime.utc(2026, 12, 22, 10, 0);
      await repository.upsertRecording(
        Recording(
          id: 'del-1',
          audioPath: '/tmp/does-not-exist.wav',
          durationMs: 1200,
          fileSizeBytes: 38444,
          createdAt: now,
          updatedAt: now,
          state: RecordingState.completed,
          transcriptText: 'Unique brainstorm xylophone concept.',
          primaryTag: 'idea',
          tags: const ['idea'],
        ),
      );

      expect(
        (await repository.searchRecordings('xylophone')).valueOrNull,
        hasLength(1),
      );

      await repository.deleteRecording('del-1', deleteAudioFile: false);

      expect(
        (await repository.searchRecordings('xylophone')).valueOrNull,
        isEmpty,
      );
      final remainingTags = await (dao.select(dao.recordingTags)
            ..where((t) => t.recordingId.equals('del-1')))
          .get();
      expect(remainingTags, isEmpty);
    });

    test('exports valid ZIP backup archive with JSON and Markdown notes',
        () async {
      final now = DateTime.utc(2026, 12, 22, 12, 0);
      await repository.upsertRecording(
        Recording(
          id: 'exp-1',
          audioPath: '/tmp/exp-1.wav',
          durationMs: 5000,
          fileSizeBytes: 160044,
          createdAt: now,
          updatedAt: now,
          state: RecordingState.completed,
          modelId: 'small.en-q5_1',
          transcriptText: 'Must follow up with design lead on Monday.',
          primaryTag: 'task',
          tags: const ['task'],
        ),
      );

      final useCase = ExportBackupUseCase(repository);
      final result = await useCase.execute(timestamp: now);
      expect(result.isSuccess, isTrue);

      final artifact = result.valueOrNull!;
      expect(artifact.recordingCount, 1);
      expect(artifact.fileName, endsWith('.zip'));

      final decoded = ZipDecoder().decodeBytes(artifact.zipBytes);
      final names = decoded.files.map((f) => f.name).toSet();
      expect(names, containsAll(['recordings.json', 'notes/exp-1.md', 'ALL_TRANSCRIPTS.md']));

      final jsonEntry = decoded.findFile('recordings.json')!;
      final parsed =
          jsonDecode(utf8.decode(jsonEntry.content as List<int>)) as Map<String, dynamic>;
      expect(parsed['count'], 1);
    });

    test('builds safe FTS5 match queries', () {
      expect(RecordingsDao.buildFtsMatchQuery('   '), '');
      expect(
        RecordingsDao.buildFtsMatchQuery('buy groceries'),
        '"buy"* "groceries"*',
      );
      expect(
        RecordingsDao.buildFtsMatchQuery('"to-do" : task!'),
        '"todo"* "task"*',
      );
    });

    test('paginates recordings and preserves pin flag on batch spool sync',
        () async {
      final baseTime = DateTime.utc(2026, 12, 22, 10, 0);
      final items = List.generate(
        25,
        (i) => Recording(
          id: 'page-${i.toString().padLeft(2, '0')}',
          audioPath: '/tmp/page-$i.wav',
          durationMs: 1000 + i * 100,
          fileSizeBytes: 32044,
          createdAt: baseTime.add(Duration(minutes: i)),
          updatedAt: baseTime.add(Duration(minutes: i)),
          state: RecordingState.completed,
          transcriptText: 'Note number $i',
          primaryTag: i.isEven ? 'task' : 'idea',
          tags: [i.isEven ? 'task' : 'idea'],
        ),
      );

      await repository.upsertRecordingsBatch(items);

      final count = await repository.watchRecordingsCount().first;
      expect(count, 25);

      final firstPage = await repository.watchRecordingsPage(limit: 20).first;
      expect(firstPage, hasLength(20));

      final secondPage = await repository.watchRecordingsPage(limit: 40).first;
      expect(secondPage, hasLength(25));

      final taskCount =
          await repository.watchRecordingsCount(tagFilter: 'task').first;
      expect(taskCount, 13);

      // Pin one record, then simulate native spool update with isPinned: false.
      await repository.togglePin('page-00', true);
      await repository.upsertRecordingsBatch([
        items.first.copyWith(
          transcriptText: 'Updated transcript from worker',
          isPinned: false,
        ),
      ]);

      final updated = await repository.getRecordingById('page-00');
      expect(updated.valueOrNull?.isPinned, isTrue);
      expect(
        updated.valueOrNull?.transcriptText,
        'Updated transcript from worker',
      );
    });
  });

  group('ResumableDownloader SHA-256 isolate', () {
    test('computes exact SHA-256 digest in background isolate', () async {
      final tempDir = await Directory.systemTemp.createTemp('local_echo_hash_');
      try {
        final file = File('${tempDir.path}/sample.bin');
        final bytes = utf8.encode('LocalEcho deterministic checksum payload');
        await file.writeAsBytes(bytes, flush: true);

        final expected = sha256.convert(bytes).toString().toLowerCase();
        final actual = await ResumableDownloader.computeSha256InIsolate(file.path);
        expect(actual, expected);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });

  group('Streaming v2 Backup Export & Import', () {
    test('exports transcripts and single/multi-file models and restores cleanly',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('sadaa_backup_test_');
      try {
        final singleModelFile = File('${tempDir.path}/ggml-tiny.bin');
        final singleBytes = List<int>.generate(2048, (i) => i % 256);
        await singleModelFile.writeAsBytes(singleBytes, flush: true);

        final onnxDir = Directory('${tempDir.path}/moonshine-test');
        await onnxDir.create(recursive: true);
        final onnxEnc = File('${onnxDir.path}/encoder.ort');
        final onnxTok = File('${onnxDir.path}/tokens.txt');
        await onnxEnc.writeAsBytes([1, 2, 3, 4, 5, 6], flush: true);
        await onnxTok.writeAsString('a 0\nb 1\n', flush: true);

        final sampleAudioFile = File('${tempDir.path}/raw_rec-backup-1.m4a');
        final sampleAudioBytes = List<int>.generate(512, (i) => (i * 7) % 256);
        await sampleAudioFile.writeAsBytes(sampleAudioBytes, flush: true);

        final outZip = '${tempDir.path}/sada_v2.zip';
        final exportSummary = ExportBackupUseCase.encodeBackupZipToFile(
          outputZipPath: outZip,
          serializedRecordings: [
            {
              'id': 'rec-backup-1',
              'audioPath': sampleAudioFile.path,
              'durationMs': 4200,
              'fileSizeBytes': sampleAudioBytes.length,
              'createdAt': '2026-12-23T10:00:00.000Z',
              'updatedAt': '2026-12-23T10:00:05.000Z',
              'state': 'completed',
              'modelId': 'tiny-q5_1',
              'transcriptText': 'Meet Ali at 5 PM',
              'primaryTag': 'reminder',
              'tags': ['reminder'],
              'isPinned': true,
              'markdown': '# Note\n\nMeet Ali at 5 PM',
            },
          ],
          modelBundles: [
            {
              'id': 'tiny-q5_1',
              'fileName': 'ggml-tiny.bin',
              'localPath': singleModelFile.path,
              'isMultiFile': false,
              'relativeFiles': ['ggml-tiny.bin'],
            },
            {
              'id': 'moonshine-test',
              'fileName': 'moonshine-test',
              'localPath': onnxDir.path,
              'isMultiFile': true,
              'relativeFiles': ['encoder.ort', 'tokens.txt'],
            },
          ],
          includeAudio: true,
        );

        expect(exportSummary.recordingCount, 1);
        expect(exportSummary.audioCount, 1);
        expect(exportSummary.modelCount, 2);
        expect(File(outZip).existsSync(), isTrue);

        final restoreModelsDir = '${tempDir.path}/restored_models';
        final restoreAudioDir = '${tempDir.path}/restored_audio';
        final importSummary = ExportBackupUseCase.importBackupZipFromFile(
          zipPath: outZip,
          modelsTargetDir: restoreModelsDir,
          audioTargetDir: restoreAudioDir,
        );

        expect(importSummary.recordings, hasLength(1));
        expect(importSummary.recordings.first['id'], 'rec-backup-1');
        expect(importSummary.extractedAudioFiles, 1);
        final audioArchiveKey =
            importSummary.recordings.first['audioArchivePath'] as String?;
        expect(audioArchiveKey, 'audio/rec-backup-1.m4a');
        final restoredAudioPath =
            importSummary.audioPathsByArchivePath[audioArchiveKey!];
        expect(restoredAudioPath, isNotNull);
        expect(await File(restoredAudioPath!).readAsBytes(), sampleAudioBytes);
        expect(importSummary.extractedModelFiles, 3);
        expect(importSummary.modelIds, containsAll(['tiny-q5_1', 'moonshine-test']));
        expect(
          await File('$restoreModelsDir/ggml-tiny.bin').readAsBytes(),
          singleBytes,
        );
        expect(
          await File('$restoreModelsDir/moonshine-test/encoder.ort').readAsBytes(),
          [1, 2, 3, 4, 5, 6],
        );
        expect(
          await File('$restoreModelsDir/moonshine-test/tokens.txt').readAsString(),
          'a 0\nb 1\n',
        );
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
