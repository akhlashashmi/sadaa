import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/recording.dart';
import '../../domain/entities/recording_state.dart';

/// Refined home screen recording card supporting OLED Dark & crisp Light themes:
/// - Clean regular-weight transcript text (up to 6 lines, auto-RTL for Urdu)
/// - Subtle lowercase timestamp + optional duration & pin indicator
/// - Outlined pill [Copy] and [Share] buttons on left + circular (⋮) menu on right
class RecordingCard extends StatelessWidget {
  final Recording recording;
  final VoidCallback onTap;
  final VoidCallback onPinToggle;
  final VoidCallback onDelete;
  final VoidCallback? onCopyTranscript;
  final VoidCallback? onShare;
  final VoidCallback? onRetranscribe;

  const RecordingCard({
    super.key,
    required this.recording,
    required this.onTap,
    required this.onPinToggle,
    required this.onDelete,
    this.onCopyTranscript,
    this.onShare,
    this.onRetranscribe,
  });

  static String formatDuration(int durationMs) {
    final totalSeconds = (durationMs / 1000).round();
    final mins = totalSeconds ~/ 60;
    final secs = totalSeconds % 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  /// Sentence case timestamp format: "Dec 23, 10:30 PM"
  static String formatTimestamp(DateTime dt) =>
      DateFormat('MMM d, h:mm a').format(dt);

  /// Sentence case date header format: "Dec 23, 2026"
  static String formatDateHeader(DateTime dt) =>
      DateFormat('MMM d, yyyy').format(dt);

  String _headlineText() {
    if (recording.hasTranscript) {
      return recording.transcriptText!.trim();
    }
    return switch (recording.state) {
      RecordingState.recording => 'Recording audio...',
      RecordingState.recorded => 'Saving audio...',
      RecordingState.queued => 'Queued for transcription...',
      RecordingState.transcribing => 'Transcribing in background...',
      RecordingState.completed => 'Empty transcript',
      RecordingState.failed => 'Transcription failed — tap to retry',
    };
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final headline = _headlineText();
    final isRtl = AppConstants.containsUrduOrRtlScript(headline);

    return Container(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(
          color: palette.border,
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Transcript preview — clean regular weight, up to 6 lines
              SizedBox(
                width: double.infinity,
                child: Text(
                  headline,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
                  textAlign: isRtl ? TextAlign.right : TextAlign.left,
                  style: TextStyle(
                    color: recording.hasTranscript
                        ? palette.textPrimary
                        : palette.textSecondary,
                    fontSize: 15,
                    fontWeight: FontWeight.w400,
                    height: isRtl ? 1.68 : 1.42,
                    letterSpacing: isRtl ? 0 : -0.05,
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // Subtle lowercase timestamp + optional pin icon & duration
              Row(
                children: [
                  Text(
                    formatTimestamp(recording.createdAt),
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  if (recording.isPinned) ...[
                    const SizedBox(width: 6),
                    Icon(
                      Icons.push_pin_rounded,
                      size: 12,
                      color: palette.textSecondary,
                    ),
                  ],
                  if (recording.durationMs > 0 && recording.hasTranscript) ...[
                    const SizedBox(width: 6),
                    Text(
                      '· ${formatDuration(recording.durationMs)}',
                      style: TextStyle(
                        color: palette.textTertiary,
                        fontSize: 11.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),

              // [ Copy ]  [ Share ]  ···  ( ⋮ )
              Row(
                children: [
                  _OutlinedPillButton(
                    icon: Icons.copy_outlined,
                    label: 'Copy',
                    onTap: recording.hasTranscript ? onCopyTranscript : null,
                  ),
                  const SizedBox(width: 8),
                  _OutlinedPillButton(
                    icon: Icons.share_outlined,
                    label: 'Share',
                    onTap: onShare,
                  ),
                  const Spacer(),
                  _OverflowCircleMenu(
                    isPinned: recording.isPinned,
                    canRetranscribe: onRetranscribe != null,
                    onOpen: onTap,
                    onPinToggle: onPinToggle,
                    onRetranscribe: onRetranscribe,
                    onDelete: onDelete,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OutlinedPillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _OutlinedPillButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = onTap != null;
    final fg = enabled ? palette.pillUnselectedFg : palette.disabledFg;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.pillRadius),
            border: Border.all(
              color: enabled ? palette.borderStrong : palette.divider,
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _CardMenuAction { open, pin, retranscribe, delete }

class _OverflowCircleMenu extends StatelessWidget {
  final bool isPinned;
  final bool canRetranscribe;
  final VoidCallback onOpen;
  final VoidCallback onPinToggle;
  final VoidCallback? onRetranscribe;
  final VoidCallback onDelete;

  const _OverflowCircleMenu({
    required this.isPinned,
    required this.canRetranscribe,
    required this.onOpen,
    required this.onPinToggle,
    required this.onRetranscribe,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return PopupMenuButton<_CardMenuAction>(
      tooltip: 'More options',
      onSelected: (action) {
        switch (action) {
          case _CardMenuAction.open:
            onOpen();
          case _CardMenuAction.pin:
            onPinToggle();
          case _CardMenuAction.retranscribe:
            onRetranscribe?.call();
          case _CardMenuAction.delete:
            onDelete();
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: _CardMenuAction.open,
          child: _MenuRow(icon: Icons.open_in_new_rounded, label: 'Open details'),
        ),
        PopupMenuItem(
          value: _CardMenuAction.pin,
          child: _MenuRow(
            icon: isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
            label: isPinned ? 'Unpin' : 'Pin to top',
          ),
        ),
        if (canRetranscribe)
          const PopupMenuItem(
            value: _CardMenuAction.retranscribe,
            child: _MenuRow(
              icon: Icons.refresh_rounded,
              label: 'Re-transcribe',
            ),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: _CardMenuAction.delete,
          child: _MenuRow(
            icon: Icons.delete_outline_rounded,
            label: 'Delete',
          ),
        ),
      ],
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: palette.borderStrong, width: 1),
        ),
        child: Icon(
          Icons.more_vert_rounded,
          size: 16,
          color: palette.pillUnselectedFg,
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MenuRow({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: [
        Icon(icon, size: 17, color: palette.textPrimary),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

/// Theme-aware animated shimmer skeleton matching the card geometry.
class RecordingCardSkeleton extends StatefulWidget {
  const RecordingCardSkeleton({super.key});

  @override
  State<RecordingCardSkeleton> createState() => _RecordingCardSkeletonState();
}

class _RecordingCardSkeletonState extends State<RecordingCardSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final shimmerColor = Color.lerp(
          palette.shimmerBase,
          palette.shimmerHighlight,
          (0.5 - (t - 0.5).abs()) * 2,
        )!;

        return Container(
          padding: const EdgeInsets.fromLTRB(16, 15, 14, 14),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(AppTheme.cardRadius),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _pill(width: double.infinity, height: 13, color: shimmerColor),
              const SizedBox(height: 8),
              _pill(width: 210, height: 13, color: shimmerColor),
              const SizedBox(height: 10),
              _pill(width: 112, height: 10, color: shimmerColor),
              const SizedBox(height: 14),
              Row(
                children: [
                  _pill(width: 68, height: 28, color: shimmerColor),
                  const SizedBox(width: 8),
                  _pill(width: 72, height: 28, color: shimmerColor),
                  const Spacer(),
                  _pill(width: 30, height: 30, color: shimmerColor),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _pill({
    required double width,
    required double height,
    required Color color,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
      ),
    );
  }
}
