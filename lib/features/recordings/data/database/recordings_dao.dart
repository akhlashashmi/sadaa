import 'package:drift/drift.dart';

import 'app_database.dart';
import 'tables.dart';

part 'recordings_dao.g.dart';

class RecordingWithTags {
  final RecordingRow recording;
  final List<String> tags;

  const RecordingWithTags({
    required this.recording,
    required this.tags,
  });
}

@DriftAccessor(tables: [Recordings, RecordingTags, Models, AppSettings])
class RecordingsDao extends DatabaseAccessor<AppDatabase>
    with _$RecordingsDaoMixin {
  RecordingsDao(super.db);

  /// Streams recordings ordered by pinned first, then newest first.
  /// Joins tags cleanly for immediate rendering without N+1 UI flickers.
  Stream<List<RecordingWithTags>> watchRecordings({
    String? tagFilter,
    int? limit,
  }) {
    final normalizedFilter = tagFilter?.trim().toLowerCase();
    final hasFilter = normalizedFilter != null && normalizedFilter.isNotEmpty;

    if (!hasFilter) {
      final query = select(recordings)
        ..orderBy([
          (t) => OrderingTerm(expression: t.isPinned, mode: OrderingMode.desc),
          (t) => OrderingTerm(expression: t.createdAt, mode: OrderingMode.desc),
        ]);
      if (limit != null && limit > 0) {
        query.limit(limit);
      }
      return query.watch().asyncMap(_hydrateTags);
    }

    // Filtered paginated stream joining recording_tags so LIMIT applies accurately.
    final limitClause = (limit != null && limit > 0) ? 'LIMIT $limit' : '';
    return customSelect(
      '''
      SELECT DISTINCT r.* FROM recordings r
      LEFT JOIN recording_tags rt ON rt.recording_id = r.id
      WHERE LOWER(IFNULL(r.primary_tag, '')) = ?
         OR LOWER(IFNULL(rt.tag, '')) = ?
      ORDER BY r.is_pinned DESC, r.created_at DESC
      $limitClause
      ''',
      variables: [
        Variable.withString(normalizedFilter),
        Variable.withString(normalizedFilter),
      ],
      readsFrom: {recordings, recordingTags},
    ).watch().asyncMap((rows) async {
      final mapped = rows.map(_mapRawRecordingRow).toList(growable: false);
      return _hydrateTags(mapped);
    });
  }

  /// Streams total count of recordings (optionally scoped to a tag filter).
  Stream<int> watchRecordingsCount({String? tagFilter}) {
    final normalizedFilter = tagFilter?.trim().toLowerCase();
    final hasFilter = normalizedFilter != null && normalizedFilter.isNotEmpty;

    if (!hasFilter) {
      return customSelect(
        'SELECT COUNT(*) AS cnt FROM recordings',
        readsFrom: {recordings},
      ).watchSingle().map((row) => row.read<int>('cnt'));
    }

    return customSelect(
      '''
      SELECT COUNT(DISTINCT r.id) AS cnt FROM recordings r
      LEFT JOIN recording_tags rt ON rt.recording_id = r.id
      WHERE LOWER(IFNULL(r.primary_tag, '')) = ?
         OR LOWER(IFNULL(rt.tag, '')) = ?
      ''',
      variables: [
        Variable.withString(normalizedFilter),
        Variable.withString(normalizedFilter),
      ],
      readsFrom: {recordings, recordingTags},
    ).watchSingle().map((row) => row.read<int>('cnt'));
  }

  Future<List<RecordingWithTags>> _hydrateTags(List<RecordingRow> rows) async {
    if (rows.isEmpty) return const <RecordingWithTags>[];

    final ids = rows.map((r) => r.id).toList(growable: false);
    final tagRows = await (select(recordingTags)
          ..where((t) => t.recordingId.isIn(ids)))
        .get();

    final tagsById = <String, List<String>>{};
    for (final tagRow in tagRows) {
      tagsById.putIfAbsent(tagRow.recordingId, () => []).add(tagRow.tag);
    }

    return rows
        .map(
          (r) => RecordingWithTags(
            recording: r,
            tags: tagsById[r.id] ??
                (r.primaryTag != null ? [r.primaryTag!] : const []),
          ),
        )
        .toList(growable: false);
  }

  RecordingRow _mapRawRecordingRow(QueryRow row) {
    return RecordingRow(
      id: row.read<String>('id'),
      audioPath: row.read<String>('audio_path'),
      durationMs: row.read<int>('duration_ms'),
      fileSizeBytes: row.read<int>('file_size_bytes'),
      createdAt: row.read<int>('created_at'),
      updatedAt: row.read<int>('updated_at'),
      state: row.read<String>('state'),
      retryCount: row.read<int>('retry_count'),
      lastError: row.readNullable<String>('last_error'),
      modelId: row.readNullable<String>('model_id'),
      transcriptText: row.readNullable<String>('transcript_text'),
      primaryTag: row.readNullable<String>('primary_tag'),
      isPinned: row.read<int>('is_pinned') == 1,
    );
  }

  Stream<RecordingWithTags?> watchRecordingById(String id) {
    final query = select(recordings)..where((t) => t.id.equals(id));
    return query.watchSingleOrNull().asyncMap((row) async {
      if (row == null) return null;
      final tags = await _getTagsForRecording(id);
      return RecordingWithTags(
        recording: row,
        tags: tags.isNotEmpty
            ? tags
            : (row.primaryTag != null ? [row.primaryTag!] : const []),
      );
    });
  }

  Future<RecordingWithTags?> getRecordingById(String id) async {
    final row = await (select(recordings)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null) return null;
    final tags = await _getTagsForRecording(id);
    return RecordingWithTags(
      recording: row,
      tags: tags.isNotEmpty
          ? tags
          : (row.primaryTag != null ? [row.primaryTag!] : const []),
    );
  }

  Future<List<RecordingWithTags>> getAllRecordings() async {
    final rows = await (select(recordings)
          ..orderBy([
            (t) => OrderingTerm(expression: t.isPinned, mode: OrderingMode.desc),
            (t) =>
                OrderingTerm(expression: t.createdAt, mode: OrderingMode.desc),
          ]))
        .get();
    return _hydrateTags(rows);
  }

  /// Sanitizes user input into safe FTS5 prefix tokens to prevent syntax errors.
  static String buildFtsMatchQuery(String rawQuery) {
    final cleaned = rawQuery
        .replaceAll('"', ' ')
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}_\s-]', unicode: true), ' ')
        .trim();
    if (cleaned.isEmpty) return '';

    final tokens = cleaned
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .map((token) => '"${token.replaceAll('-', '')}"*')
        .where((token) => token != '""*');
    return tokens.join(' ');
  }

  /// Performs indexed FTS5 full-text search across transcript_text and tags.
  Future<List<RecordingWithTags>> searchFts(
    String rawQuery, {
    String? tagFilter,
    int limit = 50,
  }) async {
    final matchExpr = buildFtsMatchQuery(rawQuery);
    if (matchExpr.isEmpty) {
      final all = await getAllRecordings();
      if (tagFilter == null || tagFilter.trim().isEmpty) return all;
      final filter = tagFilter.trim().toLowerCase();
      return all
          .where(
            (i) =>
                i.recording.primaryTag?.toLowerCase() == filter ||
                i.tags.any((t) => t.toLowerCase() == filter),
          )
          .toList(growable: false);
    }

    final resultRows = await customSelect(
      '''
      SELECT r.* FROM recordings r
      INNER JOIN recordings_fts fts ON fts.recording_id = r.id
      WHERE recordings_fts MATCH ?
      ORDER BY r.is_pinned DESC, bm25(recordings_fts), r.created_at DESC
      LIMIT ?
      ''',
      variables: [
        Variable.withString(matchExpr),
        Variable.withInt(limit),
      ],
      readsFrom: {recordings},
    ).get();

    final mapped = await _hydrateTags(
      resultRows.map(_mapRawRecordingRow).toList(growable: false),
    );

    if (tagFilter == null || tagFilter.trim().isEmpty) return mapped;
    final filter = tagFilter.trim().toLowerCase();
    return mapped
        .where(
          (i) =>
              i.recording.primaryTag?.toLowerCase() == filter ||
              i.tags.any((t) => t.toLowerCase() == filter),
        )
        .toList(growable: false);
  }

  Future<void> upsertRecordingWithTags(
    RecordingsCompanion entry,
    List<String> tags,
  ) async {
    await transaction(() async {
      await _upsertSingleInTx(entry, tags);
    });
  }

  Future<void> upsertRecordingsBatch(
    List<({RecordingsCompanion entry, List<String> tags})> items,
  ) async {
    if (items.isEmpty) return;
    await transaction(() async {
      for (final item in items) {
        await _upsertSingleInTx(item.entry, item.tags);
      }
    });
  }

  Future<void> _upsertSingleInTx(
    RecordingsCompanion entry,
    List<String> tags,
  ) async {
    final existing = entry.id.present
        ? await (select(recordings)..where((t) => t.id.equals(entry.id.value)))
            .getSingleOrNull()
        : null;

    // Preserve user-owned `isPinned` flag when native spool sync updates an existing row.
    final effectiveEntry = existing != null && entry.isPinned.present
        ? entry.copyWith(isPinned: Value(existing.isPinned))
        : entry;

    await into(recordings).insertOnConflictUpdate(effectiveEntry);
    if (effectiveEntry.id.present) {
      await (delete(recordingTags)
            ..where((t) => t.recordingId.equals(effectiveEntry.id.value)))
          .go();
      for (final tag in tags.toSet()) {
        await into(recordingTags).insertOnConflictUpdate(
          RecordingTagsCompanion.insert(
            recordingId: effectiveEntry.id.value,
            tag: tag,
          ),
        );
      }
      if (effectiveEntry.state.present &&
          effectiveEntry.state.value == 'completed' &&
          effectiveEntry.transcriptText.present &&
          effectiveEntry.transcriptText.value != null) {
        final mergedTags = {
          if (effectiveEntry.primaryTag.present &&
              effectiveEntry.primaryTag.value != null)
            effectiveEntry.primaryTag.value!,
          ...tags,
        }.join(' ');
        await customStatement(
          'DELETE FROM recordings_fts WHERE recording_id = ?;',
          [effectiveEntry.id.value],
        );
        await customStatement(
          'INSERT INTO recordings_fts(recording_id, transcript_text, tags) VALUES (?, ?, ?);',
          [
            effectiveEntry.id.value,
            effectiveEntry.transcriptText.value!,
            mergedTags,
          ],
        );
      }
    }
  }

  Future<void> completeRecordingTranscription({
    required String id,
    required String transcriptText,
    required String modelId,
    required List<String> tags,
    String? primaryTag,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      await (update(recordings)..where((t) => t.id.equals(id))).write(
        RecordingsCompanion(
          state: const Value('completed'),
          transcriptText: Value(transcriptText),
          modelId: Value(modelId),
          primaryTag: Value(primaryTag),
          lastError: const Value(null),
          updatedAt: Value(nowMs),
        ),
      );

      await (delete(recordingTags)..where((t) => t.recordingId.equals(id)))
          .go();
      for (final tag in tags.toSet()) {
        await into(recordingTags).insertOnConflictUpdate(
          RecordingTagsCompanion.insert(recordingId: id, tag: tag),
        );
      }

      await customStatement(
        'DELETE FROM recordings_fts WHERE recording_id = ?;',
        [id],
      );
      await customStatement(
        'INSERT INTO recordings_fts(recording_id, transcript_text, tags) VALUES (?, ?, ?);',
        [id, transcriptText, tags.join(' ')],
      );
    });
  }

  Future<void> updateRecordingState({
    required String id,
    required String state,
    int? retryCount,
    String? lastError,
    bool clearError = false,
  }) async {
    await (update(recordings)..where((t) => t.id.equals(id))).write(
      RecordingsCompanion(
        state: Value(state),
        retryCount:
            retryCount != null ? Value(retryCount) : const Value.absent(),
        lastError: clearError
            ? const Value(null)
            : (lastError != null ? Value(lastError) : const Value.absent()),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
      ),
    );
  }

  Future<void> queueForRetranscription(String id) async {
    await (update(recordings)..where((t) => t.id.equals(id))).write(
      RecordingsCompanion(
        state: const Value('queued'),
        retryCount: const Value(0),
        lastError: const Value(null),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
      ),
    );
  }

  Future<void> togglePin(String id, bool isPinned) async {
    await (update(recordings)..where((t) => t.id.equals(id))).write(
      RecordingsCompanion(
        isPinned: Value(isPinned),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
      ),
    );
  }

  Future<void> deleteRecordingById(String id) async {
    await (delete(recordings)..where((t) => t.id.equals(id))).go();
  }

  Future<int> reconcileStuckRecordings() async {
    return (update(recordings)..where((t) => t.state.equals('transcribing')))
        .write(
      RecordingsCompanion(
        state: const Value('queued'),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
      ),
    );
  }

  // Models table accessors
  Stream<List<ModelRow>> watchModels() => select(models).watch();

  Future<List<ModelRow>> getModels() => select(models).get();

  Future<ModelRow?> getModelById(String id) =>
      (select(models)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<ModelRow?> getActiveModel() =>
      (select(models)..where((t) => t.isActive.equals(true))).getSingleOrNull();

  Future<void> upsertModel(ModelsCompanion model) =>
      into(models).insertOnConflictUpdate(model);

  Future<void> setActiveModel(String id) async {
    await transaction(() async {
      await update(models).write(const ModelsCompanion(isActive: Value(false)));
      await (update(models)..where((t) => t.id.equals(id))).write(
        const ModelsCompanion(isActive: Value(true)),
      );
      await into(appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: 'active_model_id', value: id),
      );
    });
  }

  // AppSettings table accessors
  Stream<List<AppSettingRow>> watchAllSettings() => select(appSettings).watch();

  Future<List<AppSettingRow>> getAllSettings() => select(appSettings).get();

  Future<String?> getSetting(String key) async {
    final row = await (select(appSettings)..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setSetting(String key, String value) =>
      into(appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: key, value: value),
      );

  Future<void> deleteSetting(String key) =>
      (delete(appSettings)..where((t) => t.key.equals(key))).go();

  Future<List<String>> _getTagsForRecording(String recordingId) async {
    final rows = await (select(recordingTags)
          ..where((t) => t.recordingId.equals(recordingId)))
        .get();
    return rows.map((r) => r.tag).toList(growable: false);
  }
}
