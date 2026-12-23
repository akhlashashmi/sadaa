import '../../../hardware/domain/usecases/select_optimal_model_usecase.dart';

/// Native speech-to-text inference engine backing a catalog model.
enum ModelEngine {
  whisperCpp,
  moonshine,
  parakeetTdt,
  zipformer,
  senseVoice,
  omnilingual;

  /// Key passed over MethodChannel to `WorkScheduler` / `SherpaOnnxEngine`.
  String get nativeKey => switch (this) {
        ModelEngine.whisperCpp => 'whisper_cpp',
        ModelEngine.moonshine => 'moonshine',
        ModelEngine.parakeetTdt => 'parakeet_tdt',
        ModelEngine.zipformer => 'zipformer',
        ModelEngine.senseVoice => 'sense_voice',
        ModelEngine.omnilingual => 'omnilingual',
      };

  /// Concise UI label for cards and filter chips.
  String get shortLabel => switch (this) {
        ModelEngine.whisperCpp => 'Whisper',
        ModelEngine.moonshine => 'Moonshine',
        ModelEngine.parakeetTdt => 'Parakeet',
        ModelEngine.zipformer => 'Zipformer',
        ModelEngine.senseVoice => 'SenseVoice',
        ModelEngine.omnilingual => 'Omnilingual',
      };

  String get displayLabel => switch (this) {
        ModelEngine.whisperCpp => 'Whisper.cpp',
        ModelEngine.moonshine => 'Moonshine ONNX',
        ModelEngine.parakeetTdt => 'NVIDIA Parakeet TDT',
        ModelEngine.zipformer => 'Zipformer ONNX',
        ModelEngine.senseVoice => 'SenseVoice ONNX',
        ModelEngine.omnilingual => 'Meta Omnilingual CTC',
      };

  /// Whether this engine downloads as a multi-file directory bundle (vs a single `.bin`).
  bool get isDirectoryBundle => this != ModelEngine.whisperCpp;
}

/// Individual downloadable file artifact within a single- or multi-file speech model.
class ModelFileArtifact {
  final String fileName;
  final String downloadUrl;
  final int sizeBytes;
  final String sha256;

  const ModelFileArtifact({
    required this.fileName,
    required this.downloadUrl,
    required this.sizeBytes,
    required this.sha256,
  });
}

/// Pure Dart representation of an on-device Android speech-to-text model
/// (GGML `whisper.cpp` or ONNX/ORT `sherpa-onnx`).
class WhisperModel {
  final String id;
  final String displayName;
  final String fileName;
  final int sizeBytes;
  final String sha256;
  final String downloadUrl;
  final String? localPath;
  final bool isDownloaded;
  final bool isActive;
  final HardwareTier targetTier;
  final String quantization;
  final String targetRtf;
  final bool supportsUrdu;
  final String urduAccuracyLabel;
  final ModelEngine engine;
  final String languagesLabel;
  final int minRamMb;
  final List<ModelFileArtifact> files;

  const WhisperModel({
    required this.id,
    required this.displayName,
    required this.fileName,
    required this.sizeBytes,
    required this.sha256,
    required this.downloadUrl,
    this.localPath,
    this.isDownloaded = false,
    this.isActive = false,
    required this.targetTier,
    required this.quantization,
    required this.targetRtf,
    this.supportsUrdu = true,
    this.urduAccuracyLabel = 'UR + EN',
    this.engine = ModelEngine.whisperCpp,
    this.languagesLabel = 'UR + EN (99 langs)',
    this.minRamMb = 2048,
    this.files = const [],
  });

  double get sizeMb => sizeBytes / (1024 * 1024);

  /// True if the model is stored as a directory containing multiple ONNX/ORT files.
  bool get isMultiFile => engine.isDirectoryBundle && files.isNotEmpty;

  /// Effective file list (falls back to single-file artifact for GGML Whisper models).
  List<ModelFileArtifact> get effectiveFiles => files.isNotEmpty
      ? files
      : [
          ModelFileArtifact(
            fileName: fileName,
            downloadUrl: downloadUrl,
            sizeBytes: sizeBytes,
            sha256: sha256,
          ),
        ];

  WhisperModel copyWith({
    String? id,
    String? displayName,
    String? fileName,
    int? sizeBytes,
    String? sha256,
    String? downloadUrl,
    String? localPath,
    bool clearLocalPath = false,
    bool? isDownloaded,
    bool? isActive,
    HardwareTier? targetTier,
    String? quantization,
    String? targetRtf,
    bool? supportsUrdu,
    String? urduAccuracyLabel,
    ModelEngine? engine,
    String? languagesLabel,
    int? minRamMb,
    List<ModelFileArtifact>? files,
  }) {
    return WhisperModel(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      fileName: fileName ?? this.fileName,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      sha256: sha256 ?? this.sha256,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      localPath: clearLocalPath ? null : (localPath ?? this.localPath),
      isDownloaded: isDownloaded ?? this.isDownloaded,
      isActive: isActive ?? this.isActive,
      targetTier: targetTier ?? this.targetTier,
      quantization: quantization ?? this.quantization,
      targetRtf: targetRtf ?? this.targetRtf,
      supportsUrdu: supportsUrdu ?? this.supportsUrdu,
      urduAccuracyLabel: urduAccuracyLabel ?? this.urduAccuracyLabel,
      engine: engine ?? this.engine,
      languagesLabel: languagesLabel ?? this.languagesLabel,
      minRamMb: minRamMb ?? this.minRamMb,
      files: files ?? this.files,
    );
  }

  /// Verified multi-engine Android on-device STT catalog.
  /// Every URL, byte size, and SHA-256 digest was verified directly from Hugging Face.
  static const List<WhisperModel> catalog = [
    // ── Whisper.cpp Multilingual (Best for Urdu + English) ────────────────────
    WhisperModel(
      id: 'tiny-q5_1',
      displayName: 'Whisper Tiny · UR + EN',
      fileName: 'ggml-tiny-q5_1.bin',
      sizeBytes: 32152673,
      sha256:
          '818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7',
      downloadUrl:
          'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny-q5_1.bin',
      targetTier: HardwareTier.lowEnd,
      quantization: 'Q5_1',
      targetRtf: 'Fastest UR + EN',
      supportsUrdu: true,
      urduAccuracyLabel: 'Basic UR',
      engine: ModelEngine.whisperCpp,
      languagesLabel: 'UR + EN · 99 langs',
      minRamMb: 2048,
    ),
    WhisperModel(
      id: 'base-q5_1',
      displayName: 'Whisper Base · UR + EN',
      fileName: 'ggml-base-q5_1.bin',
      sizeBytes: 59707625,
      sha256:
          '422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898',
      downloadUrl:
          'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base-q5_1.bin',
      targetTier: HardwareTier.lowEnd,
      quantization: 'Q5_1',
      targetRtf: 'Good UR · Fast',
      supportsUrdu: true,
      urduAccuracyLabel: 'Good UR',
      engine: ModelEngine.whisperCpp,
      languagesLabel: 'UR + EN · 99 langs',
      minRamMb: 2048,
    ),
    WhisperModel(
      id: 'small-q5_1',
      displayName: 'Whisper Small · UR + EN',
      fileName: 'ggml-small-q5_1.bin',
      sizeBytes: 190085487,
      sha256:
          'ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb',
      downloadUrl:
          'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small-q5_1.bin',
      targetTier: HardwareTier.midRange,
      quantization: 'Q5_1',
      targetRtf: 'High UR Accuracy',
      supportsUrdu: true,
      urduAccuracyLabel: 'High UR',
      engine: ModelEngine.whisperCpp,
      languagesLabel: 'UR + EN · 99 langs',
      minRamMb: 4096,
    ),
    WhisperModel(
      id: 'medium-q5_0',
      displayName: 'Whisper Medium · UR + EN',
      fileName: 'ggml-medium-q5_0.bin',
      sizeBytes: 539212467,
      sha256:
          '19fea4b380c3a618ec4723c3eef2eb785ffba0d0538cf43f8f235e7b3b34220f',
      downloadUrl:
          'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-medium-q5_0.bin',
      targetTier: HardwareTier.flagship,
      quantization: 'Q5_0',
      targetRtf: 'Very High UR',
      supportsUrdu: true,
      urduAccuracyLabel: 'Very High UR',
      engine: ModelEngine.whisperCpp,
      languagesLabel: 'UR + EN · 99 langs',
      minRamMb: 6144,
    ),
    WhisperModel(
      id: 'large-v3-turbo-q5_0',
      displayName: 'Large v3 Turbo · Best UR + EN',
      fileName: 'ggml-large-v3-turbo-q5_0.bin',
      sizeBytes: 574041195,
      sha256:
          '394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2',
      downloadUrl:
          'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin',
      targetTier: HardwareTier.flagship,
      quantization: 'Q5_0',
      targetRtf: 'Best UR · Fast Turbo',
      supportsUrdu: true,
      urduAccuracyLabel: 'Best UR',
      engine: ModelEngine.whisperCpp,
      languagesLabel: 'UR + EN · 99 langs',
      minRamMb: 6144,
    ),
    WhisperModel(
      id: 'large-v3-turbo-q8_0',
      displayName: 'Large v3 Turbo Q8 · Studio UR',
      fileName: 'ggml-large-v3-turbo-q8_0.bin',
      sizeBytes: 874188075,
      sha256:
          '317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1',
      downloadUrl:
          'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q8_0.bin',
      targetTier: HardwareTier.flagship,
      quantization: 'Q8_0',
      targetRtf: 'Max Q8 Precision',
      supportsUrdu: true,
      urduAccuracyLabel: 'Studio UR',
      engine: ModelEngine.whisperCpp,
      languagesLabel: 'UR + EN · 99 langs',
      minRamMb: 8192,
    ),
    WhisperModel(
      id: 'large-v3-q5_0',
      displayName: 'Whisper Large v3 · Max UR',
      fileName: 'ggml-large-v3-q5_0.bin',
      sizeBytes: 1081140203,
      sha256:
          'd75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1',
      downloadUrl:
          'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-q5_0.bin',
      targetTier: HardwareTier.flagship,
      quantization: 'Q5_0',
      targetRtf: 'Heaviest · Max Accuracy',
      supportsUrdu: true,
      urduAccuracyLabel: 'Max UR',
      engine: ModelEngine.whisperCpp,
      languagesLabel: 'UR + EN · 99 langs',
      minRamMb: 8192,
    ),

    // ── Whisper.cpp English-Only (Faster English) ─────────────────────────────
    WhisperModel(
      id: 'tiny.en-q5_1',
      displayName: 'Whisper Tiny · EN Only',
      fileName: 'ggml-tiny.en-q5_1.bin',
      sizeBytes: 32166155,
      sha256:
          'c77c5766f1cef09b6b7d47f21b546cbddd4157886b3b5d6d4f709e91e66c7c2b',
      downloadUrl:
          'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.en-q5_1.bin',
      targetTier: HardwareTier.lowEnd,
      quantization: 'Q5_1',
      targetRtf: 'Ultra-Light EN',
      supportsUrdu: false,
      urduAccuracyLabel: 'EN only',
      engine: ModelEngine.whisperCpp,
      languagesLabel: 'English only',
      minRamMb: 2048,
    ),
    WhisperModel(
      id: 'base.en-q5_1',
      displayName: 'Whisper Base · EN Only',
      fileName: 'ggml-base.en-q5_1.bin',
      sizeBytes: 59721011,
      sha256:
          '4baf70dd0d7c4247ba2b81fafd9c01005ac77c2f9ef064e00dcf195d0e2fdd2f',
      downloadUrl:
          'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en-q5_1.bin',
      targetTier: HardwareTier.lowEnd,
      quantization: 'Q5_1',
      targetRtf: 'Fast EN · Accurate',
      supportsUrdu: false,
      urduAccuracyLabel: 'EN only',
      engine: ModelEngine.whisperCpp,
      languagesLabel: 'English only',
      minRamMb: 2048,
    ),
    WhisperModel(
      id: 'small.en-q5_1',
      displayName: 'Whisper Small · EN Only',
      fileName: 'ggml-small.en-q5_1.bin',
      sizeBytes: 190098681,
      sha256:
          'bfdff4894dcb76bbf647d56263ea2a96645423f1669176f4844a1bf8e478ad30',
      downloadUrl:
          'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en-q5_1.bin',
      targetTier: HardwareTier.midRange,
      quantization: 'Q5_1',
      targetRtf: 'High EN Accuracy',
      supportsUrdu: false,
      urduAccuracyLabel: 'EN only',
      engine: ModelEngine.whisperCpp,
      languagesLabel: 'English only',
      minRamMb: 4096,
    ),

    // ── Moonshine v2 & v1 (ONNX/ORT — Ultra-Fast Edge Architecture) ───────────
    WhisperModel(
      id: 'moonshine-v2-tiny-en',
      displayName: 'Moonshine v2 Tiny · EN',
      fileName: 'moonshine-v2-tiny-en',
      sizeBytes: 44243206,
      sha256:
          '94e90a4654fc45cdfedb77c4c08e1739f48862998e58fada384b25118134f221',
      downloadUrl:
          'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-tiny-en-quantized-2026-02-27/resolve/main/encoder_model.ort',
      targetTier: HardwareTier.lowEnd,
      quantization: 'ORT INT8',
      targetRtf: 'Ultra-Fast · 5× Whisper',
      supportsUrdu: false,
      urduAccuracyLabel: 'EN only',
      engine: ModelEngine.moonshine,
      languagesLabel: 'English only',
      minRamMb: 2048,
      files: [
        ModelFileArtifact(
          fileName: 'encoder_model.ort',
          downloadUrl:
              'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-tiny-en-quantized-2026-02-27/resolve/main/encoder_model.ort',
          sizeBytes: 13281600,
          sha256:
              '94e90a4654fc45cdfedb77c4c08e1739f48862998e58fada384b25118134f221',
        ),
        ModelFileArtifact(
          fileName: 'decoder_model_merged.ort',
          downloadUrl:
              'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-tiny-en-quantized-2026-02-27/resolve/main/decoder_model_merged.ort',
          sizeBytes: 30412256,
          sha256:
              'cf524c4862d36e9e5ab032eddc73637efd822d70e868ac575cf1a46e1e4708a0',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-tiny-en-quantized-2026-02-27/resolve/main/tokens.txt',
          sizeBytes: 549350,
          sha256:
              '2870d843e14c1e187bf1913a521562a63b53933814bd7f2145120468f494a049',
        ),
      ],
    ),
    WhisperModel(
      id: 'moonshine-v2-base-en',
      displayName: 'Moonshine v2 Base · EN',
      fileName: 'moonshine-v2-base-en',
      sizeBytes: 141300566,
      sha256:
          '7c66495948d0d08ec1af454cd4b5514862ae6511e94712a60e6d83eaec8dc8cf',
      downloadUrl:
          'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-base-en-quantized-2026-02-27/resolve/main/encoder_model.ort',
      targetTier: HardwareTier.midRange,
      quantization: 'ORT INT8',
      targetRtf: 'Fast · High EN Accuracy',
      supportsUrdu: false,
      urduAccuracyLabel: 'EN only',
      engine: ModelEngine.moonshine,
      languagesLabel: 'English only',
      minRamMb: 3072,
      files: [
        ModelFileArtifact(
          fileName: 'encoder_model.ort',
          downloadUrl:
              'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-base-en-quantized-2026-02-27/resolve/main/encoder_model.ort',
          sizeBytes: 31326816,
          sha256:
              '7c66495948d0d08ec1af454cd4b5514862ae6511e94712a60e6d83eaec8dc8cf',
        ),
        ModelFileArtifact(
          fileName: 'decoder_model_merged.ort',
          downloadUrl:
              'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-base-en-quantized-2026-02-27/resolve/main/decoder_model_merged.ort',
          sizeBytes: 109424400,
          sha256:
              'd9d7b333af34bc552580576ddcf248a1c6c839e0d3b43b09afb9376ed009899d',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-base-en-quantized-2026-02-27/resolve/main/tokens.txt',
          sizeBytes: 549350,
          sha256:
              '2870d843e14c1e187bf1913a521562a63b53933814bd7f2145120468f494a049',
        ),
      ],
    ),
    WhisperModel(
      id: 'moonshine-v1-tiny-en',
      displayName: 'Moonshine v1 Tiny · EN',
      fileName: 'moonshine-v1-tiny-en',
      sizeBytes: 123967539,
      sha256:
          '8774dfba578de027ec6595c2c654a0836434489bc963a0db124a7f181f571acb',
      downloadUrl:
          'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-tiny-en-int8/resolve/main/encode.int8.onnx',
      targetTier: HardwareTier.lowEnd,
      quantization: 'INT8',
      targetRtf: 'Classic Fast EN',
      supportsUrdu: false,
      urduAccuracyLabel: 'EN only',
      engine: ModelEngine.moonshine,
      languagesLabel: 'English only',
      minRamMb: 3072,
      files: [
        ModelFileArtifact(
          fileName: 'preprocess.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-tiny-en-int8/resolve/main/preprocess.onnx',
          sizeBytes: 6800738,
          sha256:
              'f33addce61a143460fe753b5ee5b7db255e5140b5b779c065b94f6c83ff0bf4e',
        ),
        ModelFileArtifact(
          fileName: 'encode.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-tiny-en-int8/resolve/main/encode.int8.onnx',
          sizeBytes: 18249187,
          sha256:
              '8774dfba578de027ec6595c2c654a0836434489bc963a0db124a7f181f571acb',
        ),
        ModelFileArtifact(
          fileName: 'uncached_decode.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-tiny-en-int8/resolve/main/uncached_decode.int8.onnx',
          sizeBytes: 53216096,
          sha256:
              '216737000dd5881a17aa043f6bbd286add33e4c3b0ae257153e2ec15438bdc41',
        ),
        ModelFileArtifact(
          fileName: 'cached_decode.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-tiny-en-int8/resolve/main/cached_decode.int8.onnx',
          sizeBytes: 45264830,
          sha256:
              '2aff28bba6a03d8dcf5c9feac45462629bae37317442299f28115ad09da773f6',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-tiny-en-int8/resolve/main/tokens.txt',
          sizeBytes: 436688,
          sha256:
              '1165c2aeb9f72f457a83be2d459a09054f27490acd9b41bd43794dfd25e296ea',
        ),
      ],
    ),
    WhisperModel(
      id: 'moonshine-v1-base-en',
      displayName: 'Moonshine v1 Base · EN',
      fileName: 'moonshine-v1-base-en',
      sizeBytes: 286929760,
      sha256:
          '7e38770f776f2e5583a53b052936005df2ba5c833d7e09c2a5fd796b94bf73e2',
      downloadUrl:
          'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-base-en-int8/resolve/main/encode.int8.onnx',
      targetTier: HardwareTier.midRange,
      quantization: 'INT8',
      targetRtf: 'Accurate EN · Classic',
      supportsUrdu: false,
      urduAccuracyLabel: 'EN only',
      engine: ModelEngine.moonshine,
      languagesLabel: 'English only',
      minRamMb: 4096,
      files: [
        ModelFileArtifact(
          fileName: 'preprocess.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-base-en-int8/resolve/main/preprocess.onnx',
          sizeBytes: 14077290,
          sha256:
              'ffa630d395c5ccf76f5d4954be5b882df76aaf6491519ec01fd82ea7a3819fb2',
        ),
        ModelFileArtifact(
          fileName: 'encode.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-base-en-int8/resolve/main/encode.int8.onnx',
          sizeBytes: 50311494,
          sha256:
              '7e38770f776f2e5583a53b052936005df2ba5c833d7e09c2a5fd796b94bf73e2',
        ),
        ModelFileArtifact(
          fileName: 'uncached_decode.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-base-en-int8/resolve/main/uncached_decode.int8.onnx',
          sizeBytes: 122120451,
          sha256:
              'c01f4b35093bcac20d352d23a75a539e772964579f9d024a90e5e6f09cae9987',
        ),
        ModelFileArtifact(
          fileName: 'cached_decode.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-base-en-int8/resolve/main/cached_decode.int8.onnx',
          sizeBytes: 99983837,
          sha256:
              '2db74e51cedf64a8b1be3c8192e0bb5e4923af0e90bd9e87f8e8771873f8ea03',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-base-en-int8/resolve/main/tokens.txt',
          sizeBytes: 436688,
          sha256:
              '1165c2aeb9f72f457a83be2d459a09054f27490acd9b41bd43794dfd25e296ea',
        ),
      ],
    ),
    WhisperModel(
      id: 'moonshine-v2-base-ar',
      displayName: 'Moonshine v2 Base · Arabic',
      fileName: 'moonshine-v2-base-ar',
      sizeBytes: 141300726,
      sha256:
          '68e50ebe0317ce909f098044a5dda2a76e6b86dc882829a317771fbafc5826ae',
      downloadUrl:
          'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-base-ar-quantized-2026-02-27/resolve/main/encoder_model.ort',
      targetTier: HardwareTier.midRange,
      quantization: 'ORT INT8',
      targetRtf: 'Fast Arabic STT',
      supportsUrdu: false,
      urduAccuracyLabel: 'Arabic',
      engine: ModelEngine.moonshine,
      languagesLabel: 'Arabic only',
      minRamMb: 3072,
      files: [
        ModelFileArtifact(
          fileName: 'encoder_model.ort',
          downloadUrl:
              'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-base-ar-quantized-2026-02-27/resolve/main/encoder_model.ort',
          sizeBytes: 31326824,
          sha256:
              '68e50ebe0317ce909f098044a5dda2a76e6b86dc882829a317771fbafc5826ae',
        ),
        ModelFileArtifact(
          fileName: 'decoder_model_merged.ort',
          downloadUrl:
              'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-base-ar-quantized-2026-02-27/resolve/main/decoder_model_merged.ort',
          sizeBytes: 109424552,
          sha256:
              '8f272cb50818e28ad86bbffc21e1450a4d57155e95f099ca6a236f38f4d9eafb',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-base-ar-quantized-2026-02-27/resolve/main/tokens.txt',
          sizeBytes: 549350,
          sha256:
              '2870d843e14c1e187bf1913a521562a63b53933814bd7f2145120468f494a049',
        ),
      ],
    ),
    WhisperModel(
      id: 'moonshine-v2-base-es',
      displayName: 'Moonshine v2 Base · Spanish',
      fileName: 'moonshine-v2-base-es',
      sizeBytes: 65108610,
      sha256:
          '331aafa2fc7f7e55ba28376eef08eaf919ae105bb719cd64ba6875505dca72b3',
      downloadUrl:
          'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-base-es-quantized-2026-02-27/resolve/main/encoder_model.ort',
      targetTier: HardwareTier.lowEnd,
      quantization: 'ORT INT8',
      targetRtf: 'Compact Spanish STT',
      supportsUrdu: false,
      urduAccuracyLabel: 'Spanish',
      engine: ModelEngine.moonshine,
      languagesLabel: 'Spanish only',
      minRamMb: 2048,
      files: [
        ModelFileArtifact(
          fileName: 'encoder_model.ort',
          downloadUrl:
              'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-base-es-quantized-2026-02-27/resolve/main/encoder_model.ort',
          sizeBytes: 20964320,
          sha256:
              '331aafa2fc7f7e55ba28376eef08eaf919ae105bb719cd64ba6875505dca72b3',
        ),
        ModelFileArtifact(
          fileName: 'decoder_model_merged.ort',
          downloadUrl:
              'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-base-es-quantized-2026-02-27/resolve/main/decoder_model_merged.ort',
          sizeBytes: 43612200,
          sha256:
              '8e6513ad66a3a71ca86824746a09051eeb60468940eaf8201ce758e8919e2b5d',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/csukuangfj2/sherpa-onnx-moonshine-base-es-quantized-2026-02-27/resolve/main/tokens.txt',
          sizeBytes: 532090,
          sha256:
              'c6e35883ba038f70ceea8b4a21cf79742adbda7e6730cbff27460857e0667a02',
        ),
      ],
    ),

    // ── Zipformer Transducer (ONNX — Tiniest Ultra-Fast English) ──────────────
    WhisperModel(
      id: 'zipformer-small-en-int8',
      displayName: 'Zipformer Small · EN',
      fileName: 'zipformer-small-en-int8',
      sizeBytes: 27586985,
      sha256:
          '3a6ac78a31cc2c60ca8c1e2e2f43c878fbbcaf051ada4900e0a42ef8ba53d375',
      downloadUrl:
          'https://huggingface.co/csukuangfj/sherpa-onnx-zipformer-small-en-2023-06-26/resolve/main/encoder-epoch-99-avg-1.int8.onnx',
      targetTier: HardwareTier.lowEnd,
      quantization: 'INT8',
      targetRtf: 'Tiniest · Instant EN',
      supportsUrdu: false,
      urduAccuracyLabel: 'EN only',
      engine: ModelEngine.zipformer,
      languagesLabel: 'English only',
      minRamMb: 1536,
      files: [
        ModelFileArtifact(
          fileName: 'encoder-epoch-99-avg-1.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-zipformer-small-en-2023-06-26/resolve/main/encoder-epoch-99-avg-1.int8.onnx',
          sizeBytes: 26015366,
          sha256:
              '3a6ac78a31cc2c60ca8c1e2e2f43c878fbbcaf051ada4900e0a42ef8ba53d375',
        ),
        ModelFileArtifact(
          fileName: 'decoder-epoch-99-avg-1.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-zipformer-small-en-2023-06-26/resolve/main/decoder-epoch-99-avg-1.int8.onnx',
          sizeBytes: 1307236,
          sha256:
              'f462ab9189ba6f9b2658774e6bf3d651913de54a3833655dc5e093e2f5e4c2b6',
        ),
        ModelFileArtifact(
          fileName: 'joiner-epoch-99-avg-1.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-zipformer-small-en-2023-06-26/resolve/main/joiner-epoch-99-avg-1.int8.onnx',
          sizeBytes: 259335,
          sha256:
              '6b183b6ec656e4d3ca6b86d0aeca992dac14df80aae6b416d7c068d0ff2bd4d7',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-zipformer-small-en-2023-06-26/resolve/main/tokens.txt',
          sizeBytes: 5048,
          sha256:
              '49e3c2646595fd907228b3c6787069658f67b17377c60aeb8619c4551b2316fb',
        ),
      ],
    ),
    WhisperModel(
      id: 'zipformer-en-int8',
      displayName: 'Zipformer Medium · EN',
      fileName: 'zipformer-en-int8',
      sizeBytes: 70350183,
      sha256:
          '52a48f46c17b19a36fe3927c4d59479bb16eeb2493313ed82c4bf775c2cb8bc8',
      downloadUrl:
          'https://huggingface.co/csukuangfj/sherpa-onnx-zipformer-en-2023-06-26/resolve/main/encoder-epoch-99-avg-1.int8.onnx',
      targetTier: HardwareTier.lowEnd,
      quantization: 'INT8',
      targetRtf: 'Fast Balanced EN',
      supportsUrdu: false,
      urduAccuracyLabel: 'EN only',
      engine: ModelEngine.zipformer,
      languagesLabel: 'English only',
      minRamMb: 2048,
      files: [
        ModelFileArtifact(
          fileName: 'encoder-epoch-99-avg-1.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-zipformer-en-2023-06-26/resolve/main/encoder-epoch-99-avg-1.int8.onnx',
          sizeBytes: 68778564,
          sha256:
              '52a48f46c17b19a36fe3927c4d59479bb16eeb2493313ed82c4bf775c2cb8bc8',
        ),
        ModelFileArtifact(
          fileName: 'decoder-epoch-99-avg-1.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-zipformer-en-2023-06-26/resolve/main/decoder-epoch-99-avg-1.int8.onnx',
          sizeBytes: 1307236,
          sha256:
              '783cd6b23b8db8e14a43804ecf972ae96e71499cce799e334ab95c961800d797',
        ),
        ModelFileArtifact(
          fileName: 'joiner-epoch-99-avg-1.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-zipformer-en-2023-06-26/resolve/main/joiner-epoch-99-avg-1.int8.onnx',
          sizeBytes: 259335,
          sha256:
              '48de5d6467a2ab1e72cb5c4d828330be06524d877bc458118b6a4198ca031357',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-zipformer-en-2023-06-26/resolve/main/tokens.txt',
          sizeBytes: 5048,
          sha256:
              '49e3c2646595fd907228b3c6787069658f67b17377c60aeb8619c4551b2316fb',
        ),
      ],
    ),

    // ── NVIDIA Parakeet TDT (ONNX NeMo Transducer — Top Punctuated EN/EU) ─────
    WhisperModel(
      id: 'parakeet-tdt-110m-en-int8',
      displayName: 'Parakeet TDT 110M · EN',
      fileName: 'parakeet-tdt-110m-en-int8',
      sizeBytes: 188952579,
      sha256:
          '8e19f44028ee520c9734b0cd85582a1b2aab992e4fcafac0dbd835fba4ed445c',
      downloadUrl:
          'https://huggingface.co/scottyeager/sherpa-onnx-nemo-parakeet-tdt-transducer-110m-en-int8/resolve/main/encoder.int8.onnx',
      targetTier: HardwareTier.midRange,
      quantization: 'INT8',
      targetRtf: 'Fast Compact Parakeet',
      supportsUrdu: false,
      urduAccuracyLabel: 'EN only',
      engine: ModelEngine.parakeetTdt,
      languagesLabel: 'English only',
      minRamMb: 4096,
      files: [
        ModelFileArtifact(
          fileName: 'encoder.int8.onnx',
          downloadUrl:
              'https://huggingface.co/scottyeager/sherpa-onnx-nemo-parakeet-tdt-transducer-110m-en-int8/resolve/main/encoder.int8.onnx',
          sizeBytes: 171777188,
          sha256:
              '8e19f44028ee520c9734b0cd85582a1b2aab992e4fcafac0dbd835fba4ed445c',
        ),
        ModelFileArtifact(
          fileName: 'decoder.int8.onnx',
          downloadUrl:
              'https://huggingface.co/scottyeager/sherpa-onnx-nemo-parakeet-tdt-transducer-110m-en-int8/resolve/main/decoder.int8.onnx',
          sizeBytes: 15754038,
          sha256:
              'cadfdff8b8b96faf0f346fad5a0e41f40d14fdc2c6ceb367d374212f1a1105ed',
        ),
        ModelFileArtifact(
          fileName: 'joiner.int8.onnx',
          downloadUrl:
              'https://huggingface.co/scottyeager/sherpa-onnx-nemo-parakeet-tdt-transducer-110m-en-int8/resolve/main/joiner.int8.onnx',
          sizeBytes: 1411400,
          sha256:
              '871d918cc2198616e7dd5d2b1faf5dc578477a10b78a1ac504543d34487fae9e',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/scottyeager/sherpa-onnx-nemo-parakeet-tdt-transducer-110m-en-int8/resolve/main/tokens.txt',
          sizeBytes: 9953,
          sha256:
              '450e56bd2f036fe5b6aa821865838cc5aa9d8b0106134ce9a9ba0664abe6cd10',
        ),
      ],
    ),
    WhisperModel(
      id: 'parakeet-tdt-0.6b-v2-int8',
      displayName: 'Parakeet TDT 0.6B v2 · EN',
      fileName: 'parakeet-tdt-0.6b-v2-int8',
      sizeBytes: 661288526,
      sha256:
          '92a10bd9c23936ea0566c29f963bc57c2a5df4261b6a8921c39abea66557ca8b',
      downloadUrl:
          'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8/resolve/main/encoder.int8.onnx',
      targetTier: HardwareTier.flagship,
      quantization: 'INT8',
      targetRtf: 'SOTA Punctuated EN',
      supportsUrdu: false,
      urduAccuracyLabel: 'Best EN',
      engine: ModelEngine.parakeetTdt,
      languagesLabel: 'English only',
      minRamMb: 6144,
      files: [
        ModelFileArtifact(
          fileName: 'encoder.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8/resolve/main/encoder.int8.onnx',
          sizeBytes: 652282309,
          sha256:
              '92a10bd9c23936ea0566c29f963bc57c2a5df4261b6a8921c39abea66557ca8b',
        ),
        ModelFileArtifact(
          fileName: 'decoder.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8/resolve/main/decoder.int8.onnx',
          sizeBytes: 7257753,
          sha256:
              '4d097bae3bac5c96018d5293ba39f1b657296102b142affda40378f38b020f41',
        ),
        ModelFileArtifact(
          fileName: 'joiner.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8/resolve/main/joiner.int8.onnx',
          sizeBytes: 1739080,
          sha256:
              '77a29f3e5ac7d37074e0af465391b80f314015d5b97f0f90c6c7767f1d56f428',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8/resolve/main/tokens.txt',
          sizeBytes: 9384,
          sha256:
              'ec182b70dd42113aff6c5372c75cac58c952443eb22322f57bbd7f53977d497d',
        ),
      ],
    ),
    WhisperModel(
      id: 'parakeet-tdt-0.6b-v3-int8',
      displayName: 'Parakeet TDT 0.6B v3 · EU',
      fileName: 'parakeet-tdt-0.6b-v3-int8',
      sizeBytes: 671607391,
      sha256:
          '269c3819b33395c9a85b68afa6378d76cb52ccb2f38cb9e657285c23e0a1ebe8',
      downloadUrl:
          'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/resolve/main/encoder.int8.onnx',
      targetTier: HardwareTier.flagship,
      quantization: 'INT8',
      targetRtf: 'Fast 25 EU Langs + EN',
      supportsUrdu: false,
      urduAccuracyLabel: 'EN + EU',
      engine: ModelEngine.parakeetTdt,
      languagesLabel: 'EN + 24 EU langs',
      minRamMb: 6144,
      files: [
        ModelFileArtifact(
          fileName: 'encoder.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/resolve/main/encoder.int8.onnx',
          sizeBytes: 653312901,
          sha256:
              '269c3819b33395c9a85b68afa6378d76cb52ccb2f38cb9e657285c23e0a1ebe8',
        ),
        ModelFileArtifact(
          fileName: 'decoder.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/resolve/main/decoder.int8.onnx',
          sizeBytes: 11845274,
          sha256:
              '0222a86147299d4dee90edf95b6d13827edb42ad8b7c9cf0b2582f030937c0b5',
        ),
        ModelFileArtifact(
          fileName: 'joiner.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/resolve/main/joiner.int8.onnx',
          sizeBytes: 6355277,
          sha256:
              'cbd02f3696e9944970111fb439d9c9fd365a80374565f13f2b9c7007d253fc98',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/resolve/main/tokens.txt',
          sizeBytes: 93939,
          sha256:
              'd58544679ea4bc6ac563d1f545eb7d474bd6cfa467f0a6e2c1dc1c7d37e3c35d',
        ),
      ],
    ),

    // ── SenseVoice Small (ONNX — Fast Non-Autoregressive Asian + EN) ──────────
    WhisperModel(
      id: 'sense-voice-small-int8',
      displayName: 'SenseVoice Small · Multi',
      fileName: 'sense-voice-small-int8',
      sizeBytes: 239549735,
      sha256:
          'c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51',
      downloadUrl:
          'https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/main/model.int8.onnx',
      targetTier: HardwareTier.midRange,
      quantization: 'INT8',
      targetRtf: 'Ultra-Fast + ITN',
      supportsUrdu: false,
      urduAccuracyLabel: 'EN + Asia',
      engine: ModelEngine.senseVoice,
      languagesLabel: 'ZH · EN · JA · KO · YUE',
      minRamMb: 4096,
      files: [
        ModelFileArtifact(
          fileName: 'model.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/main/model.int8.onnx',
          sizeBytes: 239233841,
          sha256:
              'c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/main/tokens.txt',
          sizeBytes: 315894,
          sha256:
              'f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc',
        ),
      ],
    ),

    // ── Meta Omnilingual ASR 300M CTC (1,600+ Languages incl. Urdu) ───────────
    WhisperModel(
      id: 'omnilingual-300m-ctc-int8',
      displayName: 'Omnilingual 300M · 1,600 Langs',
      fileName: 'omnilingual-300m-ctc-int8',
      sizeBytes: 365438543,
      sha256:
          'e7c4e54ee4c4c47829cc6667d5d00ed8ea7bef1dcfeef0fce766f77752a2726c',
      downloadUrl:
          'https://huggingface.co/csukuangfj/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12/resolve/main/model.int8.onnx',
      targetTier: HardwareTier.flagship,
      quantization: 'INT8 CTC',
      targetRtf: 'Broad UR + 1,600 Langs',
      supportsUrdu: true,
      urduAccuracyLabel: '1,600 Langs',
      engine: ModelEngine.omnilingual,
      languagesLabel: 'UR + EN · 1,600+ langs',
      minRamMb: 6144,
      files: [
        ModelFileArtifact(
          fileName: 'model.int8.onnx',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12/resolve/main/model.int8.onnx',
          sizeBytes: 365352120,
          sha256:
              'e7c4e54ee4c4c47829cc6667d5d00ed8ea7bef1dcfeef0fce766f77752a2726c',
        ),
        ModelFileArtifact(
          fileName: 'tokens.txt',
          downloadUrl:
              'https://huggingface.co/csukuangfj/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12/resolve/main/tokens.txt',
          sizeBytes: 86423,
          sha256:
              'a7a044c52cb29cbe8b0dc1953e92cefd4ca16b0ed968177b6beab21f9a7d0b31',
        ),
      ],
    ),
  ];

  static WhisperModel? findById(String id) {
    for (final m in catalog) {
      if (m.id == id) return m;
    }
    return null;
  }

  static HardwareTier tierForModelId(String id) {
    final match = findById(id);
    if (match != null) return match.targetTier;
    return switch (id) {
      'tiny-q5_1' || 'base-q5_1' || 'tiny.en-q5_1' => HardwareTier.lowEnd,
      'small-q5_1' || 'base.en-q5_1' => HardwareTier.midRange,
      'medium-q5_0' || 'large-v3-turbo-q5_0' || 'small.en-q5_1' =>
        HardwareTier.flagship,
      _ => HardwareTier.midRange,
    };
  }

  static bool isUrduSupportedId(String id) {
    final match = findById(id);
    if (match != null) return match.supportsUrdu;
    return !id.contains('.en');
  }

  static ModelEngine engineForId(String id) =>
      findById(id)?.engine ?? ModelEngine.whisperCpp;
}

enum ModelDownloadPhase {
  idle,
  downloading,
  paused,
  verifying,
  completed,
  failed,
}

class ModelDownloadProgress {
  final String modelId;
  final ModelDownloadPhase phase;
  final int receivedBytes;
  final int totalBytes;
  final String? errorMessage;
  final String? currentFileLabel;

  const ModelDownloadProgress({
    required this.modelId,
    required this.phase,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.errorMessage,
    this.currentFileLabel,
  });

  double get fraction =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
}
