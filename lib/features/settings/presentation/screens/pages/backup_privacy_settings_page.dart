import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/constants/app_constants.dart';
import '../../../../models/presentation/providers/model_manager_provider.dart';
import '../../providers/settings_provider.dart';
import '../../widgets/settings_components.dart';

class BackupPrivacySettingsPage extends ConsumerStatefulWidget {
  const BackupPrivacySettingsPage({super.key});

  @override
  ConsumerState<BackupPrivacySettingsPage> createState() =>
      _BackupPrivacySettingsPageState();
}

class _BackupPrivacySettingsPageState
    extends ConsumerState<BackupPrivacySettingsPage> {
  bool _includeModels = false;

  String _formatTotalSize(int bytes) {
    final mb = bytes / (1024 * 1024);
    if (mb >= 1024) {
      return '${(mb / 1024).toStringAsFixed(1)} GB';
    }
    return '${mb.toStringAsFixed(0)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final isBusy = ref.watch(settingsControllerProvider);
    final models = ref.watch(modelsStreamProvider).value ?? const [];
    final downloadedModels =
        models.where((m) => m.isDownloaded && m.localPath != null).toList();
    final totalModelBytes =
        downloadedModels.fold<int>(0, (sum, m) => sum + m.sizeBytes);
    final hasModels = downloadedModels.isNotEmpty;
    final includeChecked = hasModels && _includeModels;

    return SettingsSubpageScaffold(
      title: 'Backup, Privacy & About',
      children: [
        SettingsGroupCard(
          header: 'Offline Backup',
          footer:
              'Archives stream in a background isolate so large models never freeze or overload memory.',
          children: [
            SettingsCheckboxTile(
              title: 'Include models',
              subtitle: hasModels
                  ? 'Add ${downloadedModels.length} model${downloadedModels.length == 1 ? '' : 's'} · ${_formatTotalSize(totalModelBytes)}.'
                  : 'No models downloaded yet.',
              value: includeChecked,
              enabled: hasModels && !isBusy,
              onChanged: (v) => setState(() => _includeModels = v),
            ),
            SettingsActionTile(
              title: 'Export backup',
              subtitle: 'Save transcripts as a ZIP.',
              actionLabel: isBusy ? 'Wait…' : 'Export',
              onPressed: isBusy
                  ? null
                  : () async {
                      final err = await ref
                          .read(settingsControllerProvider.notifier)
                          .exportBackupZip(includeModels: includeChecked);
                      if (err != null && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(err)),
                        );
                      }
                    },
            ),
            SettingsActionTile(
              title: 'Import backup',
              subtitle: 'Restore transcripts & models.',
              actionLabel: isBusy ? 'Wait…' : 'Import',
              onPressed: isBusy
                  ? null
                  : () async {
                      final outcome = await ref
                          .read(settingsControllerProvider.notifier)
                          .importBackupZip();
                      if (outcome != null && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(outcome.message)),
                        );
                      }
                    },
            ),
          ],
        ),
        const SizedBox(height: 18),
        const SettingsGroupCard(
          header: 'Privacy & Shortcuts',
          children: [
            SettingsInfoRow(
              title: 'Private by design',
              description:
                  'Runs 100% offline on device. Zero cloud APIs or accounts ever.',
            ),
            SettingsInfoRow(
              title: 'Home screen widget',
              description:
                  'Long-press home screen, open Widgets, and drop Sadaa onto it.',
            ),
            SettingsInfoRow(
              title: 'Quick settings tile',
              description:
                  'Pull down Quick Settings, tap Edit, and drag Sadaa into view.',
            ),
            SettingsInfoRow(
              title: 'One-tap copy',
              description:
                  'Completed transcripts notify instantly with a Copy shortcut.',
            ),
          ],
        ),
        const SizedBox(height: 18),
        const SettingsGroupCard(
          header: 'About',
          children: [
            SettingsInfoRow(
              title: AppConstants.appName,
              description: 'dev.akhlasahmed.sadaa · akhlasahmed.dev',
              value: 'v1.0.0',
              maxLines: 1,
            ),
          ],
        ),
      ],
    );
  }
}
