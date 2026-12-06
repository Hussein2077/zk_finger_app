# zk_agent

The ZK Fingerprint Agent for Windows. It owns the ZKTeco reader and serves fingerprint
sessions on `http://127.0.0.1:8899`. See `docs/INTEGRATION_GUIDE.md` in the repository root.

```powershell
flutter run -d windows --dart-entrypoint-args=--mock   # no reader needed
flutter build windows --release
```

Code map: `lib/src/reader` (SDK, isolate, mock, reconnect), `lib/src/server` (HTTP/WebSocket,
sessions, origin policy), `lib/src/ui` (cubit and status screen).
