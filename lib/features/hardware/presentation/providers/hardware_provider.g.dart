// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'hardware_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(nativeBridge)
final nativeBridgeProvider = NativeBridgeProvider._();

final class NativeBridgeProvider
    extends $FunctionalProvider<NativeBridge, NativeBridge, NativeBridge>
    with $Provider<NativeBridge> {
  NativeBridgeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'nativeBridgeProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$nativeBridgeHash();

  @$internal
  @override
  $ProviderElement<NativeBridge> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  NativeBridge create(Ref ref) {
    return nativeBridge(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NativeBridge value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NativeBridge>(value),
    );
  }
}

String _$nativeBridgeHash() => r'4496685842178c01251d017f78fdbf4ccd155d70';

@ProviderFor(selectOptimalModelUseCase)
final selectOptimalModelUseCaseProvider = SelectOptimalModelUseCaseProvider._();

final class SelectOptimalModelUseCaseProvider
    extends
        $FunctionalProvider<
          SelectOptimalModelUseCase,
          SelectOptimalModelUseCase,
          SelectOptimalModelUseCase
        >
    with $Provider<SelectOptimalModelUseCase> {
  SelectOptimalModelUseCaseProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'selectOptimalModelUseCaseProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$selectOptimalModelUseCaseHash();

  @$internal
  @override
  $ProviderElement<SelectOptimalModelUseCase> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  SelectOptimalModelUseCase create(Ref ref) {
    return selectOptimalModelUseCase(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SelectOptimalModelUseCase value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SelectOptimalModelUseCase>(value),
    );
  }
}

String _$selectOptimalModelUseCaseHash() =>
    r'e5d6096504ff4415a7350a929148c80f80b1b897';

@ProviderFor(deviceProfile)
final deviceProfileProvider = DeviceProfileProvider._();

final class DeviceProfileProvider
    extends
        $FunctionalProvider<
          AsyncValue<DeviceProfile>,
          DeviceProfile,
          FutureOr<DeviceProfile>
        >
    with $FutureModifier<DeviceProfile>, $FutureProvider<DeviceProfile> {
  DeviceProfileProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'deviceProfileProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$deviceProfileHash();

  @$internal
  @override
  $FutureProviderElement<DeviceProfile> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<DeviceProfile> create(Ref ref) {
    return deviceProfile(ref);
  }
}

String _$deviceProfileHash() => r'49bcec5f87f8fc3dc370ea2bf0d7dd0fd068da4f';

@ProviderFor(optimalModelRecommendation)
final optimalModelRecommendationProvider =
    OptimalModelRecommendationProvider._();

final class OptimalModelRecommendationProvider
    extends
        $FunctionalProvider<
          AsyncValue<OptimalModelRecommendation>,
          OptimalModelRecommendation,
          FutureOr<OptimalModelRecommendation>
        >
    with
        $FutureModifier<OptimalModelRecommendation>,
        $FutureProvider<OptimalModelRecommendation> {
  OptimalModelRecommendationProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'optimalModelRecommendationProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$optimalModelRecommendationHash();

  @$internal
  @override
  $FutureProviderElement<OptimalModelRecommendation> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<OptimalModelRecommendation> create(Ref ref) {
    return optimalModelRecommendation(ref);
  }
}

String _$optimalModelRecommendationHash() =>
    r'16e6c0bfc428889409a6d9e96805f17c0e478d12';
