import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// Centralized OS capability flags so feature code avoids scattered `Platform.isX` checks.
abstract final class PlatformCapabilities {
  static bool get isAndroid => !kIsWeb && Platform.isAndroid;
  static bool get isIos => !kIsWeb && Platform.isIOS;
  static bool get isWindows => !kIsWeb && Platform.isWindows;
  static bool get isLinux => !kIsWeb && Platform.isLinux;
  static bool get isMacOs => !kIsWeb && Platform.isMacOS;

  static bool get isMobile => isAndroid || isIos;
  static bool get isDesktop => isWindows || isLinux || isMacOs;

  /// `permission_handler` only ships runtime permission prompts on Android/iOS.
  static bool get supportsRuntimePermissions => isAndroid || isIos;

  static bool get supportsGlobalHotkey => isDesktop;
  static bool get supportsSystemTray => isDesktop;
  static bool get supportsNativeSaveDialog => isDesktop;
  static bool get supportsEdgeHandle => isAndroid;
  static bool get supportsBatteryOptimization => isAndroid;
  static bool get supportsQuickTile => isAndroid;
}
