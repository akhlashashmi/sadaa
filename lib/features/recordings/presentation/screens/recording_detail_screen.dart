import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:share_plus/share_plus.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../hardware/presentation/providers/hardware_provider.dart';
import '../../domain/entities/recording.dart';
import '../../domain/entities/recording_state.dart';
import '../providers/recordings_provider.dart';
import '../widgets/recording_card.dart';

class RecordingDetailScreen extends ConsumerStatefulWidget {
  final String recordingId;

  const RecordingDetailScreen({
    super.key,
    required this.recordingId,
  });

  @override
  ConsumerState<RecordingDetailScreen> createState() =>
      _RecordingDetailScreenState();
}

class _RecordingDetailScreenState extends ConsumerState<RecordingDetailScreen> {
  StreamSubscription<dynamic>? _playbackSub;
  bool _isPlaying = false;
  int _positionMs = 0;
  int _durationMs = 0;

  @override
  void initState() {
    super.initState();
    final bridge = ref.read(nativeBridgeProvider);
    _playbackSub = bridge.events.listen((event) {
      if (!mounted) return;
      if (event.type == 'playback_tick') {
        setState(() {
          _isPlaying = true;
          _positionMs = event.positionMs ?? _positionMs;
          _durationMs = event.durationMs ?? _durationMs;
        });
      } else if (event.type == 'playback_completed') {
        setState(() {
          _isPlaying = false;
          _positionMs = 0;
        });
      }
    });
  }

  @override
  void dispose() {
    _playbackSub?.cancel();
    ref.read(nativeBridgeProvider).stopAudio();
    super.dispose();
  }

  Future<void> _togglePlayback(Recording recording) async {
    final bridge = ref.read(nativeBridgeProvider);
    if (_isPlaying) {
      await bridge.pauseAudio();
      if (mounted) setState(() => _isPlaying = false);
      return;
    }

    final result = await bridge.playAudio(recording.audioPath);
    result.fold(
      onSuccess: (durMs) {
        if (mounted) {
          setState(() {
            _isPlaying = true;
            _durationMs = durMs > 0 ? durMs : recording.durationMs;
          });
        }
      },
      onFailure: (failure) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(failure.message)),
          );
        }
      },
    );
  }

  Future<void> _confirmDelete(Recording recording) async {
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
    if (confirmed != true || !mounted) return;

    final err = await ref
        .read(captureControllerProvider.notifier)
        .deleteRecording(recording.id);
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final detailAsync = ref.watch(recordingDetailProvider(widget.recordingId));

    return detailAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(toolbarHeight: 54, title: const Text('Recording')),
        body: const Padding(
          padding: EdgeInsets.all(AppTheme.space2),
          child: RecordingCardSkeleton(),
        ),
      ),
      error: (err, _) => Scaffold(
        appBar: AppBar(toolbarHeight: 54, title: const Text('Recording')),
        body: Center(child: Text('Error: $err')),
      ),
      data: (recording) {
        if (recording == null) {
          return Scaffold(
            appBar: AppBar(toolbarHeight: 54, title: const Text('Recording')),
            body: const Center(child: Text('Recording no longer exists.')),
          );
        }

        final audioExists = File(recording.audioPath).existsSync();
        final effectiveDuration =
            _durationMs > 0 ? _durationMs : recording.durationMs;
        final text = recording.hasTranscript
            ? recording.transcriptText!.trim()
            : recording.titleSnippet;
        final isRtl = AppConstants.containsUrduOrRtlScript(text);

        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 54,
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  RecordingCard.formatDateHeader(recording.createdAt),
                  style: TextStyle(
                    fontFamily: 'Inter',
                    color: palette.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.25,
                  ),
                ),
                Text(
                  DateFormat('h:mm a').format(recording.createdAt) +
                      (effectiveDuration > 0
                          ? ' · ${RecordingCard.formatDuration(effectiveDuration)}'
                          : ''),
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w400,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: AppTheme.space2),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: palette.surfaceHigh,
                    borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                    border: Border.all(color: palette.border),
                  ),
                  child: Text(
                    recording.state.displayLabel,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 740),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppTheme.space2,
                  8,
                  AppTheme.space2,
                  AppTheme.space4,
                ),
                children: [
              if (recording.state == RecordingState.transcribing) ...[
                Consumer(
                  builder: (context, ref, _) {
                    final cap = ref.watch(captureControllerProvider);
                    final matches = cap.transcribingRecordingId == recording.id &&
                        cap.transcribingTotalChunks > 0;
                    final label = matches
                        ? 'Transcribing part ${cap.transcribingChunk}/${cap.transcribingTotalChunks} (${cap.transcribingPercent}%)'
                        : 'Preparing offline transcription…';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      label,
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => ref
                                        .read(captureControllerProvider.notifier)
                                        .cancelActiveTranscription(),
                                    style: TextButton.styleFrom(
                                      minimumSize: Size.zero,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    child: const Text('Pause'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              LinearProgressIndicator(
                                value: matches
                                    ? (cap.transcribingPercent / 100.0)
                                        .clamp(0.0, 1.0)
                                    : null,
                                minHeight: 3,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ] else if (recording.lastError != null &&
                  recording.lastError!.trim().isNotEmpty &&
                  recording.state != RecordingState.completed) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Text(
                        recording.lastError!.trim(),
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              // Compact Audio Player Card (top)
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          IconButton.filled(
                            onPressed: audioExists
                                ? () => _togglePlayback(recording)
                                : null,
                            style: IconButton.styleFrom(
                              backgroundColor: palette.accent,
                              foregroundColor: palette.onAccent,
                              disabledBackgroundColor: palette.disabledBg,
                              disabledForegroundColor: palette.disabledFg,
                              minimumSize: const Size(42, 42),
                              shape: const CircleBorder(),
                            ),
                            icon: Icon(
                              _isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              children: [
                                SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2.5,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 5.5,
                                    ),
                                    overlayShape: const RoundSliderOverlayShape(
                                      overlayRadius: 12,
                                    ),
                                  ),
                                  child: Slider(
                                    value: effectiveDuration > 0
                                        ? _positionMs
                                            .clamp(0, effectiveDuration)
                                            .toDouble()
                                        : 0,
                                    max: effectiveDuration > 0
                                        ? effectiveDuration.toDouble()
                                        : 1,
                                    onChanged: audioExists
                                        ? (value) {
                                            final ms = value.round();
                                            setState(() => _positionMs = ms);
                                            ref
                                                .read(nativeBridgeProvider)
                                                .seekAudio(ms);
                                          }
                                        : null,
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        RecordingCard.formatDuration(
                                          _positionMs,
                                        ),
                                        style: TextStyle(
                                          color: palette.textSecondary,
                                          fontSize: 11,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        RecordingCard.formatDuration(
                                          effectiveDuration,
                                        ),
                                        style: TextStyle(
                                          color: palette.textSecondary,
                                          fontSize: 11,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (!audioExists) ...[
                        const SizedBox(height: 6),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            'Original audio file is no longer on disk.',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Unified Single-Instance Circular Action Row (NO duplicate buttons!)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _CircularActionButton(
                      icon: Icons.copy_rounded,
                      label: 'Copy',
                      onTap: recording.hasTranscript
                          ? () {
                              Clipboard.setData(
                                ClipboardData(
                                  text: recording.transcriptText!.trim(),
                                ),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Transcript copied.'),
                                ),
                              );
                            }
                          : null,
                    ),
                    _CircularActionButton(
                      icon: Icons.ios_share_rounded,
                      label: 'Share',
                      onTap: () {
                        if (!audioExists) {
                          Share.share(
                            recording.toMarkdown(),
                            subject: 'Sadaa Transcript',
                          );
                          return;
                        }
                        showModalBottomSheet<void>(
                          context: context,
                          builder: (sheetCtx) => SafeArea(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ListTile(
                                  leading: const Icon(Icons.description_outlined),
                                  title: const Text('Share transcript'),
                                  onTap: () {
                                    Navigator.of(sheetCtx).pop();
                                    Share.share(
                                      recording.toMarkdown(),
                                      subject: 'Sadaa Transcript',
                                    );
                                  },
                                ),
                                ListTile(
                                  leading: const Icon(Icons.audio_file_outlined),
                                  title: const Text('Share audio file'),
                                  onTap: () {
                                    Navigator.of(sheetCtx).pop();
                                    final isM4a = recording.audioPath
                                        .toLowerCase()
                                        .endsWith('.m4a');
                                    Share.shareXFiles(
                                      [
                                        XFile(
                                          recording.audioPath,
                                          mimeType: isM4a
                                              ? 'audio/mp4'
                                              : 'audio/wav',
                                        ),
                                      ],
                                      subject: 'Sadaa Audio',
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    _CircularActionButton(
                      icon: recording.isPinned
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                      label: recording.isPinned ? 'Pinned' : 'Pin',
                      active: recording.isPinned,
                      onTap: () => ref
                          .read(captureControllerProvider.notifier)
                          .togglePin(recording.id, recording.isPinned),
                    ),
                    _CircularActionButton(
                      icon: Icons.refresh_rounded,
                      label: 'Retry',
                      onTap: audioExists
                          ? () async {
                              final err = await ref
                                  .read(captureControllerProvider.notifier)
                                  .retranscribe(recording.id);
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    err ?? 'Re-queued for transcription.',
                                  ),
                                ),
                              );
                            }
                          : null,
                    ),
                    _CircularActionButton(
                      icon: Icons.delete_outline_rounded,
                      label: 'Delete',
                      onTap: () => _confirmDelete(recording),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Editorial Transcript Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: SelectableText(
                          text,
                          textDirection:
                              isRtl ? TextDirection.rtl : TextDirection.ltr,
                          textAlign: isRtl ? TextAlign.right : TextAlign.left,
                          style: TextStyle(
                            color: recording.hasTranscript
                                ? palette.textPrimary
                                : palette.textSecondary,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w400,
                            height: isRtl ? 1.82 : 1.56,
                            letterSpacing: isRtl ? 0 : -0.05,
                          ),
                        ),
                      ),
                      if (recording.tags.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final tag in recording.tags)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.surfaceHigh,
                                  borderRadius: BorderRadius.circular(
                                    AppTheme.pillRadius,
                                  ),
                                  border: Border.all(color: palette.border),
                                ),
                                child: Text(
                                  '#$tag',
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Minimal Metadata Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    children: [
                      _MetaRow(
                        label: 'Model',
                        value: recording.modelId ?? 'Pending',
                      ),
                      const Divider(height: 14),
                      _MetaRow(
                        label: 'Audio size',
                        value:
                            '${(recording.fileSizeBytes / 1024).toStringAsFixed(1)} KB',
                      ),
                      const Divider(height: 14),
                      _MetaRow(
                        label: 'Captured',
                        value: DateFormat('MMM d, yyyy · h:mm a')
                            .format(recording.createdAt),
                      ),
                      if (recording.retryCount > 0) ...[
                        const Divider(height: 14),
                        _MetaRow(
                          label: 'Retries',
                          value: '${recording.retryCount} / 3',
                        ),
                      ],
                      if (recording.lastError != null) ...[
                        const Divider(height: 14),
                        _MetaRow(
                          label: 'Last error',
                          value: recording.lastError!,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
            ),
          ),
        );
      },
    );
  }
}

class _CircularActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;

  const _CircularActionButton({
    required this.icon,
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = onTap != null;
    final bg = active
        ? palette.accent
        : (enabled ? palette.card : palette.surfaceHigh);
    final fg = active
        ? palette.onAccent
        : (enabled ? palette.textPrimary : palette.disabledFg);
    final borderColor = active
        ? palette.accent
        : (enabled ? palette.borderStrong : palette.border);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: bg,
          shape: CircleBorder(
            side: BorderSide(color: borderColor, width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 46,
              height: 46,
              child: Icon(icon, size: 19, color: fg),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            color: enabled ? palette.textSecondary : palette.disabledFg,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _MetaRow extends StatelessWidget {
  final String label;
  final String value;

  const _MetaRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12.5,
            fontWeight: FontWeight.w400,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
