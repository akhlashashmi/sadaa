import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../providers/settings_provider.dart';
import '../../widgets/settings_components.dart';

class AppearanceSettingsPage extends ConsumerWidget {
  const AppearanceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final themeMode =
        ref.watch(appSettingsProvider.select((s) => s.value?.themeMode)) ??
            'system';

    return SettingsSubpageScaffold(
      title: 'Appearance',
      children: [
        SettingsGroupCard(
          header: 'Theme',
          footer:
              'System follows your Android display settings automatically. Dark uses true OLED black.',
          children: [
            SettingsSegmentTile<String>(
              title: 'Color mode',
              subtitle: 'Minimal monochrome palette.',
              options: const [
                ('system', 'System'),
                ('light', 'Light'),
                ('dark', 'Dark'),
              ],
              selectedValue: themeMode,
              onSelected: (mode) => ref
                  .read(settingsControllerProvider.notifier)
                  .setThemeMode(mode),
            ),
          ],
        ),
        const SizedBox(height: 18),
        SettingsGroupCard(
          header: 'Live Preview',
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Dec 23, 2026',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      color: palette.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: palette.canvas,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: palette.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Clean, distraction-free voice notes that stay private on your phone.',
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Dec 23, 2:15 PM · 00:18',
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 11.5,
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
      ],
    );
  }
}
