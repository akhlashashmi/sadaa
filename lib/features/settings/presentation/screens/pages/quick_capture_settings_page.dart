import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../../core/constants/app_constants.dart';
import '../../../../../core/platform/native_bridge.dart';
import '../../../../../core/platform/platform_capabilities.dart';
import '../../../../../core/result/result.dart';
import '../../../../hardware/presentation/providers/hardware_provider.dart';
import '../../widgets/desktop_hotkey_dialog.dart';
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
  DesktopCaptureStatus _desktopStatus = const DesktopCaptureStatus();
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
    if (PlatformCapabilities.isDesktop) {
      final raw = await ref.read(nativeBridgeProvider).getDesktopCaptureStatus();
      if (mounted) {
        setState(() => _desktopStatus = DesktopCaptureStatus.fromMap(raw));
      }
      return;
    }
    final next = await QuickCaptureHelper.loadStatus(ref);
    if (mounted) setState(() => _status = next);
  }

  Future<void> _changeHotkey() async {
    final chosen = await DesktopHotkeyDialog.show(
      context,
      currentHotkey: _desktopStatus.hotkey,
    );
    if (chosen == null || !mounted) return;
    final res =
        await ref.read(nativeBridgeProvider).registerGlobalHotkey(chosen);
    await _refresh();
    if (!mounted) return;
    if (res is Failure) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.errorOrNull?.message ?? 'Could not register shortcut.',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Global shortcut set to $chosen.')),
      );
    }
  }

  Future<void> _updateDesktopPrefs({
    bool? launchAtLogin,
    bool? minimizeToTray,
    bool? autoCopyOnComplete,
    bool? autoPasteOnComplete,
    bool? showOverlayPill,
  }) async {
    final res = await ref.read(nativeBridgeProvider).setDesktopPreferences(
          launchAtLogin: launchAtLogin,
          minimizeToTray: minimizeToTray,
          autoCopyOnComplete: autoCopyOnComplete,
          autoPasteOnComplete: autoPasteOnComplete,
          showOverlayPill: showOverlayPill,
        );
    await _refresh();
    if (res is Failure && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.errorOrNull?.message ?? 'Update failed.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (PlatformCapabilities.isDesktop) {
      return _buildDesktopPage(context);
    }
    return _buildMobilePage(context);
  }

  Widget _buildDesktopPage(BuildContext context) {
    final ds = _desktopStatus;
    final isWayland = ds.displayServer == 'wayland';
    final shortcutSubtitle = ds.hotkeyError != null && ds.hotkeyError!.isNotEmpty
        ? ds.hotkeyError!
        : (ds.hotkeyRegistered
            ? 'Active across all windows.'
            : 'Press Change to bind shortcut.');

    return SettingsSubpageScaffold(
      title: 'Quick Capture',
      children: [
        SettingsGroupCard(
          header: 'Global Shortcut',
          footer: isWayland
              ? 'Wayland session detected. You can also bind "sadaa --toggle" in your desktop keyboard settings for guaranteed instant capture on any compositor.'
              : 'Press your shortcut anywhere to start recording, then press again to stop and transcribe offline.',
          children: [
            SettingsActionTile(
              title: 'Toggle shortcut',
              subtitle: shortcutSubtitle,
              actionLabel: ds.hotkey,
              onPressed: _changeHotkey,
            ),
            SettingsSegmentTile<String>(
              title: 'Shortcut mode',
              subtitle: 'Choose press-to-toggle or hold.',
              options: const [
                ('toggle', 'Toggle'),
                ('push_to_talk', 'Push-to-talk'),
              ],
              selectedValue: ds.hotkeyMode,
              onSelected: (mode) async {
                await ref.read(nativeBridgeProvider).setHotkeyMode(mode);
                await _refresh();
              },
            ),
          ],
        ),
        const SizedBox(height: 18),
        SettingsGroupCard(
          header: 'Desktop Workflow',
          footer: ds.autoPasteSupported
              ? 'Auto-copy keeps Urdu and English transcripts ready immediately. Auto-paste simulates Ctrl+V into the focused app.'
              : 'Auto-paste needs xdotool (X11) or wtype/ydotool (Wayland). Clipboard copy always works.',
          children: [
            SettingsToggleTile(
              title: 'Recording overlay pill',
              subtitle: 'Show compact bar while recording.',
              value: ds.showOverlayPill,
              onChanged: (v) => _updateDesktopPrefs(showOverlayPill: v),
            ),
            SettingsToggleTile(
              title: 'Auto-copy transcript',
              subtitle: 'Copy text when ready.',
              value: ds.autoCopyOnComplete,
              onChanged: (v) => _updateDesktopPrefs(autoCopyOnComplete: v),
            ),
            SettingsToggleTile(
              title: 'Auto-paste at cursor',
              subtitle: 'Paste into focused window.',
              value: ds.autoPasteOnComplete,
              onChanged: (v) => _updateDesktopPrefs(autoPasteOnComplete: v),
            ),
          ],
        ),
        const SizedBox(height: 18),
        SettingsGroupCard(
          header: 'Startup & System Tray',
          children: [
            SettingsToggleTile(
              title: 'Launch at login',
              subtitle: 'Start quietly in system tray.',
              value: ds.launchAtLogin,
              onChanged: (v) => _updateDesktopPrefs(launchAtLogin: v),
            ),
            SettingsToggleTile(
              title: 'Minimize to tray',
              subtitle: 'Keep shortcut active on close.',
              value: ds.minimizeToTray,
              onChanged: (v) => _updateDesktopPrefs(minimizeToTray: v),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMobilePage(BuildContext context) {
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
