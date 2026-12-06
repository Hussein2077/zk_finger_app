part of 'fingerprint_session_bloc.dart';

@immutable
sealed class FingerprintSessionState {
  const FingerprintSessionState();

  bool get isBusy => false;
}

final class FingerprintSessionIdle extends FingerprintSessionState {
  const FingerprintSessionIdle();
}

final class FingerprintSessionConnecting extends FingerprintSessionState {
  const FingerprintSessionConnecting();

  @override
  bool get isBusy => true;
}

/// The reader is waiting for a finger, or for the finger to be lifted
/// between enrollment presses.
final class FingerprintSessionWaiting extends FingerprintSessionState {
  const FingerprintSessionWaiting({
    required this.step,
    required this.total,
    this.liftFinger = false,
    this.hint,
  });

  final int step;
  final int total;
  final bool liftFinger;
  final String? hint;

  @override
  bool get isBusy => true;
}

/// Switch on [result] to read it: [FingerCaptured], [FingerVerified] or
/// [FingerEnrolled]. A verify that found no match is still a success here;
/// check [FingerVerified.matched].
final class FingerprintSessionSucceeded extends FingerprintSessionState {
  const FingerprintSessionSucceeded(this.result);

  final SessionResult result;
}

final class FingerprintSessionFailed extends FingerprintSessionState {
  const FingerprintSessionFailed(this.code, this.message);

  final BridgeErrorCode code;
  final String message;
}
