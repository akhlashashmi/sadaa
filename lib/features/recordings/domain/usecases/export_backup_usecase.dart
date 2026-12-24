import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import '../../../../core/error/app_failure.dart';
import '../../../../core/result/result.dart';
import '../entities/recording.dart';
import '../repositories/recording_repository.dart';

class BackupExportArtifact {
  final String fileName;
  final List<int> zipBytes;
  final int recordingCount;

  const BackupExportArtifact({
    required this.fileName,
    required this.zipBytes,
    required this.recordingCount,
  });
}

class BackupModelBundleInput {
  final String id;
  final String fileName;
  final String localPath;
  final bool isMultiFile;
  final List<String> relativeFiles;

  const BackupModelBundleInput({
    required this.id,
    required this.fileName,
    required this.localPath,
    required this.isMultiFile,
    required this.relativeFiles,
  });
}

class BackupExportSummary {
  final String zipPath;
  final int recordingCount;
  final int modelCount;
  final int totalBytes;

  const BackupExportSummary({
    required this.zipPath,
    required this.recordingCount,
    required this.modelCount,
    required this.totalBytes,
  });
}

class BackupImportSummary {
  final List<Map<String, dynamic>> recordings;
  final int extractedModelFiles;
  final List<String> modelIds;

  const BackupImportSummary({
    required this.recordings,
    required this.extractedModelFiles,
    required this.modelIds,
  });
}

/// Pure Dart backup/restore engine supporting v1 (`local_echo_backup_v1`) and
/// v2 (`sadaa_backup_v2`) streaming ZIP archives with optional offline model weights.
class ExportBackupUseCase {
  final RecordingRepository _recordingRepository;

  const ExportBackupUseCase(this._recordingRepository);

  Future<Result<BackupExportArtifact, AppFailure>> execute({
    DateTime? timestamp,
  }) async {
    final recordingsResult = await _recordingRepository.getAllRecordings();
    return switch (recordingsResult) {
      Failure(:final error) => Failure(error),
      Success(:final value) => _buildArchive(value, timestamp ?? DateTime.now()),
    };
  }

  /// Pure static in-memory encoder kept for lightweight tests and JSON-only exports.
  static List<int> encodeBackupZip(List<Map<String, dynamic>> serializedItems) {
    final archive = Archive();

    final indexPayload = jsonEncode({
      'format': 'sadaa_backup_v2',
      'count': serializedItems.length,
      'recordings': serializedItems,
    });
    final indexBytes = utf8.encode(indexPayload);
    archive.addFile(
      ArchiveFile('recordings.json', indexBytes.length, indexBytes),
    );

    final combinedMarkdown = StringBuffer('# Sadaa Backup\n\n');
    for (final item in serializedItems) {
      final id = item['id'] as String;
      final markdown = item['markdown'] as String;
      final mdBytes = utf8.encode(markdown);
      archive.addFile(ArchiveFile('notes/$id.md', mdBytes.length, mdBytes));
      combinedMarkdown
        ..writeln(markdown)
        ..writeln('\n---\n');
    }

    final combinedBytes = utf8.encode(combinedMarkdown.toString());
    archive.addFile(
      ArchiveFile('ALL_TRANSCRIPTS.md', combinedBytes.length, combinedBytes),
    );

    return ZipEncoder().encode(archive);
  }

  /// Memory-safe streaming ZIP writer designed to run inside `Isolate.run()`.
  /// Model weights are stored uncompressed (`ZipFileEncoder.store`) so large
  /// GGML/ONNX files stream directly from disk with minimal CPU and RAM usage.
  static BackupExportSummary encodeBackupZipToFile({
    required String outputZipPath,
    required List<Map<String, dynamic>> serializedRecordings,
    required List<Map<String, dynamic>> modelBundles,
  }) {
    final outFile = File(outputZipPath);
    outFile.parent.createSync(recursive: true);
    if (outFile.existsSync()) {
      outFile.deleteSync();
    }

    final tempWorkDir = Directory('${outFile.parent.path}/.staging_${DateTime.now().microsecondsSinceEpoch}');
    tempWorkDir.createSync(recursive: true);

    final encoder = ZipFileEncoder();
    var exportedModels = 0;

    try {
      encoder.create(outputZipPath);

      // 1. Metadata index JSON
      final indexFile = File(p.join(tempWorkDir.path, 'recordings.json'));
      indexFile.writeAsStringSync(
        jsonEncode({
          'format': 'sadaa_backup_v2',
          'count': serializedRecordings.length,
          'modelsCount': modelBundles.length,
          'recordings': serializedRecordings,
        }),
      );
      encoder.addFileSync(indexFile, 'recordings.json');

      // 2. Markdown notes + combined index
      final combinedMarkdown = StringBuffer('# Sadaa Backup\n\n');
      for (final item in serializedRecordings) {
        final id = _safeName(item['id'] as String? ?? 'note');
        final markdown = item['markdown'] as String? ?? '';
        final noteFile = File(p.join(tempWorkDir.path, '$id.md'));
        noteFile.writeAsStringSync(markdown);
        encoder.addFileSync(noteFile, 'notes/$id.md');
        combinedMarkdown
          ..writeln(markdown)
          ..writeln('\n---\n');
      }
      final combinedFile = File(p.join(tempWorkDir.path, 'ALL_TRANSCRIPTS.md'));
      combinedFile.writeAsStringSync(combinedMarkdown.toString());
      encoder.addFileSync(combinedFile, 'ALL_TRANSCRIPTS.md');

      // 3. Optional downloaded speech models (stored directly from disk)
      final manifestEntries = <Map<String, dynamic>>[];
      for (final bundle in modelBundles) {
        final id = bundle['id'] as String? ?? '';
        final fileName = bundle['fileName'] as String? ?? '';
        final localPath = bundle['localPath'] as String? ?? '';
        final isMultiFile = bundle['isMultiFile'] as bool? ?? false;
        final relativeFiles = (bundle['relativeFiles'] as List<dynamic>?)
                ?.whereType<String>()
                .toList(growable: false) ??
            const <String>[];

        if (id.isEmpty || fileName.isEmpty || localPath.isEmpty) continue;

        final includedFiles = <String>[];
        if (!isMultiFile) {
          final modelFile = File(localPath);
          if (modelFile.existsSync() && modelFile.lengthSync() > 0) {
            final archivePath = 'models/$fileName';
            encoder.addFileSync(modelFile, archivePath, ZipFileEncoder.store);
            includedFiles.add(archivePath);
          }
        } else {
          final modelDir = Directory(localPath);
          if (modelDir.existsSync()) {
            for (final rel in relativeFiles) {
              final artifactFile = File(p.join(modelDir.path, rel));
              if (artifactFile.existsSync() && artifactFile.lengthSync() > 0) {
                final archivePath = 'models/$fileName/$rel';
                encoder.addFileSync(
                  artifactFile,
                  archivePath,
                  ZipFileEncoder.store,
                );
                includedFiles.add(archivePath);
              }
            }
          }
        }

        if (includedFiles.isNotEmpty) {
          exportedModels++;
          manifestEntries.add({
            'id': id,
            'fileName': fileName,
            'isMultiFile': isMultiFile,
            'files': includedFiles,
          });
        }
      }

      if (manifestEntries.isNotEmpty) {
        final manifestFile =
            File(p.join(tempWorkDir.path, 'models_manifest.json'));
        manifestFile.writeAsStringSync(
          jsonEncode({
            'version': 1,
            'models': manifestEntries,
          }),
        );
        encoder.addFileSync(manifestFile, 'models_manifest.json');
      }

      encoder.closeSync();

      return BackupExportSummary(
        zipPath: outputZipPath,
        recordingCount: serializedRecordings.length,
        modelCount: exportedModels,
        totalBytes: outFile.existsSync() ? outFile.lengthSync() : 0,
      );
    } catch (e) {
      try {
        encoder.closeSync();
      } catch (_) {}
      if (outFile.existsSync()) {
        try {
          outFile.deleteSync();
        } catch (_) {}
      }
      rethrow;
    } finally {
      if (tempWorkDir.existsSync()) {
        try {
          tempWorkDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// Memory-safe streaming ZIP importer designed to run inside `Isolate.run()`.
  /// Defends against Zip-Slip path traversal and writes model artifacts atomically.
  static BackupImportSummary importBackupZipFromFile({
    required String zipPath,
    required String modelsTargetDir,
  }) {
    final zipFile = File(zipPath);
    if (!zipFile.existsSync()) {
      throw const FormatException('Selected backup file does not exist.');
    }

    final targetRoot = Directory(modelsTargetDir);
    if (!targetRoot.existsSync()) {
      targetRoot.createSync(recursive: true);
    }
    final canonicalTargetRoot = p.normalize(targetRoot.absolute.path);

    final input = InputFileStream(zipPath);
    final importedRecordings = <Map<String, dynamic>>[];
    final importedModelIds = <String>{};
    var extractedModelFiles = 0;

    try {
      final archive = ZipDecoder().decodeStream(input);
      for (final entry in archive) {
        if (!entry.isFile) continue;
        final normalizedName = p.posix.normalize(entry.name.replaceAll('\\', '/'));
        if (normalizedName.startsWith('..') || normalizedName.startsWith('/')) {
          continue;
        }

        if (normalizedName == 'recordings.json') {
          final bytes = entry.content;
          final rawJson = utf8.decode(bytes);
          final decoded = jsonDecode(rawJson);
          if (decoded is Map<String, dynamic>) {
            final list = decoded['recordings'];
            if (list is List) {
              for (final item in list) {
                if (item is Map) {
                  importedRecordings.add(Map<String, dynamic>.from(item));
                }
              }
            }
          }
        } else if (normalizedName == 'models_manifest.json') {
          try {
            final decoded = jsonDecode(utf8.decode(entry.content));
            if (decoded is Map<String, dynamic>) {
              final list = decoded['models'];
              if (list is List) {
                for (final item in list) {
                  if (item is Map && item['id'] is String) {
                    importedModelIds.add(item['id'] as String);
                  }
                }
              }
            }
          } catch (_) {}
        } else if (normalizedName.startsWith('models/')) {
          final relInsideModels = normalizedName.substring('models/'.length);
          if (relInsideModels.isEmpty || relInsideModels.contains('..')) {
            continue;
          }
          final destPath = p.normalize(p.join(canonicalTargetRoot, relInsideModels));
          if (!p.isWithin(canonicalTargetRoot, destPath)) {
            continue;
          }

          final destFile = File(destPath);
          destFile.parent.createSync(recursive: true);
          final partFile = File('$destPath.part');
          final out = OutputFileStream(partFile.path);
          try {
            entry.writeContent(out);
          } finally {
            out.closeSync();
          }
          if (destFile.existsSync()) {
            destFile.deleteSync();
          }
          partFile.renameSync(destPath);
          extractedModelFiles++;
        }
      }
    } finally {
      input.closeSync();
    }

    if (importedRecordings.isEmpty && extractedModelFiles == 0) {
      throw const FormatException(
        'No Sadaa transcripts or models found in this ZIP file.',
      );
    }

    return BackupImportSummary(
      recordings: importedRecordings,
      extractedModelFiles: extractedModelFiles,
      modelIds: importedModelIds.toList(growable: false),
    );
  }

  static String _safeName(String input) {
    final cleaned = input.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return cleaned.isEmpty ? 'note' : cleaned;
  }

  Result<BackupExportArtifact, AppFailure> _buildArchive(
    List<Recording> recordings,
    DateTime now,
  ) {
    try {
      final serialized = recordings
          .map(
            (r) => <String, dynamic>{
              'id': r.id,
              'audioPath': r.audioPath,
              'durationMs': r.durationMs,
              'fileSizeBytes': r.fileSizeBytes,
              'createdAt': r.createdAt.toIso8601String(),
              'updatedAt': r.updatedAt.toIso8601String(),
              'state': r.state.name,
              'modelId': r.modelId,
              'transcriptText': r.transcriptText,
              'primaryTag': r.primaryTag,
              'tags': r.tags,
              'isPinned': r.isPinned,
              'markdown': r.toMarkdown(),
            },
          )
          .toList(growable: false);

      final zipBytes = encodeBackupZip(serialized);
      final stamp = now
          .toUtc()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      return Success(
        BackupExportArtifact(
          fileName: 'sadaa_backup_$stamp.zip',
          zipBytes: zipBytes,
          recordingCount: recordings.length,
        ),
      );
    } catch (e) {
      return Failure(StorageFailure('Failed to build backup archive', e));
    }
  }
}
