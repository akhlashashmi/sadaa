import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/platform/native_bridge.dart';
import '../../../../core/platform/platform_capabilities.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../hardware/presentation/providers/hardware_provider.dart';
import '../../../models/presentation/providers/model_manager_provider.dart';
import '../../../models/presentation/screens/model_manager_screen.dart';
import '../../domain/entities/app_settings_entity.dart';
import '../../domain/entities/settings_registry.dart';
import '../providers/settings_provider.dart';
import '../widgets/desktop_hotkey_dialog.dart';
import '../widgets/quick_capture_helper.dart';
import '../widgets/settings_components.dart';
import 'pages/appearance_settings_page.dart';
import 'pages/backup_privacy_settings_page.dart';
import 'pages/quick_capture_settings_page.dart';
import 'pages/storage_performance_settings_page.dart';
import 'pages/transcription_settings_page.dart';

/// Clean, minimal, scalable Settings Hub with nested subpages and instant
/// ranked search backed by [SettingsRegistry].
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  String _searchQuery = '';
  bool _isSearchFocused = false;
  QuickCaptureStatus _quickStatus = const QuickCaptureStatus();
  DesktopCaptureStatus _desktopStatus = const DesktopCaptureStatus();
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(onResume: _refreshQuickCapture);
    _searchFocusNode.addListener(_onFocusChange);
    _refreshQuickCapture();
  }

  void _onFocusChange() {
    if (!mounted) return;
    if (_isSearchFocused != _searchFocusNode.hasFocus) {
      setState(() => _isSearchFocused = _searchFocusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _searchFocusNode.removeListener(_onFocusChange);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refreshQuickCapture() async {
    if (PlatformCapabilities.isDesktop) {
      final raw = await ref.read(nativeBridgeProvider).getDesktopCaptureStatus();
      if (mounted) {
        setState(() => _desktopStatus = DesktopCaptureStatus.fromMap(raw));
      }
      return;
    }
    final next = await QuickCaptureHelper.loadStatus(ref);
    if (mounted) setState(() => _quickStatus = next);
  }

  void _exitSearch() {
    _searchController.clear();
    setState(() => _searchQuery = '');
    _searchFocusNode.unfocus();
  }

  void _openPage(Widget page) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page))
        .then((_) => _refreshQuickCapture());
  }

  String _languageSummary(String code) => switch (code) {
        'ur' => 'اردو · UR',
        'en' => 'English',
        _ => 'Auto UR/EN',
      };

  String _themeSummary(String mode) => switch (mode) {
        'light' => 'Light',
        'dark' => 'Dark',
        _ => 'System',
      };

  Widget _buildSearchField(
    BuildContext context, {
    required bool isFocusedMode,
  }) {
    final palette = context.palette;
    final hasQuery = _searchQuery.trim().isNotEmpty;

    return TextField(
      controller: _searchController,
      focusNode: _searchFocusNode,
      onChanged: (value) => setState(() => _searchQuery = value),
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 14, color: palette.textPrimary),
      decoration: InputDecoration(
        hintText: 'Search settings...',
        prefixIcon: isFocusedMode
            ? IconButton(
                tooltip: 'Close search',
                onPressed: _exitSearch,
                icon: Icon(
                  Icons.arrow_back_rounded,
                  color: palette.textPrimary,
                  size: 20,
                ),
              )
            : Icon(
                Icons.search_rounded,
                color: palette.textSecondary,
                size: 19,
              ),
        suffixIcon: hasQuery
            ? IconButton(
                tooltip: 'Clear search',
                onPressed: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: palette.textSecondary,
                ),
              )
            : null,
      ),
    );
  }

  /// Renders an interactive control directly inside search results so users can
  /// toggle or adjust any setting across any nested page in one tap.
  Widget _buildSearchResultControl(
    SettingItemDescriptor item, {
    required AppSettingsEntity settings,
    required bool isExporting,
    required int recommendedThreads,
    required String? activeModelLabel,
  }) {
    final activePage = _pageForSection(item.sectionId);
    return switch (item.id) {
      SettingItemId.manageModels || SettingItemId.activeEngine =>
        SettingsNavigationTile(
          title: item.title,
          subtitle: item.subtitle,
          value: activeModelLabel ?? 'Setup',
          onTap: () => _openPage(const ModelManagerScreen()),
        ),
      SettingItemId.transcriptionLanguage => SettingsSegmentTile<String>(
          title: item.title,
          subtitle: item.subtitle,
          options: const [
            ('en_ur', 'Auto UR/EN'),
            ('ur', 'اردو · UR'),
            ('en', 'English'),
          ],
          selectedValue: settings.transcriptionLanguage,
          onSelected: (v) => ref
              .read(settingsControllerProvider.notifier)
              .setTranscriptionLanguage(v),
        ),
      SettingItemId.highAccuracyUrdu => SettingsToggleTile(
          title: item.title,
          subtitle: item.subtitle,
          value: settings.highAccuracyDecoding,
          onChanged: (v) => ref
              .read(settingsControllerProvider.notifier)
              .setHighAccuracyDecoding(v),
        ),
      SettingItemId.edgeHandle => SettingsToggleTile(
          title: item.title,
          subtitle: item.subtitle,
          value: _quickStatus.floatingBubbleEnabled,
          onChanged: (enable) => QuickCaptureHelper.toggleEdgeHandle(
            context,
            ref,
            enable: enable,
            canDrawOverlays: _quickStatus.canDrawOverlays,
            onRefresh: _refreshQuickCapture,
          ),
        ),
      SettingItemId.persistentNotification => SettingsToggleTile(
          title: item.title,
          subtitle: item.subtitle,
          value: _quickStatus.persistentNotificationEnabled,
          onChanged: (enable) => QuickCaptureHelper.togglePersistentNotification(
            context,
            ref,
            enable: enable,
            onRefresh: _refreshQuickCapture,
          ),
        ),
      SettingItemId.controlCenterTile => SettingsActionTile(
          title: item.title,
          subtitle: item.subtitle,
          actionLabel: 'Add Tile',
          onPressed: () =>
              QuickCaptureHelper.addControlCenterTile(context, ref),
        ),
      SettingItemId.batteryReliability => SettingsActionTile(
          title: item.title,
          subtitle: item.subtitle,
          actionLabel: 'Battery',
          onPressed: () =>
              ref.read(nativeBridgeProvider).openBatterySettings(),
        ),
      SettingItemId.globalHotkey => SettingsActionTile(
          title: item.title,
          subtitle: item.subtitle,
          actionLabel: _desktopStatus.hotkey,
          onPressed: () async {
            final chosen = await DesktopHotkeyDialog.show(
              context,
              currentHotkey: _desktopStatus.hotkey,
            );
            if (chosen == null || !mounted) return;
            await ref.read(nativeBridgeProvider).registerGlobalHotkey(chosen);
            await _refreshQuickCapture();
          },
        ),
      SettingItemId.hotkeyMode => SettingsSegmentTile<String>(
          title: item.title,
          subtitle: item.subtitle,
          options: const [
            ('toggle', 'Toggle'),
            ('push_to_talk', 'Push-to-talk'),
          ],
          selectedValue: _desktopStatus.hotkeyMode,
          onSelected: (mode) async {
            await ref.read(nativeBridgeProvider).setHotkeyMode(mode);
            await _refreshQuickCapture();
          },
        ),
      SettingItemId.desktopOverlayPill => SettingsToggleTile(
          title: item.title,
          subtitle: item.subtitle,
          value: _desktopStatus.showOverlayPill,
          onChanged: (v) async {
            await ref
                .read(nativeBridgeProvider)
                .setDesktopPreferences(showOverlayPill: v);
            await _refreshQuickCapture();
          },
        ),
      SettingItemId.autoCopyTranscript => SettingsToggleTile(
          title: item.title,
          subtitle: item.subtitle,
          value: _desktopStatus.autoCopyOnComplete,
          onChanged: (v) async {
            await ref
                .read(nativeBridgeProvider)
                .setDesktopPreferences(autoCopyOnComplete: v);
            await _refreshQuickCapture();
          },
        ),
      SettingItemId.autoPasteTranscript => SettingsToggleTile(
          title: item.title,
          subtitle: item.subtitle,
          value: _desktopStatus.autoPasteOnComplete,
          onChanged: (v) async {
            await ref
                .read(nativeBridgeProvider)
                .setDesktopPreferences(autoPasteOnComplete: v);
            await _refreshQuickCapture();
          },
        ),
      SettingItemId.launchAtLogin => SettingsToggleTile(
          title: item.title,
          subtitle: item.subtitle,
          value: _desktopStatus.launchAtLogin,
          onChanged: (v) async {
            await ref
                .read(nativeBridgeProvider)
                .setDesktopPreferences(launchAtLogin: v);
            await _refreshQuickCapture();
          },
        ),
      SettingItemId.minimizeToTray => SettingsToggleTile(
          title: item.title,
          subtitle: item.subtitle,
          value: _desktopStatus.minimizeToTray,
          onChanged: (v) async {
            await ref
                .read(nativeBridgeProvider)
                .setDesktopPreferences(minimizeToTray: v);
            await _refreshQuickCapture();
          },
        ),
      SettingItemId.themeMode => SettingsSegmentTile<String>(
          title: item.title,
          subtitle: item.subtitle,
          options: const [
            ('system', 'System'),
            ('light', 'Light'),
            ('dark', 'Dark'),
          ],
          selectedValue: settings.themeMode,
          onSelected: (v) =>
              ref.read(settingsControllerProvider.notifier).setThemeMode(v),
        ),
      SettingItemId.autoDeleteWav => SettingsToggleTile(
          title: item.title,
          subtitle: item.subtitle,
          value: settings.deleteAudioAfterTranscribe,
          onChanged: (v) => ref
              .read(settingsControllerProvider.notifier)
              .setDeleteAudioAfterTranscribe(v),
        ),
      SettingItemId.cpuThreads => SettingsSegmentTile<int?>(
          title: item.title,
          trailingValue: settings.overrideThreads == null
              ? 'Auto ($recommendedThreads)'
              : '${settings.overrideThreads} threads',
          options: const [
            (null, 'Auto'),
            (2, '2'),
            (4, '4'),
            (6, '6'),
          ],
          selectedValue: settings.overrideThreads,
          onSelected: (v) => ref
              .read(settingsControllerProvider.notifier)
              .setOverrideThreads(v),
        ),
      SettingItemId.exportBackupZip => SettingsActionTile(
          title: item.title,
          subtitle: item.subtitle,
          actionLabel: isExporting ? 'Wait…' : 'Export',
          onPressed: isExporting
              ? null
              : () => _openPage(const BackupPrivacySettingsPage()),
        ),
      SettingItemId.importBackupZip => SettingsActionTile(
          title: item.title,
          subtitle: item.subtitle,
          actionLabel: isExporting ? 'Wait…' : 'Import',
          onPressed: isExporting
              ? null
              : () async {
                  final outcome = await ref
                      .read(settingsControllerProvider.notifier)
                      .importBackupZip();
                  if (outcome != null && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(outcome.message)),
                    );
                  }
                },
        ),
      SettingItemId.deviceHardware ||
      SettingItemId.privacyOffline ||
      SettingItemId.homeWidgetGuide ||
      SettingItemId.quickTileGuide ||
      SettingItemId.instantCopyGuide ||
      SettingItemId.aboutApp =>
        SettingsNavigationTile(
          title: item.title,
          subtitle: item.subtitle,
          onTap: () => _openPage(activePage),
        ),
    };
  }

  Widget _pageForSection(SettingSectionId id) => switch (id) {
        SettingSectionId.models => const ModelManagerScreen(),
        SettingSectionId.transcription => const TranscriptionSettingsPage(),
        SettingSectionId.quickCapture => const QuickCaptureSettingsPage(),
        SettingSectionId.appearance => const AppearanceSettingsPage(),
        SettingSectionId.performance => const StoragePerformanceSettingsPage(),
        SettingSectionId.backup ||
        SettingSectionId.privacy =>
          const BackupPrivacySettingsPage(),
      };

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final settings =
        ref.watch(appSettingsProvider).value ?? const AppSettingsEntity();
    final isExporting = ref.watch(settingsControllerProvider);
    final activeModel = ref.watch(activeModelProvider);
    final recommendedThreads =
        ref.watch(optimalModelRecommendationProvider).value?.recommendedThreads ??
            4;

    final isSearching = _searchQuery.trim().isNotEmpty;
    final searchTakesOverBar = _isSearchFocused || isSearching;
    final canPop = Navigator.canPop(context);
    final searchMatches = isSearching
        ? SettingsRegistry.search(
            _searchQuery,
            isDesktop: PlatformCapabilities.isDesktop,
          )
        : const [];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                if (!searchTakesOverBar)
                  SliverAppBar(
                    floating: true,
                    snap: true,
                    pinned: false,
                    toolbarHeight: 54,
                    backgroundColor: palette.canvas,
                    surfaceTintColor: Colors.transparent,
                    titleSpacing: canPop ? 0 : AppTheme.space2,
                    title: const Text('Settings'),
                  ),

                if (searchTakesOverBar)
                  SliverAppBar(
                    pinned: true,
                    floating: false,
                    toolbarHeight: 62,
                    automaticallyImplyLeading: false,
                    backgroundColor: palette.canvas,
                    surfaceTintColor: Colors.transparent,
                    titleSpacing: AppTheme.space2,
                    title: _buildSearchField(context, isFocusedMode: true),
                  )
                else
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppTheme.space2,
                        2,
                        AppTheme.space2,
                        16,
                      ),
                      child: _buildSearchField(context, isFocusedMode: false),
                    ),
                  ),

                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTheme.space2,
                    0,
                    AppTheme.space2,
                    36,
                  ),
                  sliver: isSearching
                      ? _buildSearchResultsSliver(
                          context,
                          searchMatches.cast<SettingSearchMatch>(),
                          settings: settings,
                          isExporting: isExporting,
                          recommendedThreads: recommendedThreads,
                          activeModelLabel: activeModel?.engine.shortLabel,
                        )
                      : _buildHubSliver(
                          context,
                          settings: settings,
                          activeModelLabel: activeModel?.displayName,
                          activeEngineShort: activeModel?.engine.shortLabel,
                          recommendedThreads: recommendedThreads,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchResultsSliver(
    BuildContext context,
    List<SettingSearchMatch> matches, {
    required AppSettingsEntity settings,
    required bool isExporting,
    required int recommendedThreads,
    required String? activeModelLabel,
  }) {
    final palette = context.palette;
    if (matches.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 48),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.search_off_rounded,
                  size: 30,
                  color: palette.textSecondary,
                ),
                const SizedBox(height: 10),
                Text(
                  'No matching settings',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Try "urdu", "theme", "handle", "tile", or "backup".',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SliverList.separated(
      itemCount: matches.length,
      separatorBuilder: (_, _) => const SizedBox(height: 14),
      itemBuilder: (context, index) {
        final match = matches[index];
        return SettingsGroupCard(
          header: match.item.sectionLabel,
          children: [
            _buildSearchResultControl(
              match.item,
              settings: settings,
              isExporting: isExporting,
              recommendedThreads: recommendedThreads,
              activeModelLabel: activeModelLabel,
            ),
          ],
        );
      },
    );
  }

  Widget _buildHubSliver(
    BuildContext context, {
    required AppSettingsEntity settings,
    required String? activeModelLabel,
    required String? activeEngineShort,
    required int recommendedThreads,
  }) {
    final palette = context.palette;
    final quickCount = _quickStatus.activeCount;
    final quickValue = PlatformCapabilities.isDesktop
        ? _desktopStatus.hotkey
        : (quickCount == 0 ? 'Off' : '$quickCount on');
    final quickSubtitle = PlatformCapabilities.isDesktop
        ? 'Global shortcut, tray and paste'
        : 'Handle, tile and permissions';
    final perfValue = settings.overrideThreads == null
        ? 'Auto ($recommendedThreads)'
        : '${settings.overrideThreads} threads';

    return SliverList.list(
      children: [
        // Primary Models & Engines Entry Card
        SettingsGroupCard(
          header: 'Speech Engine',
          children: [
            SettingsNavigationTile(
              icon: Icons.memory_rounded,
              title: 'Models & Engines',
              subtitle: activeModelLabel ?? 'Download an offline speech model',
              value: activeEngineShort ?? 'Setup',
              onTap: () => _openPage(const ModelManagerScreen()),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // Core Experience Group
        SettingsGroupCard(
          header: 'Preferences',
          children: [
            SettingsNavigationTile(
              icon: Icons.translate_rounded,
              title: 'Transcription',
              subtitle: 'Language and Urdu accuracy',
              value: _languageSummary(settings.transcriptionLanguage),
              onTap: () => _openPage(const TranscriptionSettingsPage()),
            ),
            SettingsNavigationTile(
              icon: Icons.bolt_rounded,
              title: 'Quick Capture',
              subtitle: quickSubtitle,
              value: quickValue,
              onTap: () => _openPage(const QuickCaptureSettingsPage()),
            ),
            SettingsNavigationTile(
              icon: Icons.contrast_rounded,
              title: 'Appearance',
              subtitle: 'System, light and dark theme',
              value: _themeSummary(settings.themeMode),
              onTap: () => _openPage(const AppearanceSettingsPage()),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // System, Data & About Group
        SettingsGroupCard(
          header: 'System & Data',
          children: [
            SettingsNavigationTile(
              icon: Icons.tune_rounded,
              title: 'Performance & Storage',
              subtitle: 'CPU threads and WAV cleanup',
              value: perfValue,
              onTap: () => _openPage(const StoragePerformanceSettingsPage()),
            ),
            SettingsNavigationTile(
              icon: Icons.shield_outlined,
              title: 'Backup & Privacy',
              subtitle: 'ZIP backup, import and info',
              onTap: () => _openPage(const BackupPrivacySettingsPage()),
            ),
          ],
        ),
        const SizedBox(height: 28),
        Center(
          child: Text(
            '${AppConstants.appName} v1.0.0 · akhlasahmed.dev',
            style: TextStyle(
              color: palette.textTertiary,
              fontSize: 11.5,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ],
    );
  }
}
