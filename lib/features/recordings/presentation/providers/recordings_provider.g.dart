// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'recordings_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Abstract DI anchor overridden in `main.dart` so presentation never imports `data/`.

@ProviderFor(recordingRepository)
final recordingRepositoryProvider = RecordingRepositoryProvider._();

/// Abstract DI anchor overridden in `main.dart` so presentation never imports `data/`.

final class RecordingRepositoryProvider
    extends
        $FunctionalProvider<
          RecordingRepository,
          RecordingRepository,
          RecordingRepository
        >
    with $Provider<RecordingRepository> {
  /// Abstract DI anchor overridden in `main.dart` so presentation never imports `data/`.
  RecordingRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'recordingRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$recordingRepositoryHash();

  @$internal
  @override
  $ProviderElement<RecordingRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  RecordingRepository create(Ref ref) {
    return recordingRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(RecordingRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<RecordingRepository>(value),
    );
  }
}

String _$recordingRepositoryHash() =>
    r'd1d9049715e7639211ee1936799dabe61235de6d';

@ProviderFor(SelectedTagFilter)
final selectedTagFilterProvider = SelectedTagFilterProvider._();

final class SelectedTagFilterProvider
    extends $NotifierProvider<SelectedTagFilter, String?> {
  SelectedTagFilterProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'selectedTagFilterProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$selectedTagFilterHash();

  @$internal
  @override
  SelectedTagFilter create() => SelectedTagFilter();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$selectedTagFilterHash() => r'8e614da0617c4b14072baf909226553f3284f5fe';

abstract class _$SelectedTagFilter extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Tracks the active SQLite LIMIT window for smooth infinite-scroll pagination.

@ProviderFor(RecordingsPageLimit)
final recordingsPageLimitProvider = RecordingsPageLimitProvider._();

/// Tracks the active SQLite LIMIT window for smooth infinite-scroll pagination.
final class RecordingsPageLimitProvider
    extends $NotifierProvider<RecordingsPageLimit, int> {
  /// Tracks the active SQLite LIMIT window for smooth infinite-scroll pagination.
  RecordingsPageLimitProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'recordingsPageLimitProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$recordingsPageLimitHash();

  @$internal
  @override
  RecordingsPageLimit create() => RecordingsPageLimit();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int>(value),
    );
  }
}

String _$recordingsPageLimitHash() =>
    r'976173f23a2d5085b428701d5b8561c260e9662c';

/// Tracks the active SQLite LIMIT window for smooth infinite-scroll pagination.

abstract class _$RecordingsPageLimit extends $Notifier<int> {
  int build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<int, int>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int, int>,
              int,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(recordingsStream)
final recordingsStreamProvider = RecordingsStreamProvider._();

final class RecordingsStreamProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<Recording>>,
          List<Recording>,
          Stream<List<Recording>>
        >
    with $FutureModifier<List<Recording>>, $StreamProvider<List<Recording>> {
  RecordingsStreamProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'recordingsStreamProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$recordingsStreamHash();

  @$internal
  @override
  $StreamProviderElement<List<Recording>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<List<Recording>> create(Ref ref) {
    return recordingsStream(ref);
  }
}

String _$recordingsStreamHash() => r'5831bbacf773c1dc615f209cadefd863a57ca6a8';

@ProviderFor(recordingsTotalCount)
final recordingsTotalCountProvider = RecordingsTotalCountProvider._();

final class RecordingsTotalCountProvider
    extends $FunctionalProvider<AsyncValue<int>, int, Stream<int>>
    with $FutureModifier<int>, $StreamProvider<int> {
  RecordingsTotalCountProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'recordingsTotalCountProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$recordingsTotalCountHash();

  @$internal
  @override
  $StreamProviderElement<int> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<int> create(Ref ref) {
    return recordingsTotalCount(ref);
  }
}

String _$recordingsTotalCountHash() =>
    r'd6eff9c732bee0bb6450b502ef875ac55804ac29';

@ProviderFor(recordingDetail)
final recordingDetailProvider = RecordingDetailFamily._();

final class RecordingDetailProvider
    extends
        $FunctionalProvider<
          AsyncValue<Recording?>,
          Recording?,
          Stream<Recording?>
        >
    with $FutureModifier<Recording?>, $StreamProvider<Recording?> {
  RecordingDetailProvider._({
    required RecordingDetailFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'recordingDetailProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$recordingDetailHash();

  @override
  String toString() {
    return r'recordingDetailProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<Recording?> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<Recording?> create(Ref ref) {
    final argument = this.argument as String;
    return recordingDetail(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is RecordingDetailProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$recordingDetailHash() => r'ef58329008800234bfc90d4186133683c9e43cab';

final class RecordingDetailFamily extends $Family
    with $FunctionalFamilyOverride<Stream<Recording?>, String> {
  RecordingDetailFamily._()
    : super(
        retry: null,
        name: r'recordingDetailProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  RecordingDetailProvider call(String id) =>
      RecordingDetailProvider._(argument: id, from: this);

  @override
  String toString() => r'recordingDetailProvider';
}

@ProviderFor(CaptureController)
final captureControllerProvider = CaptureControllerProvider._();

final class CaptureControllerProvider
    extends $NotifierProvider<CaptureController, CaptureUiState> {
  CaptureControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'captureControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$captureControllerHash();

  @$internal
  @override
  CaptureController create() => CaptureController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CaptureUiState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CaptureUiState>(value),
    );
  }
}

String _$captureControllerHash() => r'6ec813251aff6f0300ffe1c9ae87f784ca03d3b9';

abstract class _$CaptureController extends $Notifier<CaptureUiState> {
  CaptureUiState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<CaptureUiState, CaptureUiState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<CaptureUiState, CaptureUiState>,
              CaptureUiState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
