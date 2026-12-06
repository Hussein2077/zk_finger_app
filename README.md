# ZKTeco Fingerprint Bridge

Use a ZKTeco USB fingerprint reader (ZK9500, SLK20R, …) from a **Flutter Web**
app. A small Windows agent owns the reader and serves short fingerprint
sessions on `127.0.0.1`; the web app opens a session, gets the result over a
WebSocket, and the session closes. The main use case is **an admin approving
an action with their finger**.

```
Flutter Web app ──dio──►  POST /v1/sessions         ┐
                ──ws───►  /v1/sessions/{id}/socket  ├─ zk_agent.exe ─ libzkfp.dll ─ USB reader
                ◄──────── ready → placeFinger → verified (socket closes)
```

| | |
|---|---|
| `packages/zk_bridge` | Protocol models + dio/WebSocket client + `FingerprintSessionBloc`, `AgentStatusCubit` |
| `apps/zk_agent` | Windows agent: shelf server, session manager, FFI reader in its own isolate, mock reader |
| `apps/web_demo` | Flutter Web demo: enroll admins, approve a refund, raw capture |
| `docs/INTEGRATION_GUIDE.md` | **Full protocol, security model and step-by-step integration** |
| `installer/zk_agent.iss` | Inno Setup script (autostart + `zkagent://` link) |

## Try it without a reader

```powershell
cd apps/zk_agent
flutter run -d windows --dart-entrypoint-args=--mock
```

```powershell
cd apps/web_demo
flutter run -d chrome --web-port 5000
```

Enroll one of the demo admins, then press **Refund invoice #1042**.

## With a real reader

1. Install the ZKFinger SDK (driver) and check its demo captures.
2. Copy the SDK's **x64** DLLs into `apps/zk_agent/windows/zkfp/`.
3. `flutter build windows --release` in `apps/zk_agent`, run `zk_agent.exe`.
4. Put your site's origin in `zk_agent.json` next to the exe
   (see `apps/zk_agent/zk_agent.example.json`).

## Tests

```powershell
cd packages/zk_bridge; dart test
cd apps/zk_agent; flutter test     # real server + client against the mock reader
cd apps/web_demo; flutter test
```

ZKTeco SDK files are not included; get them from ZKTeco.
