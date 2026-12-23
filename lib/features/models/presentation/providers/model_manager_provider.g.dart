// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'model_manager_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Abstract DI anchor overridden in `main.dart` so presentation never imports `data/`.

@ProviderFor(modelRepository)
final modelRepositoryProvider = ModelRepositoryProvider._();

/// Abstract DI anchor overridden in `main.dart` so presentation never imports `data/`.

final class ModelRepositoryProvider
    extends
        $FunctionalProvider<ModelRepository, ModelRepository, ModelRepository>
    with $Provider<ModelRepository> {
  /// Abstract DI anchor overridden in `main.dart` so presentation never imports `data/`.
  ModelRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'modelRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$modelRepositoryHash();

  @$internal
  @override
  $ProviderElement<ModelRepository> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ModelRepository create(Ref ref) {
    return modelRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ModelRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ModelRepository>(value),
    );
  }
}

String _$modelRepositoryHash() => r'e6131a0ec905c2e2f90dd3dd31f4ddabb291317e';

@ProviderFor(modelsStream)
final modelsStreamProvider = ModelsStreamProvider._();

final class ModelsStreamProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<WhisperModel>>,
          List<WhisperModel>,
          Stream<List<WhisperModel>>
        >
    with
        $FutureModifier<List<WhisperModel>>,
        $StreamProvider<List<WhisperModel>> {
  ModelsStreamProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'modelsStreamProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$modelsStreamHash();

  @$internal
  @override
  $StreamProviderElement<List<WhisperModel>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<List<WhisperModel>> create(Ref ref) {
    return modelsStream(ref);
  }
}

String _$modelsStreamHash() => r'bdcea9db8325f33936e7cdb24ce0c8fa5a9f5588';

@ProviderFor(activeModel)
final activeModelProvider = ActiveModelProvider._();

final class ActiveModelProvider
    extends $FunctionalProvider<WhisperModel?, WhisperModel?, WhisperModel?>
    with $Provider<WhisperModel?> {
  ActiveModelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'activeModelProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$activeModelHash();

  @$internal
  @override
  $ProviderElement<WhisperModel?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  WhisperModel? create(Ref ref) {
    return activeModel(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WhisperModel? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WhisperModel?>(value),
    );
  }
}

String _$activeModelHash() => r'57ff0aa8a2e687ab5a9a4f752101b1e58f1515bf';

@ProviderFor(ModelManagerController)
final modelManagerControllerProvider = ModelManagerControllerProvider._();

final class ModelManagerControllerProvider
    extends $NotifierProvider<ModelManagerController, ModelManagerState> {
  ModelManagerControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'modelManagerControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$modelManagerControllerHash();

  @$internal
  @override
  ModelManagerController create() => ModelManagerController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ModelManagerState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ModelManagerState>(value),
    );
  }
}

String _$modelManagerControllerHash() =>
    r'4a605efe4d9a2277dc4672fc802302e86d15ec42';

abstract class _$ModelManagerController extends $Notifier<ModelManagerState> {
  ModelManagerState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ModelManagerState, ModelManagerState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ModelManagerState, ModelManagerState>,
              ModelManagerState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
