import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/result/result.dart';
import '../../domain/entities/recording.dart';
import 'recordings_provider.dart';

part 'search_provider.g.dart';

@riverpod
class SearchQuery extends _$SearchQuery {
  @override
  String build() => '';

  void update(String value) => state = value;

  void clear() => state = '';
}

@riverpod
Future<List<Recording>> searchResults(Ref ref) async {
  final query = ref.watch(searchQueryProvider).trim();
  final tagFilter = ref.watch(selectedTagFilterProvider);
  if (query.isEmpty) {
    return const <Recording>[];
  }

  final repo = ref.watch(recordingRepositoryProvider);
  final result = await repo.searchRecordings(query, tagFilter: tagFilter);
  return switch (result) {
    Success(:final value) => value,
    Failure() => const <Recording>[],
  };
}
