import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/platform/native_bridge.dart';
import '../../../../core/result/result.dart';
import '../../domain/entities/device_profile.dart';
import '../../domain/usecases/select_optimal_model_usecase.dart';

part 'hardware_provider.g.dart';

@Riverpod(keepAlive: true)
NativeBridge nativeBridge(Ref ref) => NativeBridge();

@Riverpod(keepAlive: true)
SelectOptimalModelUseCase selectOptimalModelUseCase(Ref ref) =>
    const SelectOptimalModelUseCase();

@Riverpod(keepAlive: true)
Future<DeviceProfile> deviceProfile(Ref ref) async {
  final bridge = ref.watch(nativeBridgeProvider);
  final result = await bridge.getDeviceProfile();
  return switch (result) {
    Success(:final value) => value,
    Failure() => const DeviceProfile(
        isArm64: true,
        totalRamMb: 4096,
        cpuCores: 4,
        hasNeon: true,
        hasFp16: false,
        hasDotProd: false,
        socModel: 'Unknown Android SoC',
      ),
  };
}

@Riverpod(keepAlive: true)
Future<OptimalModelRecommendation> optimalModelRecommendation(Ref ref) async {
  final profile = await ref.watch(deviceProfileProvider.future);
  final useCase = ref.watch(selectOptimalModelUseCaseProvider);
  return useCase.execute(profile);
}
