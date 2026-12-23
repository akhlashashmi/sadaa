import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../../core/constants/app_constants.dart';
import '../../../../hardware/presentation/providers/hardware_provider.dart';
import '../../widgets/quick_capture_helper.dart';
import '../../widgets/settings_components.dart';

class QuickCaptureSettingsPage extends ConsumerStatefulWidget {
  const QuickCaptureSettingsPage({super.key});

  @override
  ConsumerState<QuickCaptureSettingsPage> createState() =>
      _QuickCaptureSettingsPageState();
}

class _QuickCaptureSettingsPageState
    extends ConsumerState<QuickCaptureSettingsPage> {
  QuickCaptureStatus _status = const QuickCaptureStatus();
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final next = await QuickCaptureHelper.loadStatus(ref);
    if (mounted) setState(() => _status = next);
  }

  @override
  Widget build(BuildContext context) {
    final bridge = ref.read(nativeBridgeProvider);
    final grantedCount = (_status.micGranted ? 1 : 0) +
        (_status.notificationsGranted ? 1 : 0) +
        (_status.canDrawOverlays ? 1 : 0) +
        (_status.batteryUnrestricted ? 1 : 0);

    return SettingsSubpageScaffold(
      title: 'Quick Capture',
      children: [
        SettingsGroupCard(
          header: 'Capture Triggers',
          footer:
              'Tap or swipe inward from the edge handle to morph into a live recorder. Drag vertically to reposition. Automatically hides during screen recording and never blocks screenshots.',
          children: [
            SettingsToggleTile(
              title: 'Edge capture handle',
              subtitle: _status.canDrawOverlays
                  ? 'Slim dim bar on screen edge.'
                  : 'Requires overlay permission.',
              value: _status.floatingBubbleEnabled,
              onChanged: (enable) => QuickCaptureHelper.toggleEdgeHandle(
                context,
                ref,
                enable: enable,
                canDrawOverlays: _status.canDrawOverlays,
                onRefresh: _refresh,
              ),
            ),
            SettingsToggleTile(
              title: 'Persistent notification',
              subtitle: 'Silent shade & lock control.',
              value: _status.persistentNotificationEnabled,
              onChanged: (enable) =>
                  QuickCaptureHelper.togglePersistentNotification(
                context,
                ref,
                enable: enable,
                onRefresh: _refresh,
              ),
            ),
            SettingsActionTile(
              title: 'Control Center tile',
              subtitle: 'One-tap Quick Settings tile.',
              actionLabel: 'Add Tile',
              onPressed: () =>
                  QuickCaptureHelper.addControlCenterTile(context, ref),
            ),
          ],
        ),
        const SizedBox(height: 18),
        SettingsGroupCard(
          header: 'Permissions & Reliability ($grantedCount/4 ready)',
          footer:
              'Allow all four so recordings start instantly even when ${AppConstants.appName} is closed or the screen is off.',
          children: [
            SettingsPermissionTile(
              title: 'Microphone',
              subtitle: 'Needed for voice recording.',
              granted: _status.micGranted,
              onPressed: _status.micGranted
                  ? null
                  : () async {
                      await Permission.microphone.request();
                      await _refresh();
                    },
            ),
            SettingsPermissionTile(
              title: 'Notifications',
              subtitle: 'Needed for alerts & status.',
              granted: _status.notificationsGranted,
              onPressed: _status.notificationsGranted
                  ? null
                  : () async {
                      await Permission.notification.request();
                      await _refresh();
                    },
            ),
            SettingsPermissionTile(
              title: 'Display over apps',
              subtitle: 'Needed for the edge handle.',
              granted: _status.canDrawOverlays,
              onPressed: () async {
                await bridge.requestOverlayPermission();
                await _refresh();
              },
            ),
            SettingsPermissionTile(
              title: 'Battery usage',
              subtitle: 'Prevents background kills.',
              granted: _status.batteryUnrestricted,
              onPressed: () async {
                await bridge.openBatterySettings();
                await _refresh();
              },
            ),
          ],
        ),
      ],
    );
  }
}
