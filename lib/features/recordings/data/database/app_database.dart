import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../../core/constants/app_constants.dart';
import 'recordings_dao.dart';
import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [Recordings, RecordingTags, Models, AppSettings],
  daos: [RecordingsDao],
)
class AppDatabase extends _$AppDatabase {
  final String? databaseFilePath;

  AppDatabase([QueryExecutor? executor, this.databaseFilePath])
      : super(executor ?? _openConnection());

  /// Opens an in-memory database strictly for unit and integration tests.
  factory AppDatabase.forTesting() {
    return AppDatabase(NativeDatabase.memory());
  }

  /// Resolves the canonical SQLite file path owned exclusively by Drift.
  /// On desktop, uses AppSupport (`%APPDATA%` / `~/.local/share`) instead of
  /// `Documents/` so cloud sync tools (e.g., OneDrive) never lock WAL/SHM files.
  static Future<String> resolveDatabasePath() async {
    final dir = (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS))
        ? await getApplicationSupportDirectory()
        : await getApplicationDocumentsDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return p.join(dir.path, AppConstants.databaseFileName);
  }

  static LazyDatabase _openConnection() {
    return LazyDatabase(() async {
      final path = await resolveDatabasePath();
      final file = File(path);
      return NativeDatabase.createInBackground(file);
    });
  }

  /// Verifies database integrity on startup and automatically quarantines & recreates
  /// a corrupted SQLite file (e.g., from legacy builds) without crashing or losing
  /// downloaded Whisper `.bin` model files stored outside SQLite.
  static Future<AppDatabase> openHealthy() async {
    final path = await resolveDatabasePath();
    final file = File(path);

    if (await file.exists()) {
      final candidate = AppDatabase(NativeDatabase.createInBackground(file), path);
      try {
        final rows = await candidate.customSelect('PRAGMA quick_check;').get();
        final status =
            rows.isNotEmpty ? rows.first.data.values.first?.toString() : null;
        if (status != null && status.toLowerCase() == 'ok') {
          return candidate;
        }
        debugPrint('LocalEcho DB integrity check returned: $status. Repairing.');
      } catch (e) {
        debugPrint('LocalEcho DB integrity check failed: $e. Repairing.');
      }

      try {
        await candidate.close();
      } catch (_) {}

      await deleteDatabaseArtifacts(file);
    }

    return AppDatabase(NativeDatabase.createInBackground(file), path);
  }

  /// Deletes `.sqlite`, `-wal`, and `-shm` artifacts so a fresh DB can initialize cleanly.
  static Future<void> deleteDatabaseArtifacts(File dbFile) async {
    for (final suffix in const ['', '-wal', '-shm', '-journal']) {
      final f = File('${dbFile.path}$suffix');
      try {
        if (await f.exists()) {
          await f.delete();
        }
      } catch (_) {}
    }
  }

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
          await _ensureFts5AndTriggers();
        },
        beforeOpen: (OpeningDetails details) async {
          await customStatement('PRAGMA journal_mode = WAL;');
          await customStatement('PRAGMA busy_timeout = 5000;');
          await customStatement('PRAGMA foreign_keys = ON;');

          await _ensureFts5AndTriggers();

          // Startup Reconciliation: recover rows interrupted mid-transcription.
          await customStatement(
            "UPDATE recordings SET state = 'queued' WHERE state = 'transcribing';",
          );
        },
      );

  Future<void> _ensureFts5AndTriggers() async {
    await customStatement('''
      CREATE VIRTUAL TABLE IF NOT EXISTS recordings_fts USING fts5(
          recording_id UNINDEXED,
          transcript_text,
          tags,
          tokenize = 'unicode61 remove_diacritics 2'
      );
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_recordings_fts_upsert
      AFTER UPDATE OF transcript_text, primary_tag ON recordings
      WHEN new.state = 'completed' AND new.transcript_text IS NOT NULL
      BEGIN
          DELETE FROM recordings_fts WHERE recording_id = new.id;
          INSERT INTO recordings_fts(recording_id, transcript_text, tags)
          VALUES (new.id, new.transcript_text, IFNULL(new.primary_tag, ''));
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_recordings_fts_delete
      AFTER DELETE ON recordings
      BEGIN
          DELETE FROM recordings_fts WHERE recording_id = old.id;
      END;
    ''');
  }
}
