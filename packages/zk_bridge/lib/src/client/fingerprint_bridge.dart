import '../protocol/agent_health.dart';
import '../protocol/bridge_error.dart';
import '../protocol/bridge_event.dart';
import '../protocol/session_request.dart';

/// The agent as the web app sees it. [HttpFingerprintBridge] is the real
/// implementation; tests swap in a fake.
abstract interface class FingerprintBridge {
  Future<AgentHealth> health();

  /// Opens a session and connects its socket.
  /// Throws a [BridgeException] if the agent refuses or can't be reached.
  Future<BridgeConnection> open(SessionRequest request);
}

/// One open session socket.
abstract interface class BridgeConnection {
  String get sessionId;

  /// Single-subscription. Always ends with exactly one final event; a dropped
  /// socket shows up as [SessionFailed] with [BridgeErrorCode.connectionLost].
  Stream<BridgeEvent> get events;

  /// Asks the agent to stop. A `failed(cancelled)` event follows.
  void cancel();

  Future<void> close();
}

extension RunSession on FingerprintBridge {
  /// Runs one session start to finish without a bloc.
  /// Returns the result, or throws a [BridgeException].
  Future<SessionResult> run(
    SessionRequest request, {
    void Function(BridgeEvent event)? onEvent,
  }) async {
    final connection = await open(request);
    try {
      await for (final event in connection.events) {
        onEvent?.call(event);
        switch (event) {
          case SessionResult():
            return event;
          case SessionFailed():
            throw event.toException();
          case SessionReady() || PlaceFinger() || LiftFinger():
            break;
        }
      }
      throw const BridgeException(BridgeErrorCode.connectionLost,
          'The session ended without a result.');
    } finally {
      await connection.close();
    }
  }
}
