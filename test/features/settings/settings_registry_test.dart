import 'package:flutter_test/flutter_test.dart';
import 'package:local_echo/features/settings/domain/entities/settings_registry.dart';

void main() {
  group('SettingsRegistry', () {
    test('has unique item IDs and valid section references', () {
      final itemIds = SettingsRegistry.items.map((e) => e.id).toSet();
      expect(itemIds.length, SettingsRegistry.items.length);

      for (final item in SettingsRegistry.items) {
        expect(
          SettingsRegistry.sectionById(item.sectionId),
          isNotNull,
          reason: 'Missing section for ${item.id}',
        );
        expect(item.title.trim(), isNotEmpty);
        expect(item.sectionLabel.trim(), isNotEmpty);
      }
    });

    test('returns empty list for blank queries', () {
      expect(SettingsRegistry.search(''), isEmpty);
      expect(SettingsRegistry.search('   '), isEmpty);
    });

    test('ranks exact/title matches highest for core queries', () {
      final themeMatches = SettingsRegistry.search('theme');
      expect(themeMatches, isNotEmpty);
      expect(themeMatches.first.item.id, SettingItemId.themeMode);

      final batteryMatches = SettingsRegistry.search('battery');
      expect(batteryMatches, isNotEmpty);
      expect(batteryMatches.first.item.id, SettingItemId.batteryReliability);

      final urduMatches = SettingsRegistry.search('urdu');
      expect(urduMatches.length, greaterThanOrEqualTo(2));
      final urduIds = urduMatches.map((m) => m.item.id).toSet();
      expect(urduIds, contains(SettingItemId.transcriptionLanguage));
      expect(urduIds, contains(SettingItemId.highAccuracyUrdu));
    });

    test('supports synonym and multi-word searches across nested pages', () {
      expect(
        SettingsRegistry.search('screen recording').map((m) => m.item.id),
        contains(SettingItemId.edgeHandle),
      );
      expect(
        SettingsRegistry.search('moonshine').map((m) => m.item.id),
        contains(SettingItemId.manageModels),
      );
      expect(
        SettingsRegistry.search('zip json').map((m) => m.item.id),
        contains(SettingItemId.exportBackupZip),
      );
      expect(
        SettingsRegistry.search('dark mode').map((m) => m.item.id),
        contains(SettingItemId.themeMode),
      );
      expect(
        SettingsRegistry.search('control center').map((m) => m.item.id),
        contains(SettingItemId.controlCenterTile),
      );
    });

    test('filters mobile-only vs desktop-only entries accurately', () {
      expect(
        SettingsRegistry.search('hotkey', isDesktop: true).map((m) => m.item.id),
        contains(SettingItemId.globalHotkey),
      );
      expect(
        SettingsRegistry.search('hotkey', isDesktop: false),
        isEmpty,
      );
      expect(
        SettingsRegistry.search('battery', isDesktop: true),
        isEmpty,
      );
      expect(
        SettingsRegistry.search('battery', isDesktop: false).map((m) => m.item.id),
        contains(SettingItemId.batteryReliability),
      );
    });
  });
}
