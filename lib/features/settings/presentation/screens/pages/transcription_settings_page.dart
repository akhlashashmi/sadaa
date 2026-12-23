import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../models/presentation/providers/model_manager_provider.dart';
import '../../../../models/presentation/screens/model_manager_screen.dart';
import '../../providers/settings_provider.dart';
import '../../widgets/settings_components.dart';

class TranscriptionSettingsPage extends ConsumerWidget {
  const TranscriptionSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider).value;
    final activeModel = ref.watch(activeModelProvider);
    final language = settings?.transcriptionLanguage ?? 'en_ur';
    final highAccuracy = settings?.highAccuracyDecoding ?? true;

    return SettingsSubpageScaffold(
      title: 'Transcription',
      children: [
        SettingsGroupCard(
          header: 'Language & Accuracy',
          footer:
              'Auto UR/EN uses a constrained detector to prevent Urdu from drifting into Hindi or Arabic scripts.',
          children: [
            SettingsSegmentTile<String>(
              title: 'Transcription language',
              subtitle: 'Auto UR/EN, Urdu, or English.',
              options: const [
                ('en_ur', 'Auto UR/EN'),
                ('ur', 'اردو · UR'),
                ('en', 'English'),
              ],
              selectedValue: language,
              onSelected: (value) => ref
                  .read(settingsControllerProvider.notifier)
                  .setTranscriptionLanguage(value),
            ),
            SettingsToggleTile(
              title: 'Urdu accuracy boost',
              subtitle: 'Beam search on Small & Turbo.',
              value: highAccuracy,
              onChanged: (value) => ref
                  .read(settingsControllerProvider.notifier)
                  .setHighAccuracyDecoding(value),
            ),
          ],
        ),
        const SizedBox(height: 18),
        SettingsGroupCard(
          header: 'Speech Engine',
          children: [
            SettingsNavigationTile(
              title: 'Active model',
              subtitle: activeModel != null
                  ? '${activeModel.displayName} · ${activeModel.languagesLabel}'
                  : 'No offline model selected.',
              value: activeModel != null ? activeModel.engine.shortLabel : 'Setup',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ModelManagerScreen(),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
