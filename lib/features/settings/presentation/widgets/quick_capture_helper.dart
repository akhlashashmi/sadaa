import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../hardware/presentation/providers/hardware_provider.dart';

/// Live snapshot of permissions and Quick Capture surface state so both the
/// Settings hub search results and nested Quick Capture page stay synchronized.
class QuickCaptureStatus {
  final bool canDrawOverlays;
  final bool micGranted;
  final bool notificationsGranted;
  final bool batteryUnrestricted;
  final bool floatingBubbleEnabled;
  final bool persistentNotificationEnabled;

  const QuickCaptureStatus({
    this.canDrawOverlays = false,
    this.micGranted = false,
    this.notificationsGranted = false,
    this.batteryUnrestricted = false,
    this.floatingBubbleEnabled = false,
    this.persistentNotificationEnabled = false,
  });

  int get activeCount =>
      (floatingBubbleEnabled ? 1 : 0) + (persistentNotificationEnabled ? 1 : 0);

  bool get allPermissionsReady =>
      micGranted && notificationsGranted && batteryUnrestricted;
}

class QuickCaptureHelper {
  static Future<QuickCaptureStatus> loadStatus(WidgetRef ref) async {
    final status =
        await ref.read(nativeBridgeProvider).getQuickCaptureStatus();
    return QuickCaptureStatus(
      canDrawOverlays: status['canDrawOverlays'] ?? false,
      micGranted: status['micGranted'] ?? false,
      notificationsGranted: status['notificationsGranted'] ?? false,
      batteryUnrestricted: status['batteryUnrestricted'] ?? false,
      floatingBubbleEnabled: status['floatingBubbleEnabled'] ?? false,
      persistentNotificationEnabled:
          status['persistentNotificationEnabled'] ?? false,
    );
  }

  static Future<void> toggleEdgeHandle(
    BuildContext context,
    WidgetRef ref, {
    required bool enable,
    required bool canDrawOverlays,
    required Future<void> Function() onRefresh,
  }) async {
    final bridge = ref.read(nativeBridgeProvider);
    if (!enable) {
      await bridge.setFloatingBubbleEnabled(false);
      await onRefresh();
      return;
    }

    final mic = await Permission.microphone.request();
    if (!mic.isGranted) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Allow microphone access to enable quick capture.'),
          ),
        );
      }
      return;
    }

    final notif = await Permission.notification.status;
    if (notif.isDenied) {
      await Permission.notification.request();
    }

    if (!canDrawOverlays) {
      if (context.mounted) {
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Enable edge capture handle?'),
            content: const Text(
              'Allow "Display over other apps" for ${AppConstants.appName} so the quiet edge handle stays ready on every screen. Tap or swipe inward anytime to record. Screenshots and screen recordings are never blocked.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Open Settings'),
              ),
            ],
          ),
        );
        if (go == true) {
          await bridge.requestOverlayPermission();
        }
      }
      return;
    }

    await bridge.setFloatingBubbleEnabled(true);
    await onRefresh();
  }

  static Future<void> togglePersistentNotification(
    BuildContext context,
    WidgetRef ref, {
    required bool enable,
    required Future<void> Function() onRefresh,
  }) async {
    final bridge = ref.read(nativeBridgeProvider);
    if (enable) {
      final mic = await Permission.microphone.request();
      if (!mic.isGranted) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Allow microphone access to enable quick capture.'),
            ),
          );
        }
        return;
      }
      final notif = await Permission.notification.request();
      if (!notif.isGranted) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Enable notifications so Record and transcripts appear reliably.',
              ),
            ),
          );
        }
        return;
      }
    }

    await bridge.setPersistentNotificationEnabled(enable);
    await onRefresh();
  }

  static Future<void> addControlCenterTile(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final status =
        await ref.read(nativeBridgeProvider).requestAddQuickTile();
    if (!context.mounted) return;
    final msg = switch (status) {
      2 => '${AppConstants.appName} tile added to Quick Settings.',
      1 => '${AppConstants.appName} tile is already in Quick Settings.',
      0 => null,
      _ =>
        'Pull down Quick Settings, tap Edit, and drag "${AppConstants.appName}" into your tiles.',
    };
    if (msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    }
  }
}
