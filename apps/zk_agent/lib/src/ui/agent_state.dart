import 'package:flutter/foundation.dart';

import '../reader/reader_supervisor.dart';
import '../server/session_manager.dart';

enum ServerState { starting, running, failed }

enum LogKind { success, failure, warning }

@immutable
class LogEntry {
  LogEntry(this.kind, this.title, [this.detail]) : at = DateTime.now();

  final LogKind kind;
  final String title;
  final String? detail;
  final DateTime at;
}

@immutable
class AgentState {
  const AgentState({
    required this.reader,
    this.server = ServerState.starting,
    this.serverMessage,
    this.activeSession,
    this.log = const [],
  });

  static const maxLogEntries = 50;

  final ReaderStatus reader;
  final ServerState server;
  final String? serverMessage;

  /// Latest progress of the running session, null when idle.
  final SessionActivity? activeSession;
  final List<LogEntry> log;

  AgentState copyWith({
    ReaderStatus? reader,
    ServerState? server,
    String? serverMessage,
    SessionActivity? Function()? activeSession,
    List<LogEntry>? log,
  }) => AgentState(
    reader: reader ?? this.reader,
    server: server ?? this.server,
    serverMessage: serverMessage ?? this.serverMessage,
    activeSession: activeSession != null ? activeSession() : this.activeSession,
    log: log ?? this.log,
  );

  AgentState withLog(LogEntry entry) =>
      copyWith(log: [entry, ...log.take(maxLogEntries - 1)]);
}
