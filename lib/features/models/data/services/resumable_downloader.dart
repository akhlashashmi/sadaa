import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../../../../core/error/app_failure.dart';
import '../../../../core/result/result.dart';
import '../../domain/entities/whisper_model.dart';

/// Resumable HTTP Range downloader supporting both single-file GGML Whisper
/// artifacts and multi-file ONNX/ORT `sherpa-onnx` bundles, with background
/// Isolate SHA-256 verification and atomic `.part` promotion.
class ResumableDownloader {
  final Dio _dio;
  final Map<String, CancelToken> _activeTokens = {};

  ResumableDownloader({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(minutes: 10),
                followRedirects: true,
                maxRedirects: 8,
              ),
            );

  /// Computes SHA-256 of [filePath] in a background isolate via streaming reads
  /// so large model files never spike memory or block the UI isolate.
  static Future<String> computeSha256InIsolate(String filePath) {
    return Isolate.run(() async {
      final file = File(filePath);
      final digest = await sha256.bind(file.openRead()).first;
      return digest.toString().toLowerCase();
    });
  }

  /// Cancels an active download without deleting `.part` files so it can resume later.
  void pause(String modelId) {
    final token = _activeTokens.remove(modelId);
    if (token != null && !token.isCancelled) {
      token.cancel('paused_by_user');
    }
  }

  /// Downloads (or resumes) all artifacts for [model].
  /// - Single-file Whisper models write to [targetPath] (`.../ggml-*.bin`).
  /// - Multi-file ONNX/ORT models write into directory [targetPath] (`.../<modelId>/`).
  Stream<Result<ModelDownloadProgress, AppFailure>> download({
    required WhisperModel model,
    required String targetPath,
  }) async* {
    pause(model.id);

    final cancelToken = CancelToken();
    _activeTokens[model.id] = cancelToken;

    final artifacts = model.effectiveFiles;
    final isMultiFile = model.isMultiFile;
    final totalBytes = model.sizeBytes > 0
        ? model.sizeBytes
        : artifacts.fold<int>(0, (sum, a) => sum + a.sizeBytes);

    try {
      if (isMultiFile) {
        await Directory(targetPath).create(recursive: true);
      } else {
        await File(targetPath).parent.create(recursive: true);
      }

      int completedBytes = 0;

      // Pre-sum any already-verified files for seamless resume on multi-file models.
      final filePaths = <ModelFileArtifact, String>{};
      final alreadyVerified = <ModelFileArtifact, bool>{};
      for (final artifact in artifacts) {
        final destPath = isMultiFile ? p.join(targetPath, artifact.fileName) : targetPath;
        filePaths[artifact] = destPath;
        final destFile = File(destPath);
        final exists = isMultiFile &&
            await destFile.exists() &&
            (artifact.sizeBytes == 0 || await destFile.length() == artifact.sizeBytes);
        alreadyVerified[artifact] = exists;
        if (exists) {
          completedBytes += artifact.sizeBytes;
        }
      }

      for (var i = 0; i < artifacts.length; i++) {
        final artifact = artifacts[i];
        if (alreadyVerified[artifact] == true) continue;

        final destPath = filePaths[artifact]!;
        final partFile = File('$destPath.part');
        final finalFile = File(destPath);
        final fileLabel = isMultiFile
            ? '${artifact.fileName} (${i + 1}/${artifacts.length})'
            : null;

        int existingBytes = 0;
        if (await partFile.exists()) {
          existingBytes = await partFile.length();
          if (artifact.sizeBytes > 0 && existingBytes > artifact.sizeBytes) {
            await partFile.delete();
            existingBytes = 0;
          }
        }

        if (artifact.sizeBytes == 0 || existingBytes < artifact.sizeBytes) {
          yield Success(
            ModelDownloadProgress(
              modelId: model.id,
              phase: ModelDownloadPhase.downloading,
              receivedBytes: completedBytes + existingBytes,
              totalBytes: totalBytes,
              currentFileLabel: fileLabel,
            ),
          );

          final headers = <String, dynamic>{};
          if (existingBytes > 0) {
            headers['Range'] = 'bytes=$existingBytes-';
          }

          final response = await _dio.get<ResponseBody>(
            artifact.downloadUrl,
            options: Options(
              responseType: ResponseType.stream,
              headers: headers,
              validateStatus: (status) =>
                  status != null &&
                  (status == 200 || status == 206 || status == 416),
            ),
            cancelToken: cancelToken,
          );

          final statusCode = response.statusCode ?? 0;

          if (statusCode != 416) {
            final isResuming = statusCode == 206 && existingBytes > 0;
            if (!isResuming && existingBytes > 0) {
              existingBytes = 0;
            }

            final raf = await partFile.open(
              mode: isResuming ? FileMode.append : FileMode.write,
            );
            int receivedFileBytes = existingBytes;
            int lastEmittedGlobal = completedBytes + existingBytes;
            const emitThresholdBytes = 256 * 1024;

            try {
              final stream = response.data?.stream;
              if (stream == null) {
                throw DioException(
                  requestOptions: response.requestOptions,
                  message: 'Empty response stream from model server.',
                );
              }

              await for (final chunk in stream) {
                if (cancelToken.isCancelled) {
                  break;
                }
                await raf.writeFrom(chunk);
                receivedFileBytes += chunk.length;
                final globalReceived = completedBytes + receivedFileBytes;

                if (globalReceived - lastEmittedGlobal >= emitThresholdBytes ||
                    (totalBytes > 0 && globalReceived >= totalBytes)) {
                  lastEmittedGlobal = globalReceived;
                  yield Success(
                    ModelDownloadProgress(
                      modelId: model.id,
                      phase: ModelDownloadPhase.downloading,
                      receivedBytes: globalReceived,
                      totalBytes: totalBytes,
                      currentFileLabel: fileLabel,
                    ),
                  );
                }
              }
              await raf.flush();
            } finally {
              await raf.close();
            }

            if (cancelToken.isCancelled) {
              yield Success(
                ModelDownloadProgress(
                  modelId: model.id,
                  phase: ModelDownloadPhase.paused,
                  receivedBytes: completedBytes + receivedFileBytes,
                  totalBytes: totalBytes,
                  currentFileLabel: fileLabel,
                ),
              );
              return;
            }
          }
        }

        final completedFileSize = await partFile.length();
        yield Success(
          ModelDownloadProgress(
            modelId: model.id,
            phase: ModelDownloadPhase.verifying,
            receivedBytes: completedBytes + completedFileSize,
            totalBytes: totalBytes > 0 ? totalBytes : completedBytes + completedFileSize,
            currentFileLabel: fileLabel,
          ),
        );

        final actualDigest = await computeSha256InIsolate(partFile.path);
        final expectedDigest = artifact.sha256.trim().toLowerCase();

        if (expectedDigest.isNotEmpty && actualDigest != expectedDigest) {
          if (await partFile.exists()) {
            await partFile.delete();
          }
          yield Failure(
            ChecksumMismatchFailure(
              'SHA-256 verification failed for ${artifact.fileName} (${model.id}). '
              'Expected $expectedDigest, got $actualDigest.',
            ),
          );
          return;
        }

        // Atomic promotion only after exact SHA-256 match.
        if (await finalFile.exists()) {
          await finalFile.delete();
        }
        await partFile.rename(finalFile.path);

        completedBytes += artifact.sizeBytes > 0 ? artifact.sizeBytes : completedFileSize;
      }

      yield Success(
        ModelDownloadProgress(
          modelId: model.id,
          phase: ModelDownloadPhase.completed,
          receivedBytes: totalBytes > 0 ? totalBytes : completedBytes,
          totalBytes: totalBytes > 0 ? totalBytes : completedBytes,
        ),
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        final partial = await _sumPartialBytes(model, targetPath);
        yield Success(
          ModelDownloadProgress(
            modelId: model.id,
            phase: ModelDownloadPhase.paused,
            receivedBytes: partial,
            totalBytes: totalBytes,
          ),
        );
      } else {
        yield Failure(
          NetworkDownloadFailure(
            e.message ?? 'Network error while downloading ${model.displayName}.',
            e,
          ),
        );
      }
    } on FileSystemException catch (e) {
      yield Failure(
        StorageFailure('Storage error while saving ${model.fileName}.', e),
      );
    } catch (e) {
      yield Failure(
        NetworkDownloadFailure('Unexpected download error: $e', e),
      );
    } finally {
      if (identical(_activeTokens[model.id], cancelToken)) {
        _activeTokens.remove(model.id);
      }
    }
  }

  static Future<int> _sumPartialBytes(WhisperModel model, String targetPath) async {
    if (!model.isMultiFile) {
      final partFile = File('$targetPath.part');
      return await partFile.exists() ? await partFile.length() : 0;
    }
    int sum = 0;
    for (final artifact in model.effectiveFiles) {
      final finalPath = p.join(targetPath, artifact.fileName);
      final finalFile = File(finalPath);
      final partFile = File('$finalPath.part');
      if (await finalFile.exists()) {
        sum += await finalFile.length();
      } else if (await partFile.exists()) {
        sum += await partFile.length();
      }
    }
    return sum;
  }
}
