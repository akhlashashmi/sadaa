/// Pure Dart declarative registry defining every settings section and item in Sadaa.
///
/// Adding a new setting anywhere in the app only requires registering its
/// [SettingItemDescriptor] here — it immediately becomes discoverable via
/// ranked real-time search on the Settings hub without duplicating UI logic.
enum SettingSectionId {
  models,
  transcription,
  quickCapture,
  appearance,
  performance,
  backup,
  privacy,
}

class SettingSectionDescriptor {
  final SettingSectionId id;
  final String title;
  final String subtitle;
  final List<String> keywords;

  const SettingSectionDescriptor({
    required this.id,
    required this.title,
    required this.subtitle,
    this.keywords = const [],
  });
}

/// Stable identifier for every searchable setting item across all nested pages.
enum SettingItemId {
  manageModels,
  activeEngine,
  transcriptionLanguage,
  highAccuracyUrdu,
  edgeHandle,
  persistentNotification,
  controlCenterTile,
  batteryReliability,
  globalHotkey,
  hotkeyMode,
  desktopOverlayPill,
  autoCopyTranscript,
  autoPasteTranscript,
  launchAtLogin,
  minimizeToTray,
  themeMode,
  autoDeleteWav,
  cpuThreads,
  deviceHardware,
  exportBackupZip,
  importBackupZip,
  privacyOffline,
  homeWidgetGuide,
  quickTileGuide,
  instantCopyGuide,
  aboutApp,
}

class SettingItemDescriptor {
  final SettingItemId id;
  final SettingSectionId sectionId;
  final String sectionLabel;
  final String title;
  final String subtitle;
  final List<String> keywords;
  final bool mobileOnly;
  final bool desktopOnly;

  const SettingItemDescriptor({
    required this.id,
    required this.sectionId,
    required this.sectionLabel,
    required this.title,
    required this.subtitle,
    this.keywords = const [],
    this.mobileOnly = false,
    this.desktopOnly = false,
  });
}

class SettingSearchMatch {
  final SettingItemDescriptor item;
  final int score;

  const SettingSearchMatch({required this.item, required this.score});
}

abstract final class SettingsRegistry {
  static const List<SettingSectionDescriptor> sections = [
    SettingSectionDescriptor(
      id: SettingSectionId.models,
      title: 'Models & Engines',
      subtitle: 'Whisper, Moonshine, Parakeet, Zipformer & more',
      keywords: ['model', 'engine', 'download', 'weights', 'offline', 'sha256'],
    ),
    SettingSectionDescriptor(
      id: SettingSectionId.transcription,
      title: 'Transcription',
      subtitle: 'Language mode and Urdu decoding accuracy',
      keywords: ['language', 'urdu', 'english', 'beam', 'accuracy', 'script'],
    ),
    SettingSectionDescriptor(
      id: SettingSectionId.quickCapture,
      title: 'Quick Capture',
      subtitle: 'Edge handle, notification, tile & battery',
      keywords: [
        'capture',
        'overlay',
        'edge',
        'handle',
        'swipe',
        'notification',
        'tile',
        'control center',
        'battery',
        'background',
      ],
    ),
    SettingSectionDescriptor(
      id: SettingSectionId.appearance,
      title: 'Appearance',
      subtitle: 'System, light & dark monochrome themes',
      keywords: ['theme', 'dark', 'light', 'system', 'oled', 'mode', 'style'],
    ),
    SettingSectionDescriptor(
      id: SettingSectionId.performance,
      title: 'Performance & Storage',
      subtitle: 'CPU threads, WAV retention & device specs',
      keywords: ['cpu', 'threads', 'ram', 'wav', 'delete', 'storage', 'speed'],
    ),
    SettingSectionDescriptor(
      id: SettingSectionId.backup,
      title: 'Backup & Export',
      subtitle: 'Export transcripts as JSON and Markdown ZIP',
      keywords: ['backup', 'export', 'zip', 'json', 'markdown', 'save'],
    ),
    SettingSectionDescriptor(
      id: SettingSectionId.privacy,
      title: 'Privacy & Shortcuts',
      subtitle: 'Offline guarantees, widgets & app info',
      keywords: ['privacy', 'offline', 'widget', 'shortcut', 'about', 'version'],
    ),
  ];

  static const List<SettingItemDescriptor> items = [
    // Models & Engines
    SettingItemDescriptor(
      id: SettingItemId.manageModels,
      sectionId: SettingSectionId.models,
      sectionLabel: 'MODELS & ENGINES',
      title: 'Manage speech models',
      subtitle: 'Download, verify, switch, or remove offline models.',
      keywords: [
        'model',
        'models',
        'download',
        'whisper',
        'moonshine',
        'parakeet',
        'zipformer',
        'sensevoice',
        'omnilingual',
        'urdu',
        'english',
        'onnx',
        'ggml',
        'sha',
      ],
    ),
    SettingItemDescriptor(
      id: SettingItemId.activeEngine,
      sectionId: SettingSectionId.models,
      sectionLabel: 'MODELS & ENGINES',
      title: 'Recommended models for this device',
      subtitle: 'Automatic UR+EN and fast English picks based on RAM & CPU.',
      keywords: ['recommended', 'optimal', 'best', 'tier', 'engine', 'fit'],
    ),

    // Transcription
    SettingItemDescriptor(
      id: SettingItemId.transcriptionLanguage,
      sectionId: SettingSectionId.transcription,
      sectionLabel: 'TRANSCRIPTION',
      title: 'Transcription language',
      subtitle: 'Auto UR/EN, forced Urdu (اردو), or forced English.',
      keywords: [
        'language',
        'lang',
        'urdu',
        'اردو',
        'english',
        'auto',
        'bilingual',
        'script',
        'hindi',
        'arabic',
        'drift',
      ],
    ),
    SettingItemDescriptor(
      id: SettingItemId.highAccuracyUrdu,
      sectionId: SettingSectionId.transcription,
      sectionLabel: 'TRANSCRIPTION',
      title: 'High-accuracy Urdu decoding',
      subtitle: 'Uses Beam Search on Small, Medium & Turbo models.',
      keywords: [
        'beam',
        'search',
        'accuracy',
        'high',
        'quality',
        'urdu',
        'turbo',
        'medium',
        'small',
        'precision',
      ],
    ),

    // Quick Capture (Mobile)
    SettingItemDescriptor(
      id: SettingItemId.edgeHandle,
      sectionId: SettingSectionId.quickCapture,
      sectionLabel: 'QUICK CAPTURE',
      title: 'Edge capture handle',
      subtitle: 'Tap or swipe inward to record. Auto-hides during screen recording.',
      mobileOnly: true,
      keywords: [
        'edge',
        'handle',
        'swipe',
        'floating',
        'toggle',
        'pill',
        'bubble',
        'wispr',
        'flow',
        'overlay',
        'screen recording',
        'screenshot',
        'anywhere',
        'tap',
      ],
    ),
    SettingItemDescriptor(
      id: SettingItemId.persistentNotification,
      sectionId: SettingSectionId.quickCapture,
      sectionLabel: 'QUICK CAPTURE',
      title: 'Persistent notification toggle',
      subtitle: 'Silent Record / Stop control in shade & lock screen.',
      mobileOnly: true,
      keywords: [
        'notification',
        'persistent',
        'shade',
        'lock',
        'lockscreen',
        'toggle',
        'record',
        'stop',
        'ongoing',
      ],
    ),
    SettingItemDescriptor(
      id: SettingItemId.controlCenterTile,
      sectionId: SettingSectionId.quickCapture,
      sectionLabel: 'QUICK CAPTURE',
      title: 'Control Center tile',
      subtitle: 'One-tap record toggle right in Quick Settings.',
      mobileOnly: true,
      keywords: [
        'tile',
        'quick settings',
        'control center',
        'pull down',
        'add tile',
        'shortcut',
      ],
    ),
    SettingItemDescriptor(
      id: SettingItemId.batteryReliability,
      sectionId: SettingSectionId.quickCapture,
      sectionLabel: 'QUICK CAPTURE',
      title: 'Background reliability',
      subtitle: 'Set Sadaa to Unrestricted battery usage.',
      mobileOnly: true,
      keywords: [
        'battery',
        'unrestricted',
        'doze',
        'background',
        'optimization',
        'kill',
        'delay',
        'reliability',
      ],
    ),

    // Appearance
    SettingItemDescriptor(
      id: SettingItemId.themeMode,
      sectionId: SettingSectionId.appearance,
      sectionLabel: 'APPEARANCE',
      title: 'Theme',
      subtitle: 'Switch between System, Light, and Dark modes.',
      keywords: [
        'theme',
        'appearance',
        'dark',
        'light',
        'system',
        'oled',
        'black',
        'white',
        'monochrome',
        'color',
        'night',
      ],
    ),

    // Performance & Storage
    SettingItemDescriptor(
      id: SettingItemId.autoDeleteWav,
      sectionId: SettingSectionId.performance,
      sectionLabel: 'PERFORMANCE & STORAGE',
      title: 'Auto-delete WAV after transcription',
      subtitle: 'Frees storage immediately once transcript is saved.',
      keywords: [
        'delete',
        'auto',
        'wav',
        'audio',
        'storage',
        'space',
        'cleanup',
        'free',
        'disk',
      ],
    ),
    SettingItemDescriptor(
      id: SettingItemId.cpuThreads,
      sectionId: SettingSectionId.performance,
      sectionLabel: 'PERFORMANCE & STORAGE',
      title: 'CPU inference threads',
      subtitle: 'Auto-tuned for your SoC or override between 2, 4, or 6.',
      keywords: [
        'cpu',
        'threads',
        'thread',
        'cores',
        'speed',
        'fast',
        'performance',
        'inference',
      ],
    ),
    SettingItemDescriptor(
      id: SettingItemId.deviceHardware,
      sectionId: SettingSectionId.performance,
      sectionLabel: 'PERFORMANCE & STORAGE',
      title: 'Device hardware profile',
      subtitle: 'View architecture, RAM, cores, NEON, FP16 & DotProd.',
      keywords: [
        'device',
        'hardware',
        'soc',
        'ram',
        'memory',
        'arm64',
        'neon',
        'fp16',
        'dotprod',
        'specs',
      ],
    ),

    // Backup & Export
    SettingItemDescriptor(
      id: SettingItemId.exportBackupZip,
      sectionId: SettingSectionId.backup,
      sectionLabel: 'BACKUP & EXPORT',
      title: 'Export backup',
      subtitle: 'Save notes, audio & models as ZIP.',
      keywords: [
        'backup',
        'export',
        'zip',
        'archive',
        'json',
        'markdown',
        'md',
        'audio',
        'm4a',
        'wav',
        'models',
        'include',
        'share',
        'save',
      ],
    ),
    SettingItemDescriptor(
      id: SettingItemId.importBackupZip,
      sectionId: SettingSectionId.backup,
      sectionLabel: 'BACKUP & EXPORT',
      title: 'Import backup',
      subtitle: 'Restore transcripts & models.',
      keywords: [
        'import',
        'restore',
        'backup',
        'zip',
        'load',
        'recover',
        'models',
      ],
    ),

    // Privacy & Shortcuts
    SettingItemDescriptor(
      id: SettingItemId.privacyOffline,
      sectionId: SettingSectionId.privacy,
      sectionLabel: 'PRIVACY & SHORTCUTS',
      title: 'Private by design',
      subtitle: 'Runs 100% offline. Zero cloud APIs, analytics, or accounts.',
      keywords: [
        'privacy',
        'offline',
        'local',
        'cloud',
        'analytics',
        'tracking',
        'data',
        'account',
      ],
    ),
    SettingItemDescriptor(
      id: SettingItemId.homeWidgetGuide,
      sectionId: SettingSectionId.privacy,
      sectionLabel: 'PRIVACY & SHORTCUTS',
      title: 'Home screen widget',
      subtitle: 'Long-press home screen, open Widgets, and add Sadaa.',
      keywords: ['widget', 'home', 'launcher', 'shortcut', '1x1'],
    ),
    SettingItemDescriptor(
      id: SettingItemId.quickTileGuide,
      sectionId: SettingSectionId.privacy,
      sectionLabel: 'PRIVACY & SHORTCUTS',
      title: 'Quick settings tile guide',
      subtitle: 'Pull down shade, tap Edit, and drag Sadaa into your tiles.',
      keywords: ['tile', 'guide', 'shade', 'control', 'shortcut'],
    ),
    SettingItemDescriptor(
      id: SettingItemId.instantCopyGuide,
      sectionId: SettingSectionId.privacy,
      sectionLabel: 'PRIVACY & SHORTCUTS',
      title: 'One-tap notification copy',
      subtitle: 'Finished transcripts notify immediately with a Copy action.',
      keywords: ['copy', 'clipboard', 'notification', 'instant', 'transcript'],
    ),
    SettingItemDescriptor(
      id: SettingItemId.aboutApp,
      sectionId: SettingSectionId.privacy,
      sectionLabel: 'PRIVACY & SHORTCUTS',
      title: 'About Sadaa',
      subtitle: 'dev.akhlasahmed.sadaa · akhlasahmed.dev',
      keywords: ['about', 'version', 'author', 'website', 'akhlas', 'sadaa', 'sada'],
    ),

    // Desktop Quick Capture (Windows / Linux / macOS)
    SettingItemDescriptor(
      id: SettingItemId.globalHotkey,
      sectionId: SettingSectionId.quickCapture,
      sectionLabel: 'QUICK CAPTURE',
      title: 'Global shortcut',
      subtitle: 'Press anywhere to start or stop.',
      desktopOnly: true,
      keywords: [
        'hotkey',
        'shortcut',
        'keybind',
        'keyboard',
        'global',
        'ctrl',
        'shift',
        'space',
        'windows',
        'linux',
      ],
    ),
    SettingItemDescriptor(
      id: SettingItemId.hotkeyMode,
      sectionId: SettingSectionId.quickCapture,
      sectionLabel: 'QUICK CAPTURE',
      title: 'Shortcut mode',
      subtitle: 'Toggle press or push-to-talk.',
      desktopOnly: true,
      keywords: ['toggle', 'push to talk', 'ptt', 'hold', 'mode', 'hotkey'],
    ),
    SettingItemDescriptor(
      id: SettingItemId.desktopOverlayPill,
      sectionId: SettingSectionId.quickCapture,
      sectionLabel: 'QUICK CAPTURE',
      title: 'Recording overlay pill',
      subtitle: 'Compact floating bar while active.',
      desktopOnly: true,
      keywords: ['overlay', 'pill', 'waveform', 'floating', 'bar', 'always on top'],
    ),
    SettingItemDescriptor(
      id: SettingItemId.autoCopyTranscript,
      sectionId: SettingSectionId.quickCapture,
      sectionLabel: 'QUICK CAPTURE',
      title: 'Auto-copy transcript',
      subtitle: 'Copy text when finished.',
      desktopOnly: true,
      keywords: ['auto', 'copy', 'clipboard', 'transcript', 'instant'],
    ),
    SettingItemDescriptor(
      id: SettingItemId.autoPasteTranscript,
      sectionId: SettingSectionId.quickCapture,
      sectionLabel: 'QUICK CAPTURE',
      title: 'Auto-paste at cursor',
      subtitle: 'Type result into active app.',
      desktopOnly: true,
      keywords: ['paste', 'cursor', 'auto', 'dictate', 'insert', 'ctrl+v'],
    ),
    SettingItemDescriptor(
      id: SettingItemId.launchAtLogin,
      sectionId: SettingSectionId.quickCapture,
      sectionLabel: 'QUICK CAPTURE',
      title: 'Launch at login',
      subtitle: 'Start quietly in system tray.',
      desktopOnly: true,
      keywords: ['startup', 'boot', 'login', 'autostart', 'background'],
    ),
    SettingItemDescriptor(
      id: SettingItemId.minimizeToTray,
      sectionId: SettingSectionId.quickCapture,
      sectionLabel: 'QUICK CAPTURE',
      title: 'Minimize to tray',
      subtitle: 'Keep shortcut active on close.',
      desktopOnly: true,
      keywords: ['tray', 'close', 'hide', 'background', 'minimize'],
    ),
  ];

  /// Ranks matching items using multi-token scoring across title, section,
  /// subtitle, and synonym keywords so partial and multi-word queries feel instant.
  static List<SettingSearchMatch> search(String rawQuery, {bool? isDesktop}) {
    final normalized = rawQuery.trim().toLowerCase();
    if (normalized.isEmpty) return const [];
    final tokens = normalized
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    final matches = <SettingSearchMatch>[];
    for (final item in items) {
      if (isDesktop == true && item.mobileOnly) continue;
      if (isDesktop == false && item.desktopOnly) continue;
      final title = item.title.toLowerCase();
      final subtitle = item.subtitle.toLowerCase();
      final section = item.sectionLabel.toLowerCase();
      final keywordBlob = item.keywords.join(' ').toLowerCase();

      int totalScore = 0;
      bool allTokensMatched = true;

      for (final token in tokens) {
        int tokenScore = 0;
        if (title == token) {
          tokenScore += 120;
        } else if (title.startsWith(token)) {
          tokenScore += 90;
        } else if (title.contains(token)) {
          tokenScore += 65;
        }

        if (item.keywords.any((k) => k.toLowerCase() == token)) {
          tokenScore += 60;
        } else if (keywordBlob.contains(token)) {
          tokenScore += 35;
        }

        if (section.contains(token)) {
          tokenScore += 25;
        }
        if (subtitle.contains(token)) {
          tokenScore += 20;
        }

        if (tokenScore == 0) {
          allTokensMatched = false;
          break;
        }
        totalScore += tokenScore;
      }

      if (allTokensMatched && totalScore > 0) {
        matches.add(SettingSearchMatch(item: item, score: totalScore));
      }
    }

    matches.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return a.item.title.compareTo(b.item.title);
    });
    return matches;
  }

  static SettingSectionDescriptor? sectionById(SettingSectionId id) {
    for (final section in sections) {
      if (section.id == id) return section;
    }
    return null;
  }
}
