import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';

import '../protocol/bridge_error.dart';
import '../protocol/bridge_event.dart';
import '../protocol/session_request.dart';
import 'fingerprint_bridge.dart';

part 'fingerprint_session_event.dart';
part 'fingerprint_session_state.dart';

/// Runs one fingerprint session at a time and turns the agent's events into
/// UI states. Create one per dialog and close it with the dialog; sessions
/// are cheap, so there is no reason to keep one around.
class FingerprintSessionBloc
    extends Bloc<FingerprintSessionEvent, FingerprintSessionState> {
  FingerprintSessionBloc(this._bridge) : super(const FingerprintSessionIdle()) {
    on<FingerprintSessionStarted>(_onStarted);
    on<FingerprintSessionCancelled>(_onCancelled);
  }

  final FingerprintBridge _bridge;
  BridgeConnection? _connection;
  bool _cancelRequested = false;

  Future<void> _onStarted(
    FingerprintSessionStarted event,
    Emitter<FingerprintSessionState> emit,
  ) async {
    if (state.isBusy) return;
    _cancelRequested = false;
    emit(const FingerprintSessionConnecting());

    final BridgeConnection connection;
    try {
      connection = await _bridge.open(event.request);
    } on BridgeException catch (e) {
      emit(FingerprintSessionFailed(e.code, e.message));
      return;
    }

    _connection = connection;
    // Cancel was pressed while the session was still opening.
    if (_cancelRequested) connection.cancel();
    try {
      await emit.forEach<BridgeEvent>(connection.events, onData: _stateFor);
    } finally {
      _connection = null;
      await connection.close();
    }
  }

  void _onCancelled(
    FingerprintSessionCancelled event,
    Emitter<FingerprintSessionState> emit,
  ) {
    _cancelRequested = true;
    _connection?.cancel();
  }

  FingerprintSessionState _stateFor(BridgeEvent event) => switch (event) {
        SessionReady() => state,
        PlaceFinger(:final step, :final total, :final hint) =>
          FingerprintSessionWaiting(step: step, total: total, hint: hint),
        LiftFinger(:final step, :final total) =>
          FingerprintSessionWaiting(step: step, total: total, liftFinger: true),
        SessionResult() => FingerprintSessionSucceeded(event),
        SessionFailed(:final code, :final message) =>
          FingerprintSessionFailed(code, message),
      };

  @override
  Future<void> close() async {
    // Closing the socket is enough: the agent cancels a session whose page
    // went away.
    await _connection?.close();
    return super.close();
  }
}
