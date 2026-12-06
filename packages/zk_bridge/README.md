# zk_bridge

Shared code for the ZK Fingerprint Agent.

- `package:zk_bridge/protocol.dart`: the wire protocol (requests, events, error
  codes). Plain Dart; the agent imports only this.
- `package:zk_bridge/client.dart`: protocol, plus `HttpFingerprintBridge` (dio +
  WebSocket), `FingerprintSessionBloc` and `AgentStatusCubit`. The web app
  imports this.

```dart
final bridge = HttpFingerprintBridge(); // http://127.0.0.1:8899
final result = await bridge.run(SessionRequest.verify(candidates, purpose: 'Refund #1042'));
if (result is FingerVerified && result.matched) {
  print('Approved by ${result.candidateId}');
}
```

See `docs/INTEGRATION_GUIDE.md` at the repository root for the full protocol.
