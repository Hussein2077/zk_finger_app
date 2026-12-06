import 'dart:async';

import 'package:test/test.dart';
import 'package:zk_bridge/client.dart';

class FakeConnection implements BridgeConnection {
  final controller = StreamController<BridgeEvent>();
  bool cancelled = false;
  bool closed = false;

  @override
  String get sessionId => 's1';

  @override
  Stream<BridgeEvent> get events => controller.stream;

  @override
  void cancel() {
    cancelled = true;
    controller
      ..add(const SessionFailed(BridgeErrorCode.cancelled, 'Cancelled'))
      ..close();
  }

  @override
  Future<void> close() async => closed = true;
}

class FakeBridge implements FingerprintBridge {
  FakeBridge({this.openError});

  final BridgeException? openError;
  final connection = FakeConnection();

  @override
  Future<AgentHealth> health() async => const AgentHealth(
      protocolVersion: 1,
      agentVersion: 'test',
      readerConnected: true,
      busy: false);

  @override
  Future<BridgeConnection> open(SessionRequest request) async {
    if (openError != null) throw openError!;
    return connection;
  }
}

void main() {
  test('walks through a capture and closes the socket', () async {
    final bridge = FakeBridge();
    final bloc = FingerprintSessionBloc(bridge);
    final states = <FingerprintSessionState>[];
    final sub = bloc.stream.listen(states.add);

    bloc.add(const FingerprintSessionStarted(SessionRequest.capture()));
    await Future<void>.delayed(Duration.zero);
    final agent = bridge.connection.controller
      ..add(const SessionReady(sessionId: 's1', mode: SessionMode.capture))
      ..add(const PlaceFinger(step: 1, total: 1))
      ..add(const FingerCaptured(template: 'T'));
    unawaited(agent.close());
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(states, [
      isA<FingerprintSessionConnecting>(),
      isA<FingerprintSessionWaiting>(),
      isA<FingerprintSessionSucceeded>().having(
          (s) => (s.result as FingerCaptured).template, 'template', 'T'),
    ]);
    expect(bridge.connection.closed, isTrue);
    await sub.cancel();
    await bloc.close();
  });

  test('reports an unreachable agent', () async {
    final bloc = FingerprintSessionBloc(FakeBridge(
        openError:
            const BridgeException(BridgeErrorCode.agentUnavailable, 'down')));
    bloc.add(const FingerprintSessionStarted(SessionRequest.capture()));
    await expectLater(
      bloc.stream,
      emitsInOrder([
        isA<FingerprintSessionConnecting>(),
        isA<FingerprintSessionFailed>()
            .having((s) => s.code, 'code', BridgeErrorCode.agentUnavailable),
      ]),
    );
    await bloc.close();
  });

  test('cancel goes through the agent', () async {
    final bridge = FakeBridge();
    final bloc = FingerprintSessionBloc(bridge);
    bloc.add(const FingerprintSessionStarted(SessionRequest.enroll()));
    await Future<void>.delayed(Duration.zero);
    bridge.connection.controller.add(const PlaceFinger(step: 1, total: 3));
    await Future<void>.delayed(Duration.zero);

    bloc.add(const FingerprintSessionCancelled());
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(bridge.connection.cancelled, isTrue);
    expect(
        bloc.state,
        isA<FingerprintSessionFailed>()
            .having((s) => s.code, 'code', BridgeErrorCode.cancelled));
    await bloc.close();
  });
}
