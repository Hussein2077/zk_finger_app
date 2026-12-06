import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zk_bridge/client.dart';
import 'package:zk_web_demo/fingerprint/fingerprint_dialog.dart';

class ScriptedConnection implements BridgeConnection {
  ScriptedConnection(this.script);

  final List<BridgeEvent> script;

  @override
  String get sessionId => 'test';

  @override
  Stream<BridgeEvent> get events => Stream.fromIterable(script);

  @override
  void cancel() {}

  @override
  Future<void> close() async {}
}

class ScriptedBridge implements FingerprintBridge {
  ScriptedBridge(this.script);

  final List<BridgeEvent> script;

  @override
  Future<AgentHealth> health() => throw UnimplementedError();

  @override
  Future<BridgeConnection> open(SessionRequest request) async =>
      ScriptedConnection(script);
}

Future<SessionResult?> runDialog(
  WidgetTester tester,
  List<BridgeEvent> script,
) async {
  final result = Completer<SessionResult?>();
  await tester.pumpWidget(
    RepositoryProvider<FingerprintBridge>.value(
      value: ScriptedBridge(script),
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result.complete(
              await FingerprintDialog.show(
                context,
                title: 'Approve',
                request: const SessionRequest.verify([
                  FingerprintCandidate(id: 'a', template: 'AA=='),
                ]),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return result.isCompleted ? result.future : null;
}

void main() {
  testWidgets('a match closes the dialog with the result', (tester) async {
    final result = await runDialog(tester, const [
      PlaceFinger(step: 1, total: 1),
      FingerVerified(matched: true, score: 90, candidateId: 'a'),
    ]);
    expect(result, isA<FingerVerified>());
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('no match keeps the dialog open with a retry', (tester) async {
    final result = await runDialog(tester, const [
      FingerVerified(matched: false, score: 3),
    ]);
    expect(result, isNull);
    expect(find.text('Fingerprint not recognised.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('an agent error is explained', (tester) async {
    await runDialog(tester, const [
      SessionFailed(BridgeErrorCode.readerNotConnected, 'raw message'),
    ]);
    expect(
      find.textContaining('No fingerprint reader is plugged in'),
      findsOneWidget,
    );
  });
}
