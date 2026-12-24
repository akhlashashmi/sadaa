import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../hardware/domain/entities/device_profile.dart';
import '../../../hardware/domain/usecases/select_optimal_model_usecase.dart';
import '../../../hardware/presentation/providers/hardware_provider.dart';
import '../../../recordings/presentation/widgets/recording_card.dart';
import '../../domain/entities/whisper_model.dart';
import '../providers/model_manager_provider.dart';

class ModelManagerScreen extends ConsumerStatefulWidget {
  const ModelManagerScreen({super.key});

  @override
  ConsumerState<ModelManagerScreen> createState() => _ModelManagerScreenState();
}

class _ModelManagerScreenState extends ConsumerState<ModelManagerScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  ModelEngine? _selectedEngine;
  String _searchQuery = '';
  bool _isSearchFocused = false;

  @override
  void initState() {
    super.initState();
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
    _searchFocusNode.removeListener(_onFocusChange);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _exitSearch() {
    _searchController.clear();
    setState(() => _searchQuery = '');
    _searchFocusNode.unfocus();
  }

  Future<void> _confirmDelete(WhisperModel model) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${model.displayName}?'),
        content: Text(
          'Deletes ${model.sizeMb.toStringAsFixed(1)} MB of ${model.engine.shortLabel} weights from this device. You can re-download anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final err = await ref
        .read(modelManagerControllerProvider.notifier)
        .deleteModel(model.id);
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  Future<void> _activate(WhisperModel model) async {
    final err = await ref
        .read(modelManagerControllerProvider.notifier)
        .activateModel(model.id);
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  Future<void> _openEngineFilterSheet() async {
    final palette = context.palette;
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
                    'Filter by Engine',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                _EngineOptionTile(
                  label: 'All engines',
                  subtitle: 'Show every supported on-device model',
                  selected: _selectedEngine == null,
                  onTap: () => Navigator.of(context).pop('__ALL__'),
                ),
                for (final engine in ModelEngine.values)
                  _EngineOptionTile(
                    label: engine.displayLabel,
                    subtitle: _engineShortSubtitle(engine),
                    selected: _selectedEngine == engine,
                    onTap: () => Navigator.of(context).pop(engine.name),
                  ),
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.only(left: 6, top: 2),
                  child: Text(
                    'All downloads resume and verify SHA-256 offline.',
                    style: TextStyle(
                      color: palette.textTertiary,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (selected == null || !mounted) return;
    setState(() {
      if (selected == '__ALL__') {
        _selectedEngine = null;
      } else {
        _selectedEngine = ModelEngine.values.firstWhere(
          (e) => e.name == selected,
          orElse: () => ModelEngine.whisperCpp,
        );
      }
    });
  }

  String _engineShortSubtitle(ModelEngine engine) => switch (engine) {
        ModelEngine.whisperCpp => 'Best Urdu + English accuracy',
        ModelEngine.moonshine => 'Fast English, Arabic & Spanish',
        ModelEngine.parakeetTdt => 'Punctuated English & European',
        ModelEngine.zipformer => 'Tiny, instant low-RAM English',
        ModelEngine.senseVoice => 'Chinese, English, JP, KO & YUE',
        ModelEngine.omnilingual => '1,600+ languages incl. Urdu',
      };

  List<WhisperModel> _filterModels(List<WhisperModel> models) {
    final q = _searchQuery.trim().toLowerCase();
    return models.where((m) {
      if (_selectedEngine != null && m.engine != _selectedEngine) {
        return false;
      }
      if (q.isEmpty) return true;
      return m.displayName.toLowerCase().contains(q) ||
          m.id.toLowerCase().contains(q) ||
          m.engine.displayLabel.toLowerCase().contains(q) ||
          m.engine.shortLabel.toLowerCase().contains(q) ||
          m.languagesLabel.toLowerCase().contains(q) ||
          m.quantization.toLowerCase().contains(q);
    }).toList(growable: false);
  }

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
        hintText: 'Search models or languages...',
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
            if (hasQuery)
              IconButton(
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
              ),
            IconButton(
              tooltip: 'Filter engine',
              onPressed: _openEngineFilterSheet,
              icon: Icon(
                Icons.tune_rounded,
                size: 19,
                color: _selectedEngine != null
                    ? palette.textPrimary
                    : palette.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _recommendedLabel(
    WhisperModel model,
    OptimalModelRecommendation? rec,
  ) {
    if (rec == null) return null;
    if (model.id == rec.recommendedModelId) return 'Best Urdu';
    if (model.id == rec.recommendedFastEnglishModelId) return 'Fast EN';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final profileAsync = ref.watch(deviceProfileProvider);
    final recAsync = ref.watch(optimalModelRecommendationProvider);
    final modelsAsync = ref.watch(modelsStreamProvider);
    final managerState = ref.watch(modelManagerControllerProvider);
    final useCase = ref.watch(selectOptimalModelUseCaseProvider);

    final isSearching = _searchQuery.trim().isNotEmpty;
    final searchTakesOverBar = _isSearchFocused || isSearching;
    final canPop = Navigator.canPop(context);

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
            // Matching Recordings screen: AppBar pushes away when search is active
            if (!searchTakesOverBar)
              SliverAppBar(
                floating: true,
                snap: true,
                pinned: false,
                toolbarHeight: 54,
                backgroundColor: palette.canvas,
                surfaceTintColor: Colors.transparent,
                titleSpacing: canPop ? 0 : AppTheme.space2,
                title: const Text('Models'),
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
                    12,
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
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  // Active engine filter indicator (only when filtered)
                  if (_selectedEngine != null) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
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
                              _selectedEngine!.displayLabel,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 6),
                            GestureDetector(
                              onTap: () =>
                                  setState(() => _selectedEngine = null),
                              child: Icon(
                                Icons.close_rounded,
                                size: 14,
                                color: palette.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  // Show device profile & recommended picks only in browse mode
                  if (!searchTakesOverBar && _selectedEngine == null) ...[
                    profileAsync.when(
                      loading: () => const RecordingCardSkeleton(),
                      error: (_, _) => Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppTheme.space2),
                          child: Text(
                            'Hardware profile unavailable.',
                            style: TextStyle(color: palette.textSecondary),
                          ),
                        ),
                      ),
                      data: (profile) => _HardwareProfileCard(
                        profile: profile,
                        recommendation: recAsync.value,
                      ),
                    ),
                    if (recAsync.value != null && modelsAsync.value != null) ...[
                      const SizedBox(height: 12),
                      _RecommendedPicksCard(
                        recommendation: recAsync.value!,
                        models: modelsAsync.value!,
                        progressByModelId: managerState.progressByModelId,
                        onDownload: (id) => ref
                            .read(modelManagerControllerProvider.notifier)
                            .startOrResumeDownload(id),
                        onPause: (id) => ref
                            .read(modelManagerControllerProvider.notifier)
                            .pauseDownload(id),
                        onActivate: _activate,
                      ),
                    ],
                    const SizedBox(height: 8),
                  ],

                  if (managerState.lastError != null) ...[
                    Container(
                      margin: const EdgeInsets.only(top: 8, bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: palette.surfaceHigh,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: palette.border),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            color: palette.textPrimary,
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              managerState.lastError!,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => ref
                                .read(modelManagerControllerProvider.notifier)
                                .clearError(),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: palette.textPrimary,
                            ),
                            style: IconButton.styleFrom(
                              minimumSize: const Size(30, 30),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  modelsAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Column(
                        children: [
                          RecordingCardSkeleton(),
                          SizedBox(height: AppTheme.space1_5),
                          RecordingCardSkeleton(),
                        ],
                      ),
                    ),
                    error: (_, _) => Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppTheme.space2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Could not read local model catalog.',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  ref.invalidate(modelsStreamProvider),
                              icon: const Icon(Icons.refresh_rounded, size: 17),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    data: (allModels) {
                      final filtered = _filterModels(allModels);
                      if (filtered.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: Column(
                            children: [
                              Icon(
                                Icons.search_off_rounded,
                                size: 30,
                                color: palette.textSecondary,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'No matching models',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Try searching by name, engine, or language.',
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      final rec = recAsync.value;
                      final profile = profileAsync.value;

                      // Group filtered models cleanly by engine
                      final grouped = <ModelEngine, List<WhisperModel>>{};
                      for (final m in filtered) {
                        grouped.putIfAbsent(m.engine, () => []).add(m);
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final entry in grouped.entries) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(2, 16, 2, 10),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Expanded(
                                    child: Text(
                                      entry.key.displayLabel,
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${entry.value.length} ${entry.value.length == 1 ? 'model' : 'models'}',
                                    style: TextStyle(
                                      color: palette.textTertiary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            for (var i = 0; i < entry.value.length; i++) ...[
                              _ModelCard(
                                model: entry.value[i],
                                statusTag:
                                    _recommendedLabel(entry.value[i], rec),
                                isAboveTier: (rec != null &&
                                        useCase.isAboveHardwareTier(
                                          deviceTier: rec.tier,
                                          modelTier: entry.value[i].targetTier,
                                        )) ||
                                    (profile != null &&
                                        profile.totalRamMb <
                                            entry.value[i].minRamMb),
                                progress: managerState
                                    .progressByModelId[entry.value[i].id],
                                onDownloadOrResume: () => ref
                                    .read(
                                      modelManagerControllerProvider.notifier,
                                    )
                                    .startOrResumeDownload(entry.value[i].id),
                                onPause: () => ref
                                    .read(
                                      modelManagerControllerProvider.notifier,
                                    )
                                    .pauseDownload(entry.value[i].id),
                                onActivate: () => _activate(entry.value[i]),
                                onDelete: () => _confirmDelete(entry.value[i]),
                              ),
                              if (i < entry.value.length - 1)
                                const SizedBox(height: AppTheme.space1_5),
                            ],
                          ],
                        ],
                      );
                    },
                  ),
                ]),
              ),
            ),
          ],
        ),
          ),
        ),
      ),
    );
  }
}

class _EngineOptionTile extends StatelessWidget {
  final String label;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _EngineOptionTile({
    required this.label,
    required this.subtitle,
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
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? palette.pillSelectedBg : palette.border,
        ),
      ),
      child: ListTile(
        dense: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          label,
          style: TextStyle(
            color: selected ? palette.pillSelectedFg : palette.textPrimary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            fontSize: 13.5,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            color: selected
                ? palette.pillSelectedFg.withValues(alpha: 0.72)
                : palette.textSecondary,
            fontSize: 11.5,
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

/// Minimalistic, metrically-aligned device hardware card with NO leading icon box.
class _HardwareProfileCard extends StatelessWidget {
  final DeviceProfile profile;
  final OptimalModelRecommendation? recommendation;

  const _HardwareProfileCard({
    required this.profile,
    this.recommendation,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        recommendation?.tier.displayLabel ??
                            'Profiling device…',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        profile.socModel,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (recommendation != null)
                  Text(
                    '${recommendation!.recommendedThreads} threads',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(height: 1),
            ),
            Row(
              children: [
                Expanded(
                  child: _MetricCell(
                    label: 'ARCH',
                    value: profile.isArm64 ? 'arm64-v8a' : '32-bit',
                  ),
                ),
                Expanded(
                  child: _MetricCell(
                    label: 'MEMORY',
                    value: '${(profile.totalRamMb / 1024).toStringAsFixed(1)} GB',
                  ),
                ),
                Expanded(
                  child: _MetricCell(
                    label: 'CORES',
                    value: '${profile.cpuCores}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _MetricCell(
                    label: 'NEON',
                    value: profile.hasNeon ? 'Yes' : 'No',
                  ),
                ),
                Expanded(
                  child: _MetricCell(
                    label: 'FP16',
                    value: profile.hasFp16 ? 'Yes' : 'No',
                  ),
                ),
                Expanded(
                  child: _MetricCell(
                    label: 'DOTPROD',
                    value: profile.hasDotProd ? 'Yes' : 'No',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  final String label;
  final String value;

  const _MetricCell({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.textTertiary,
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _RecommendedPicksCard extends StatelessWidget {
  final OptimalModelRecommendation recommendation;
  final List<WhisperModel> models;
  final Map<String, ModelDownloadProgress> progressByModelId;
  final ValueChanged<String> onDownload;
  final ValueChanged<String> onPause;
  final ValueChanged<WhisperModel> onActivate;

  const _RecommendedPicksCard({
    required this.recommendation,
    required this.models,
    required this.progressByModelId,
    required this.onDownload,
    required this.onPause,
    required this.onActivate,
  });

  WhisperModel? _find(String id) {
    for (final m in models) {
      if (m.id == id) return m;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final urModel = _find(recommendation.recommendedModelId);
    final fastEnModel = _find(recommendation.recommendedFastEnglishModelId);
    if (urModel == null && fastEnModel == null) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Recommended for your device',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (urModel != null) ...[
              const SizedBox(height: 12),
              _QuickPickRow(
                tag: 'URDU + ENGLISH',
                model: urModel,
                progress: progressByModelId[urModel.id],
                onDownload: () => onDownload(urModel.id),
                onPause: () => onPause(urModel.id),
                onActivate: () => onActivate(urModel),
              ),
            ],
            if (urModel != null && fastEnModel != null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1),
              ),
            if (fastEnModel != null)
              _QuickPickRow(
                tag: 'FAST ENGLISH',
                model: fastEnModel,
                progress: progressByModelId[fastEnModel.id],
                onDownload: () => onDownload(fastEnModel.id),
                onPause: () => onPause(fastEnModel.id),
                onActivate: () => onActivate(fastEnModel),
              ),
          ],
        ),
      ),
    );
  }
}

class _QuickPickRow extends StatelessWidget {
  final String tag;
  final WhisperModel model;
  final ModelDownloadProgress? progress;
  final VoidCallback onDownload;
  final VoidCallback onPause;
  final VoidCallback onActivate;

  const _QuickPickRow({
    required this.tag,
    required this.model,
    required this.progress,
    required this.onDownload,
    required this.onPause,
    required this.onActivate,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final phase = progress?.phase ?? ModelDownloadPhase.idle;
    final isDownloading = phase == ModelDownloadPhase.downloading;
    final isVerifying = phase == ModelDownloadPhase.verifying;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tag,
                style: TextStyle(
                  color: palette.textTertiary,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                model.displayName,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${model.engine.shortLabel} · ${model.sizeMb.toStringAsFixed(0)} MB',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        if (model.isActive)
          Text(
            'Active',
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          )
        else if (model.isDownloaded)
          OutlinedButton(
            onPressed: onActivate,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(64, 34),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('Use'),
          )
        else if (isDownloading)
          OutlinedButton(
            onPressed: onPause,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(64, 34),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Text('${((progress?.fraction ?? 0) * 100).round()}%'),
          )
        else if (isVerifying)
          Text(
            'Verifying…',
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 11.5,
            ),
          )
        else
          FilledButton(
            onPressed: onDownload,
            style: FilledButton.styleFrom(
              minimumSize: const Size(64, 34),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('Get'),
          ),
      ],
    );
  }
}

/// Clean, zero-chip, zero-overflow model card with consistent hierarchy and 38dp action row.
class _ModelCard extends StatelessWidget {
  final WhisperModel model;
  final String? statusTag;
  final bool isAboveTier;
  final ModelDownloadProgress? progress;
  final VoidCallback onDownloadOrResume;
  final VoidCallback onPause;
  final VoidCallback onActivate;
  final VoidCallback onDelete;

  const _ModelCard({
    required this.model,
    this.statusTag,
    required this.isAboveTier,
    this.progress,
    required this.onDownloadOrResume,
    required this.onPause,
    required this.onActivate,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final phase = progress?.phase ?? ModelDownloadPhase.idle;
    final isDownloading = phase == ModelDownloadPhase.downloading;
    final isVerifying = phase == ModelDownloadPhase.verifying;
    final isPaused = phase == ModelDownloadPhase.paused;
    final isFailed = phase == ModelDownloadPhase.failed;
    final minRamGb = (model.minRamMb / 1024).toStringAsFixed(0);

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        side: BorderSide(
          color: model.isActive ? palette.borderStrong : palette.border,
          width: 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Full-width title — no oversized badge chip crowding it
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    model.displayName,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.15,
                    ),
                  ),
                ),
                if (model.isActive) ...[
                  const SizedBox(width: 8),
                  Text(
                    'Active',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ] else if (statusTag != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    statusTag!,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 4),
            // Languages line wraps naturally — never truncated mid-word
            Text(
              model.languagesLabel,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 12.5,
                height: 1.32,
              ),
            ),
            const SizedBox(height: 10),
            // Clean 3-column metric row — exact alignment, zero overflow
            Row(
              children: [
                Expanded(
                  child: _CardSpec(
                    label: 'SIZE',
                    value: '${model.sizeMb.toStringAsFixed(0)} MB',
                  ),
                ),
                Expanded(
                  child: _CardSpec(
                    label: 'FORMAT',
                    value: model.quantization,
                  ),
                ),
                Expanded(
                  child: _CardSpec(
                    label: 'RAM',
                    value: '$minRamGb GB+',
                  ),
                ),
              ],
            ),

            if (isAboveTier && !model.isDownloaded) ...[
              const SizedBox(height: 8),
              Text(
                'May run slower on this device.',
                style: TextStyle(
                  color: palette.textTertiary,
                  fontSize: 11.5,
                ),
              ),
            ],

            if (isDownloading || isVerifying || isPaused) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                child: LinearProgressIndicator(
                  value: isVerifying ? null : progress?.fraction,
                  minHeight: 5,
                  backgroundColor: palette.trackInactive,
                  color: palette.accent,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isVerifying
                          ? 'Verifying SHA-256…'
                          : isPaused
                              ? 'Paused — ready to resume'
                              : '${((progress?.receivedBytes ?? 0) / (1024 * 1024)).toStringAsFixed(1)} / ${model.sizeMb.toStringAsFixed(1)} MB',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 11.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (!isVerifying) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${((progress?.fraction ?? 0) * 100).toStringAsFixed(0)}%',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ],

            if (isFailed && progress?.errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                progress!.errorMessage!,
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 11.5,
                ),
              ),
            ],

            const SizedBox(height: 12),

            // Uniform 38dp bottom action row across all states
            SizedBox(
              height: 38,
              child: Row(
                children: [
                  if (model.isDownloaded) ...[
                    if (model.isActive)
                      Expanded(
                        child: Row(
                          children: [
                            Icon(
                              Icons.check_circle_outline_rounded,
                              size: 16,
                              color: palette.textPrimary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Ready · SHA-256 verified',
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Expanded(
                        child: OutlinedButton(
                          onPressed: onActivate,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            textStyle: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          child: const Text('Use Model'),
                        ),
                      ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 38,
                      height: 38,
                      child: IconButton.outlined(
                        tooltip: 'Remove model',
                        onPressed: onDelete,
                        style: IconButton.styleFrom(
                          padding: EdgeInsets.zero,
                          side: BorderSide(color: palette.borderStrong),
                          shape: const CircleBorder(),
                        ),
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          color: palette.textPrimary,
                          size: 17,
                        ),
                      ),
                    ),
                  ] else if (isDownloading) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onPause,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        icon: const Icon(Icons.pause_rounded, size: 16),
                        label: const Text('Pause'),
                      ),
                    ),
                  ] else if (isVerifying) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: null,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 38),
                        ),
                        child: const Text(
                          'Verifying…',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ),
                  ] else ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onDownloadOrResume,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          backgroundColor: palette.surfaceHigh,
                          side: BorderSide(color: palette.borderStrong),
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        icon: Icon(
                          isPaused
                              ? Icons.play_arrow_rounded
                              : Icons.download_rounded,
                          size: 16,
                        ),
                        label: Text(
                          isPaused
                              ? 'Resume'
                              : (isFailed ? 'Retry' : 'Download'),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CardSpec extends StatelessWidget {
  final String label;
  final String value;

  const _CardSpec({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.textTertiary,
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.55,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
