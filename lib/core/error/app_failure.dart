/// Sealed failure hierarchy preventing raw exceptions from crossing layer boundaries.
sealed class AppFailure {
  final String message;
  final Object? cause;
  const AppFailure(this.message, [this.cause]);

  @override
  String toString() => '$runtimeType(message: $message, cause: $cause)';
}

final class StorageFailure extends AppFailure {
  const StorageFailure(super.message, [super.cause]);
}

final class NetworkDownloadFailure extends AppFailure {
  const NetworkDownloadFailure(super.message, [super.cause]);
}

final class ChecksumMismatchFailure extends AppFailure {
  const ChecksumMismatchFailure(super.message, [super.cause]);
}

final class NativeBridgeFailure extends AppFailure {
  const NativeBridgeFailure(super.message, [super.cause]);
}

final class InferenceFailure extends AppFailure {
  const InferenceFailure(super.message, [super.cause]);
}
