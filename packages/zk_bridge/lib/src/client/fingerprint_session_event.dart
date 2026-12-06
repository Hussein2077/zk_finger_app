part of 'fingerprint_session_bloc.dart';

@immutable
sealed class FingerprintSessionEvent {
  const FingerprintSessionEvent();
}

/// Opens a session with the agent. Ignored while another one is running.
final class FingerprintSessionStarted extends FingerprintSessionEvent {
  const FingerprintSessionStarted(this.request);

  final SessionRequest request;
}

final class FingerprintSessionCancelled extends FingerprintSessionEvent {
  const FingerprintSessionCancelled();
}
