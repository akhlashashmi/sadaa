import 'package:flutter_test/flutter_test.dart';
import 'package:local_echo/features/hardware/domain/entities/device_profile.dart';
import 'package:local_echo/features/hardware/domain/usecases/select_optimal_model_usecase.dart';
import 'package:local_echo/features/models/domain/entities/whisper_model.dart';

void main() {
  final sha256Pattern = RegExp(r'^[0-9a-f]{64}$');

  group('Multi-engine model catalog integrity', () {
    test('contains unique IDs across all engines', () {
      final ids = WhisperModel.catalog.map((m) => m.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(WhisperModel.catalog.length, greaterThanOrEqualTo(20));

      final engines = WhisperModel.catalog.map((m) => m.engine).toSet();
      expect(engines, containsAll(ModelEngine.values));
    });

    test('every artifact uses HTTPS, valid SHA-256, and matches total sizeBytes',
        () {
      for (final model in WhisperModel.catalog) {
        expect(model.downloadUrl, startsWith('https://'), reason: model.id);
        expect(model.sizeBytes, greaterThan(0), reason: model.id);
        expect(
          sha256Pattern.hasMatch(model.sha256),
          isTrue,
          reason: 'Invalid top-level sha256 for ${model.id}',
        );

        final files = model.effectiveFiles;
        expect(files, isNotEmpty, reason: model.id);
        final sum = files.fold<int>(0, (acc, f) => acc + f.sizeBytes);
        expect(
          sum,
          model.sizeBytes,
          reason: 'File byte sum mismatch for ${model.id}',
        );

        if (model.engine.isDirectoryBundle) {
          expect(model.isMultiFile, isTrue, reason: model.id);
          final hasTokens = files.any((f) => f.fileName == 'tokens.txt');
          expect(hasTokens, isTrue, reason: 'Missing tokens.txt in ${model.id}');
        } else {
          expect(model.isMultiFile, isFalse, reason: model.id);
          expect(model.fileName, endsWith('.bin'), reason: model.id);
        }

        for (final file in files) {
          expect(file.downloadUrl, startsWith('https://'),
              reason: '${model.id}/${file.fileName}');
          expect(file.sizeBytes, greaterThan(0),
              reason: '${model.id}/${file.fileName}');
          expect(
            sha256Pattern.hasMatch(file.sha256),
            isTrue,
            reason: 'Invalid sha256 for ${model.id}/${file.fileName}',
          );
        }
      }
    });

    test('all device-tier recommendations resolve to existing catalog models',
        () {
      const useCase = SelectOptimalModelUseCase();
      const profiles = [
        DeviceProfile(
          isArm64: false,
          totalRamMb: 2048,
          cpuCores: 4,
          hasNeon: true,
          hasFp16: false,
          hasDotProd: false,
          socModel: 'armv7',
        ),
        DeviceProfile(
          isArm64: true,
          totalRamMb: 3072,
          cpuCores: 8,
          hasNeon: true,
          hasFp16: false,
          hasDotProd: false,
          socModel: 'entry-arm64',
        ),
        DeviceProfile(
          isArm64: true,
          totalRamMb: 6144,
          cpuCores: 8,
          hasNeon: true,
          hasFp16: true,
          hasDotProd: false,
          socModel: 'mid-arm64',
        ),
        DeviceProfile(
          isArm64: true,
          totalRamMb: 12288,
          cpuCores: 8,
          hasNeon: true,
          hasFp16: true,
          hasDotProd: true,
          socModel: 'flagship-arm64',
        ),
      ];

      for (final profile in profiles) {
        final rec = useCase.execute(profile);
        for (final id in rec.allRecommendedIds) {
          expect(
            WhisperModel.findById(id),
            isNotNull,
            reason: 'Missing recommended model $id for ${profile.socModel}',
          );
        }
      }
    });
  });
}
