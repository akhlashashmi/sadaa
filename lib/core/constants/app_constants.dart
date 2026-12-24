/// Application-wide constants shared across layers and native channels.
abstract final class AppConstants {
  static const String appName = 'Sadaa';
  static const String databaseFileName = 'local_echo.sqlite';
  static const String modelsSubdirectory = 'whisper_models';
  static const String backupsSubdirectory = 'backups';
  static const String recordingsSubdirectory = 'recordings';

  // Platform channels (SRS Section 8.1)
  static const String methodChannelName = 'com.localecho.app/native_bridge';
  static const String eventChannelName = 'com.localecho.app/capture_events';

  // Retry & audio guards (SRS Section 8.3 & 8.5)
  static const int maxTranscriptionRetries = 3;
  static const int minRecordingDurationMs = 500;
  static const int sampleRateHz = 16000;

  // Settings keys stored in Drift AppSettings table
  static const String settingDeleteAudioAfterTranscribe =
      'delete_audio_after_transcribe';
  static const String settingActiveModelId = 'active_model_id';
  static const String settingOverrideThreads = 'override_threads';
  static const String settingTranscriptionLanguage = 'transcription_language';
  static const String settingHighAccuracyDecoding = 'high_accuracy_decoding';
  static const String settingThemeMode = 'theme_mode';

  // Supported bilingual transcription modes
  static const String langAutoEnUr = 'en_ur';
  static const String langUrdu = 'ur';
  static const String langEnglish = 'en';

  // Known deterministic multilingual UR+EN model IDs
  static const String modelTinyQ51 = 'tiny-q5_1';
  static const String modelBaseQ51 = 'base-q5_1';
  static const String modelSmallQ51 = 'small-q5_1';
  static const String modelMediumQ50 = 'medium-q5_0';
  static const String modelLargeV3TurboQ50 = 'large-v3-turbo-q5_0';

  // Available deterministic tags (SRS Section 9)
  static const List<String> allTags = ['task', 'reminder', 'shopping', 'idea'];

  /// Matches Arabic/Urdu Nastaliq Unicode ranges so UI switches cleanly to RTL.
  static final RegExp _rtlScriptRegex =
      RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');

  static bool containsUrduOrRtlScript(String text) =>
      _rtlScriptRegex.hasMatch(text);
}
