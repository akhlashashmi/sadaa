import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../hardware/presentation/providers/hardware_provider.dart';
import '../../../../models/presentation/screens/model_manager_screen.dart';
import '../../providers/settings_provider.dart';
import '../../widgets/settings_components.dart';

class StoragePerformanceSettingsPage extends ConsumerWidget {
  const StoragePerformanceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider).value;
    final profile = ref.watch(deviceProfileProvider).value;
    final rec = ref.watch(optimalModelRecommendationProvider).value;

    final deleteAudio = settings?.deleteAudioAfterTranscribe ?? false;
    final overrideThreads = settings?.overrideThreads;
    final recommendedThreads = rec?.recommendedThreads ?? 4;

    return SettingsSubpageScaffold(
      title: 'Performance & Storage',
      children: [
        SettingsGroupCard(
          header: 'Inference',
          footer:
              'Auto selects the fastest thermal-safe thread count for your CPU.',
          children: [
            SettingsSegmentTile<int?>(
              title: 'CPU threads',
              subtitle: 'Thermal-safe speed tuning.',
              trailingValue: overrideThreads == null
                  ? 'Auto ($recommendedThreads)'
                  : '$overrideThreads threads',
              options: const [
                (null, 'Auto'),
                (2, '2'),
                (4, '4'),
                (6, '6'),
              ],
              selectedValue: overrideThreads,
              onSelected: (value) => ref
                  .read(settingsControllerProvider.notifier)
                  .setOverrideThreads(value),
            ),
          ],
        ),
        const SizedBox(height: 18),
        SettingsGroupCard(
          header: 'Audio Storage',
          children: [
            SettingsToggleTile(
              title: 'Auto-delete WAV files',
              subtitle: 'Remove audio once transcribed.',
              value: deleteAudio,
              onChanged: (value) => ref
                  .read(settingsControllerProvider.notifier)
                  .setDeleteAudioAfterTranscribe(value),
            ),
          ],
        ),
        if (profile != null) ...[
          const SizedBox(height: 18),
          SettingsGroupCard(
            header: 'Device Hardware',
            children: [
              SettingsInfoRow(
                title: profile.socModel,
                description:
                    '${profile.isArm64 ? 'arm64-v8a' : '32-bit'} · ${(profile.totalRamMb / 1024).toStringAsFixed(1)} GB · ${profile.cpuCores} cores',
                value: rec?.tier.name.toUpperCase(),
                maxLines: 1,
              ),
              SettingsNavigationTile(
                title: 'Model recommendations',
                subtitle: 'Best engines for this device.',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ModelManagerScreen(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
