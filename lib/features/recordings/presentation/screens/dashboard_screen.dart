import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../models/presentation/providers/model_manager_provider.dart';
import '../../../models/presentation/screens/model_manager_screen.dart';
import '../../../settings/presentation/screens/settings_screen.dart';
import '../../domain/entities/recording.dart';
import '../providers/recordings_provider.dart';
import '../providers/search_provider.dart';
import '../widgets/recording_card.dart';
import 'recording_detail_screen.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  final VoidCallback? onOpenModels;

  const DashboardScreen({
    super.key,
    this.onOpenModels,
  });

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _scrollController = ScrollController();
  bool _isLoadingMore = false;
  bool _isSearchFocused = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _searchFocusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (!mounted) return;
    if (_isSearchFocused != _searchFocusNode.hasFocus) {
      setState(() => _isSearchFocused = _searchFocusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchFocusNode.removeListener(_onFocusChange);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _exitSearch() {
    _searchController.clear();
    ref.read(searchQueryProvider.notifier).clear();
    _searchFocusNode.unfocus();
  }

  void _openModels() {
    final cb = widget.onOpenModels;
    if (cb != null) {
      cb();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ModelManagerScreen()),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
    );
  }

  void _onScroll() {
    if (_isLoadingMore) return;
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 280) {
      final isSearching = ref.read(searchQueryProvider).trim().isNotEmpty;
      if (isSearching) return;

      final loaded = ref.read(recordingsStreamProvider).value?.length ?? 0;
      final total = ref.read(recordingsTotalCountProvider).value ?? 0;
      if (loaded < total) {
        setState(() => _isLoadingMore = true);
        ref.read(recordingsPageLimitProvider.notifier).loadMore();
        Future<void>.delayed(const Duration(milliseconds: 280), () {
          if (mounted) setState(() => _isLoadingMore = false);
        });
      }
    }
  }

  Future<void> _onRefresh() async {
    await ref.read(captureControllerProvider.notifier).drainNativeQueue();
    ref.invalidate(recordingsStreamProvider);
    ref.invalidate(recordingsTotalCountProvider);
    if (ref.read(searchQueryProvider).trim().isNotEmpty) {
      ref.invalidate(searchResultsProvider);
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  Future<bool> _confirmDelete(Recording recording) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete recording?'),
        content: const Text(
          'Removes this transcript, tags, search index, and audio file permanently.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _deleteRecording(Recording recording) async {
    final confirmed = await _confirmDelete(recording);
    if (!confirmed || !mounted) return;
    final err = await ref
        .read(captureControllerProvider.notifier)
        .deleteRecording(recording.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err ?? 'Recording deleted.')),
    );
  }

  Future<void> _openFilterSheet() async {
    final current = ref.read(selectedTagFilterProvider);
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 10),
                  child: Text(
                    'Filter by Category',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                _FilterOptionTile(
                  label: 'All recordings',
                  icon: Icons.all_inbox_rounded,
                  selected: current == null,
                  onTap: () => Navigator.of(context).pop('__ALL__'),
                ),
                for (final tag in AppConstants.allTags)
                  _FilterOptionTile(
                    label: '#$tag',
                    icon: switch (tag) {
                      'task' => Icons.check_circle_outline_rounded,
                      'reminder' => Icons.notifications_none_rounded,
                      'shopping' => Icons.shopping_bag_outlined,
                      _ => Icons.lightbulb_outline_rounded,
                    },
                    selected: current == tag,
                    onTap: () => Navigator.of(context).pop(tag),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (selected == null) return;
    if (selected == '__ALL__') {
      ref.read(selectedTagFilterProvider.notifier).clear();
    } else {
      ref.read(selectedTagFilterProvider.notifier).select(selected);
    }
  }

  Widget _buildSearchField(BuildContext context, {required bool isFocusedMode}) {
    final palette = context.palette;
    final selectedTag = ref.watch(selectedTagFilterProvider);
    final isSearching = ref.watch(searchQueryProvider).trim().isNotEmpty;

    return TextField(
      controller: _searchController,
      focusNode: _searchFocusNode,
      onChanged: (value) => ref.read(searchQueryProvider.notifier).update(value),
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 14, color: palette.textPrimary),
      decoration: InputDecoration(
        hintText: 'Search transcripts...',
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
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isSearching)
              IconButton(
                tooltip: 'Clear search',
                onPressed: () {
                  _searchController.clear();
                  ref.read(searchQueryProvider.notifier).clear();
                },
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: palette.textSecondary,
                ),
              ),
            IconButton(
              tooltip: 'Filter category',
              onPressed: _openFilterSheet,
              icon: Icon(
                Icons.tune_rounded,
                size: 19,
                color: selectedTag != null
                    ? palette.textPrimary
                    : palette.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final captureState = ref.watch(captureControllerProvider);
    final activeModel = ref.watch(activeModelProvider);
    final selectedTag = ref.watch(selectedTagFilterProvider);
    final searchQuery = ref.watch(searchQueryProvider);
    final isSearching = searchQuery.trim().isNotEmpty;
    final searchTakesOverBar = _isSearchFocused || isSearching;
    final totalCount = ref.watch(recordingsTotalCountProvider).value ?? 0;

    final recordingsAsync = isSearching
        ? ref.watch(searchResultsProvider)
        : ref.watch(recordingsStreamProvider);

    ref.listen(captureControllerProvider, (previous, next) {
      final msg = next.statusMessage;
      if (msg != null && msg != previous?.statusMessage && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg)),
        );
        ref.read(captureControllerProvider.notifier).clearStatusMessage();
      }
    });

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _searchFocusNode.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.comma, control: true):
            _openSettings,
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_isSearchFocused || _searchController.text.isNotEmpty) {
            _exitSearch();
          }
        },
      },
      child: Focus(
        autofocus: false,
        child: Scaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: RefreshIndicator(
              onRefresh: _onRefresh,
              color: palette.textPrimary,
              backgroundColor: palette.card,
              child: CustomScrollView(
                controller: _scrollController,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
              // Animated top header: AppBar smoothly pushes up when search takes focus
              if (!searchTakesOverBar)
                SliverAppBar(
                  floating: true,
                  snap: true,
                  pinned: false,
                  toolbarHeight: 54,
                  backgroundColor: palette.canvas,
                  surfaceTintColor: Colors.transparent,
                  titleSpacing: AppTheme.space2,
                  title: const Text(AppConstants.appName),
                  actions: [
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: InkWell(
                        onTap: _openModels,
                        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: palette.card,
                            borderRadius:
                                BorderRadius.circular(AppTheme.pillRadius),
                            border: Border.all(color: palette.borderStrong),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                activeModel != null
                                    ? Icons.memory_rounded
                                    : Icons.download_rounded,
                                size: 13,
                                color: palette.textPrimary,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                activeModel != null
                                    ? activeModel.engine.shortLabel.toUpperCase()
                                    : 'Setup',
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: IconButton(
                        tooltip: 'Settings',
                        onPressed: _openSettings,
                        icon: Icon(
                          Icons.settings_outlined,
                          size: 21,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),

              // Search bar: inline collapsible when idle, pinned in AppBar's place when active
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
                      12,
                    ),
                    child: _buildSearchField(context, isFocusedMode: false),
                  ),
                ),

              if (selectedTag != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppTheme.space2,
                      0,
                      AppTheme.space2,
                      10,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: palette.surfaceHigh,
                          borderRadius:
                              BorderRadius.circular(AppTheme.pillRadius),
                          border: Border.all(color: palette.borderStrong),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '#$selectedTag',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 6),
                            GestureDetector(
                              onTap: () => ref
                                  .read(selectedTagFilterProvider.notifier)
                                  .clear(),
                              child: Icon(
                                Icons.close_rounded,
                                size: 13,
                                color: palette.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              ...recordingsAsync.when(
                loading: () => [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppTheme.space2,
                      6,
                      AppTheme.space2,
                      104,
                    ),
                    sliver: SliverList.separated(
                      itemCount: 3,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (_, _) => const RecordingCardSkeleton(),
                    ),
                  ),
                ],
                error: (_, _) => [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _ErrorState(
                      message:
                          'Could not load recordings from local storage. Tap Retry to refresh.',
                      onRetry: _onRefresh,
                    ),
                  ),
                ],
                data: (recordings) => _buildGroupedDataSlivers(
                  context,
                  recordings,
                  isSearching: isSearching,
                  hasTagFilter: selectedTag != null,
                  totalCount: totalCount,
                ),
              ),
            ],
          ),
            ),
          ),
        ),
      ),
      floatingActionButton: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: captureState.isRecording
            ? _RecordingFabPill(
                key: const ValueKey('fab_recording'),
                elapsedMs: captureState.elapsedMs,
                amplitude: captureState.amplitude,
                onStop: captureState.isBusy
                    ? null
                    : () async {
                        final err = await ref
                            .read(captureControllerProvider.notifier)
                            .stopCapture();
                        if (err != null && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(err)),
                          );
                        }
                      },
              )
            : SizedBox(
                key: const ValueKey('fab_idle'),
                width: 58,
                height: 58,
                child: FloatingActionButton(
                  heroTag: 'home_record_fab',
                  tooltip: 'Record voice note',
                  onPressed: captureState.isBusy
                      ? null
                      : () async {
                          final err = await ref
                              .read(captureControllerProvider.notifier)
                              .startCapture();
                          if (err != null && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(err)),
                            );
                          }
                        },
                  backgroundColor: palette.fabBg,
                  foregroundColor: palette.fabFg,
                  elevation: Theme.of(context).brightness == Brightness.dark
                      ? 3
                      : 2,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Icon(Icons.mic_rounded, size: 26),
                ),
              ),
      ),
    ),
      ),
    );
  }

  List<Widget> _buildGroupedDataSlivers(
    BuildContext context,
    List<Recording> recordings, {
    required bool isSearching,
    required bool hasTagFilter,
    required int totalCount,
  }) {
    final palette = context.palette;

    if (recordings.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 12, 28, 96),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: palette.card,
                      shape: BoxShape.circle,
                      border: Border.all(color: palette.border),
                    ),
                    child: Icon(
                      isSearching || hasTagFilter
                          ? Icons.search_off_rounded
                          : Icons.mic_none_rounded,
                      size: 25,
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isSearching || hasTagFilter
                        ? 'No matching recordings'
                        : 'No recordings yet',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isSearching || hasTagFilter
                        ? 'Try another keyword or clear your filter.'
                        : 'Tap the mic button below to record offline voice notes.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  if (hasTagFilter) ...[
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: () => ref
                          .read(selectedTagFilterProvider.notifier)
                          .clear(),
                      child: const Text('Clear Filter'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ];
    }

    final entries = <Object>[];
    String? lastDateKey;
    for (final rec in recordings) {
      final header = RecordingCard.formatDateHeader(rec.createdAt);
      if (header != lastDateKey) {
        lastDateKey = header;
        entries.add(header);
      }
      entries.add(rec);
    }

    final hasMore = !isSearching && recordings.length < totalCount;

    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.space2),
        sliver: SliverList.builder(
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            if (entry is String) {
              return Padding(
                padding: EdgeInsets.only(
                  top: index == 0 ? 4 : 20,
                  bottom: 12,
                  left: 2,
                ),
                child: Text(
                  entry,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    color: palette.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.2,
                  ),
                ),
              );
            }

            final rec = entry as Recording;
            return Padding(
              padding: const EdgeInsets.only(bottom: 11),
              child: Dismissible(
                key: ValueKey('rec_${rec.id}'),
                direction: DismissDirection.endToStart,
                confirmDismiss: (_) => _confirmDelete(rec),
                onDismissed: (_) async {
                  final err = await ref
                      .read(captureControllerProvider.notifier)
                      .deleteRecording(rec.id);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(err ?? 'Recording deleted.')),
                    );
                  }
                },
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 22),
                  decoration: BoxDecoration(
                    color: palette.surfaceHigh,
                    borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                    border: Border.all(color: palette.borderStrong),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.delete_outline_rounded,
                        color: palette.textPrimary,
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Delete',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                child: RecordingCard(
                  recording: rec,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          RecordingDetailScreen(recordingId: rec.id),
                    ),
                  ),
                  onPinToggle: () => ref
                      .read(captureControllerProvider.notifier)
                      .togglePin(rec.id, rec.isPinned),
                  onDelete: () => _deleteRecording(rec),
                  onCopyTranscript: rec.hasTranscript
                      ? () {
                          Clipboard.setData(
                            ClipboardData(text: rec.transcriptText!.trim()),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Transcript copied.'),
                            ),
                          );
                        }
                      : null,
                  onShare: () => Share.share(
                    rec.hasTranscript
                        ? rec.transcriptText!.trim()
                        : rec.toMarkdown(),
                    subject: 'Sadaa Transcript',
                  ),
                  onRetranscribe: () async {
                    final err = await ref
                        .read(captureControllerProvider.notifier)
                        .retranscribe(rec.id);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            err ?? 'Re-queued for offline transcription.',
                          ),
                        ),
                      );
                    }
                  },
                ),
              ),
            );
          },
        ),
      ),
      // Clean bottom spacing for pagination spinner — NO bottom count text
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTheme.space2,
            12,
            AppTheme.space2,
            108,
          ),
          child: hasMore
              ? Center(
                  child: _isLoadingMore
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: palette.textSecondary,
                          ),
                        )
                      : OutlinedButton(
                          onPressed: () {
                            setState(() => _isLoadingMore = true);
                            ref
                                .read(recordingsPageLimitProvider.notifier)
                                .loadMore();
                            Future<void>.delayed(
                              const Duration(milliseconds: 280),
                              () {
                                if (mounted) {
                                  setState(() => _isLoadingMore = false);
                                }
                              },
                            );
                          },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                          ),
                          child: const Text(
                            'Load more',
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ),
                )
              : const SizedBox.shrink(),
        ),
      ),
    ];
  }
}

class _FilterOptionTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _FilterOptionTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: selected ? palette.pillSelectedBg : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        border: Border.all(
          color: selected ? palette.pillSelectedBg : palette.border,
        ),
      ),
      child: ListTile(
        dense: true,
        shape: const StadiumBorder(),
        leading: Icon(
          icon,
          color: selected ? palette.pillSelectedFg : palette.textSecondary,
          size: 18,
        ),
        title: Text(
          label,
          style: TextStyle(
            color: selected ? palette.pillSelectedFg : palette.textPrimary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            fontSize: 13.5,
          ),
        ),
        trailing: selected
            ? Icon(Icons.check_rounded, color: palette.pillSelectedFg, size: 18)
            : null,
        onTap: onTap,
      ),
    );
  }
}

class _RecordingFabPill extends StatelessWidget {
  final int elapsedMs;
  final double amplitude;
  final VoidCallback? onStop;

  const _RecordingFabPill({
    super.key,
    required this.elapsedMs,
    required this.amplitude,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final level = amplitude.clamp(0.08, 1.0);
    const factors = [0.52, 1.0, 0.78, 0.44];

    return Material(
      color: palette.fabRecordingBg,
      elevation: Theme.of(context).brightness == Brightness.dark ? 4 : 3,
      shape: StadiumBorder(
        side: BorderSide(color: palette.borderStrong, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onStop,
        customBorder: const StadiumBorder(),
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 18,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    for (var i = 0; i < factors.length; i++) ...[
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 95),
                        curve: Curves.easeOutCubic,
                        width: 3,
                        height: (4.0 + 13.0 * level * factors[i]).clamp(4.0, 17.0),
                        decoration: BoxDecoration(
                          color: palette.fabRecordingFg,
                          borderRadius:
                              BorderRadius.circular(AppTheme.pillRadius),
                        ),
                      ),
                      if (i < factors.length - 1) const SizedBox(width: 2.5),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 11),
              Text(
                RecordingCard.formatDuration(elapsedMs),
                style: TextStyle(
                  color: palette.fabRecordingFg,
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                Icons.stop_rounded,
                size: 19,
                color: palette.fabRecordingFg,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.space4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: palette.surfaceHigh,
                shape: BoxShape.circle,
                border: Border.all(color: palette.border),
              ),
              child: Icon(
                Icons.error_outline_rounded,
                color: palette.textPrimary,
                size: 22,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
