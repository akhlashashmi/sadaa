class TagRule {
  final String tag;
  final RegExp pattern;
  final int priority;

  const TagRule({
    required this.tag,
    required this.pattern,
    required this.priority,
  });
}

class TaggingResult {
  final String? primaryTag;
  final List<String> tags;

  const TaggingResult({
    required this.primaryTag,
    required this.tags,
  });
}

/// Deterministic bilingual (English + Urdu) regex auto-tagging engine mirrored
/// in Kotlin (`DeterministicTagEngine`).
class DeterministicTagger {
  static final List<TagRule> _rules = [
    TagRule(
      tag: 'task',
      pattern: RegExp(
        r'\b(todo|to-do|task|need to|must|follow up|assign)\b|(کام|کرنا ہے|ضروری|ٹاسک|فالو اپ|مکمل)',
        caseSensitive: false,
      ),
      priority: 1,
    ),
    TagRule(
      tag: 'reminder',
      pattern: RegExp(
        r'\b(remind|schedule|calendar|appointment|dentist|alarm)\b|(یاد|اپائنٹمنٹ|ڈاکٹر|میٹنگ|الارم|کیلنڈر|شیڈول)',
        caseSensitive: false,
      ),
      priority: 2,
    ),
    TagRule(
      tag: 'shopping',
      pattern: RegExp(
        r'\b(buy|purchase|order|groceries|market|store|cart)\b|(خریدنا|خریداری|سامان|بازار|دکان|آرڈر|منگوانا|سودا)',
        caseSensitive: false,
      ),
      priority: 3,
    ),
    TagRule(
      tag: 'idea',
      pattern: RegExp(
        r'\b(idea|concept|what if|feature|brainstorm|invent)\b|(خیال|آئیڈیا|سوچ|منصوبہ|فیچر|تجربہ)',
        caseSensitive: false,
      ),
      priority: 4,
    ),
  ];

  const DeterministicTagger();

  TaggingResult classify(String transcript) {
    final normalized = transcript.trim();
    if (normalized.isEmpty) {
      return const TaggingResult(primaryTag: null, tags: []);
    }

    final matched = <TagRule>[];
    for (final rule in _rules) {
      if (rule.pattern.hasMatch(normalized)) {
        matched.add(rule);
      }
    }

    matched.sort((a, b) => a.priority.compareTo(b.priority));
    final tags = matched.map((r) => r.tag).toList(growable: false);
    return TaggingResult(
      primaryTag: tags.isNotEmpty ? tags.first : null,
      tags: tags,
    );
  }
}
