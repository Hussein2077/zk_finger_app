import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';

import '../protocol/agent_health.dart';
import '../protocol/bridge_error.dart';
import 'fingerprint_bridge.dart';

enum AgentAvailability {
  checking,

  /// Not running, or this site is not in its allow list.
  offline,

  /// Running, but no reader is plugged in or the protocol version differs.
  notReady,

  ready,
}

@immutable
class AgentStatus {
  const AgentStatus(this.availability, {this.health, this.message});

  final AgentAvailability availability;
  final AgentHealth? health;
  final String? message;
}

/// Polls `GET /v1/health` so the UI can show whether fingerprint approval is
/// possible on this computer before anyone clicks a button.
class AgentStatusCubit extends Cubit<AgentStatus> {
  AgentStatusCubit(
    this._bridge, {
    this.interval = const Duration(seconds: 5),
  }) : super(const AgentStatus(AgentAvailability.checking));

  final FingerprintBridge _bridge;
  final Duration interval;
  Timer? _timer;
  bool _checking = false;

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => refresh());
    refresh();
  }

  Future<void> refresh() async {
    if (_checking) return;
    _checking = true;
    try {
      final health = await _bridge.health();
      if (isClosed) return;
      if (!health.isCompatible) {
        emit(AgentStatus(AgentAvailability.notReady,
            health: health,
            message: 'Agent ${health.agentVersion} speaks protocol '
                'v${health.protocolVersion}. Update the agent.'));
      } else if (!health.readerConnected) {
        emit(AgentStatus(AgentAvailability.notReady,
            health: health, message: 'No fingerprint reader connected.'));
      } else {
        emit(AgentStatus(AgentAvailability.ready, health: health));
      }
    } on BridgeException catch (e) {
      if (!isClosed) {
        emit(AgentStatus(AgentAvailability.offline, message: e.message));
      }
    } finally {
      _checking = false;
    }
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
