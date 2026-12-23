import 'package:flutter_test/flutter_test.dart';
import 'package:local_echo/core/constants/app_constants.dart';
import 'package:local_echo/features/recordings/domain/usecases/deterministic_tagger.dart';

void main() {
  const tagger = DeterministicTagger();

  group('DeterministicTagger (English + Urdu)', () {
    test('returns empty result for blank transcripts', () {
      final result = tagger.classify('   \n\t  ');
      expect(result.primaryTag, isNull);
      expect(result.tags, isEmpty);
    });

    test('tags task keywords case-insensitively', () {
      final result = tagger.classify('TODO: Follow up with the backend team.');
      expect(result.primaryTag, 'task');
      expect(result.tags, ['task']);
    });

    test('tags reminder keywords', () {
      final result = tagger.classify('Remind me about my dentist appointment.');
      expect(result.primaryTag, 'reminder');
      expect(result.tags, ['reminder']);
    });

    test('tags shopping keywords', () {
      final result = tagger.classify('We should buy groceries at the market.');
      expect(result.primaryTag, 'shopping');
      expect(result.tags, ['shopping']);
    });

    test('tags idea keywords', () {
      final result = tagger.classify('What if we brainstorm a new feature?');
      expect(result.primaryTag, 'idea');
      expect(result.tags, ['idea']);
    });

    test('respects strict SRS priority order when multiple tags match', () {
      final result = tagger.classify(
        'Great idea! Remind me I need to buy milk on my to-do list.',
      );
      expect(result.primaryTag, 'task');
      expect(result.tags, ['task', 'reminder', 'shopping', 'idea']);
    });

    test('avoids false positives on partial word matches', () {
      final result = tagger.classify('I ordered nothing; multitasking is hard.');
      expect(result.primaryTag, isNull);
      expect(result.tags, isEmpty);
    });

    test('tags Urdu transcripts accurately and respects priority', () {
      final result = tagger.classify(
        'مجھے کل ڈاکٹر کی اپائنٹمنٹ یاد دلانی ہے اور بازار سے سامان خریدنا ضروری ہے',
      );
      expect(result.primaryTag, 'task');
      expect(result.tags, ['task', 'reminder', 'shopping']);
    });

    test('tags Urdu idea transcript', () {
      final result = tagger.classify('میرے ذہن میں ایک نیا خیال اور منصوبہ آیا ہے');
      expect(result.primaryTag, 'idea');
      expect(result.tags, ['idea']);
    });

    test('detects Urdu RTL script accurately', () {
      expect(AppConstants.containsUrduOrRtlScript('السلام علیکم'), isTrue);
      expect(AppConstants.containsUrduOrRtlScript('Meeting at 5pm'), isFalse);
      expect(
        AppConstants.containsUrduOrRtlScript('کل 5 بجے meeting ہے'),
        isTrue,
      );
    });
  });
}
