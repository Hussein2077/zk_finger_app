import 'dart:async';
import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:zk_bridge/protocol.dart';

import '../config/agent_config.dart';
import '../reader/reader_supervisor.dart';
import '../server/agent_server.dart';
import '../server/session_manager.dart';
import 'agent_state.dart';

/// Glue between the services and the screen. It owns their lifetime: the
/// agent starts when the window opens and stops when it closes.
class AgentCubit extends Cubit<AgentState> {
  AgentCubit({
    required this.config,
    required ReaderSupervisor readers,
    required SessionManager sessions,
    required AgentServer server,
  }) : _readers = readers,
       _sessions = sessions,
       _server = server,
       super(AgentState(reader: readers.status));

  final AgentConfig config;
  final ReaderSupervisor _readers;
  final SessionManager _sessions;
  final AgentServer _server;
  final _subscriptions = <StreamSubscription<Object?>>[];

  Future<void> start() async {
    _subscriptions.addAll([
      _readers.changes.listen((status) => emit(state.copyWith(reader: status))),
      _sessions.activity.listen(_onActivity),
      _server.rejectedOrigins.listen(
        (origin) => emit(
          state.withLog(
            LogEntry(
              LogKind.warning,
              'Blocked a request from $origin',
              'Add it to allowedOrigins in zk_agent.json if this site should use the reader.',
            ),
          ),
        ),
      ),
    ]);

    if (config.warning != null) {
      emit(
        state.withLog(
          LogEntry(LogKind.warning, 'Config problem', config.warning),
        ),
      );
    }

    try {
      await _server.start();
      emit(
        state.copyWith(
          server: ServerState.running,
          serverMessage: 'http://127.0.0.1:${_server.port}',
        ),
      );
    } on SocketException catch (e) {
      emit(
        state.copyWith(
          server: ServerState.failed,
          serverMessage:
              'Port ${config.port} is taken. Is the agent already '
              'running? (${e.osError?.message ?? e.message})',
        ),
      );
    }

    await _readers.connect();
  }

  void retryReader() => _readers.connect();

  void _onActivity(SessionActivity activity) {
    if (!activity.finished) {
      emit(state.copyWith(activeSession: () => activity));
      return;
    }
    final session = activity.session;
    final cancelled =
        activity.result is SessionFailed &&
        (activity.result as SessionFailed).code == BridgeErrorCode.cancelled;
    emit(
      state
          .copyWith(activeSession: () => null)
          .withLog(
            LogEntry(
              activity.succeeded
                  ? LogKind.success
                  : cancelled
                  ? LogKind.warning
                  : LogKind.failure,
              '${_title(session.request.mode)}: ${activity.message}',
              [
                session.request.purpose,
                session.origin,
              ].whereType<String>().join(' · '),
            ),
          ),
    );
  }

  static String _title(SessionMode mode) => switch (mode) {
    SessionMode.capture => 'Capture',
    SessionMode.verify => 'Verify',
    SessionMode.enroll => 'Enroll',
  };

  @override
  Future<void> close() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _sessions.dispose();
    await _server.stop();
    await _readers.dispose();
    return super.close();
  }
}
