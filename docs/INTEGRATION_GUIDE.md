# ZK Fingerprint Agent: Integration Guide

This guide is written for an engineer, or a coding agent, adding fingerprint
admin approval to an existing **Flutter Web** app (bloc + dio) using a ZKTeco
USB reader (ZK9500, SLK20R, ZK6500, ZK8500R). Follow the sections in order.
Section 10 has the acceptance checklist.

---

## 1. The problem and the shape of the answer

A browser cannot talk to a USB fingerprint reader. So a small Windows app, the
**agent**, runs on every PC that has a reader. It owns the reader and exposes
it on `127.0.0.1` only. The web app talks to it over HTTP (dio) and a
WebSocket.

Every fingerprint operation is a **short session**:

```
web: "I need an admin's finger"      ──POST /v1/sessions──────────►  agent
web: connect to the session socket   ──WS  /v1/sessions/{id}/socket► agent
agent: ready → placeFinger …         ◄─────────── events ────────────
agent: verified {matched, candidateId}  (final event)
agent closes the socket. Session over. Reader free for the next one.
```

Sessions open and close many times a day, so they are cheap. The **reader
stays open** for the agent's whole life and is reopened on its own after being
unplugged. Opening a session does not touch the USB device.

```
┌──────────────── Browser (your Flutter Web app) ─────────────────┐
│  FingerprintDialog ─► FingerprintSessionBloc ─► HttpFingerprintBridge
│                                                   │ dio      │ WebSocket
└───────────────────────────────────────────────────┼──────────┼──┘
                                         http://127.0.0.1:8899  ws://127.0.0.1:8899
┌──────────────── zk_agent.exe (Flutter Windows) ───┼──────────┼──┐
│  AgentServer (shelf)  ─►  SessionManager  ─►  ReaderSupervisor  │
│  Host + Origin guard      one session at a time   keeps reader open, reconnects
│                                                   │             │
│                         reader isolate ─ dart:ffi ─► libzkfp.dll ─► USB reader
└─────────────────────────────────────────────────────────────────┘
```

---

## 2. What is in this repository

| Path | What it is | Used by |
|---|---|---|
| `packages/zk_bridge` | Pure Dart package. `protocol.dart`: wire models. `client.dart`: protocol + dio/WebSocket client + blocs | agent **and** your web app |
| `apps/zk_agent` | The Windows agent (`zk_agent.exe`) | installed on each reader PC |
| `apps/web_demo` | Reference Flutter Web app: enroll admins, approve an action, raw capture | copy patterns from it |
| `installer/zk_agent.iss` | Inno Setup script: installs the agent, starts it at login, registers `zkagent://` | IT / release |

Key files to read before changing anything:

- `packages/zk_bridge/lib/src/protocol/*`: every JSON shape on the wire.
- `packages/zk_bridge/lib/src/client/http_fingerprint_bridge.dart`: the client.
- `packages/zk_bridge/lib/src/client/fingerprint_session_bloc.dart`: the UI flow.
- `apps/zk_agent/lib/src/server/session_manager.dart`: session lifecycle.
- `apps/web_demo/lib/fingerprint/fingerprint_dialog.dart` and
  `apps/web_demo/lib/admin/admin_approval.dart`: the two files you will copy.

---

## 3. Protocol reference (v1)

Base URL `http://127.0.0.1:8899` (the port is configurable). All bodies are JSON.
Errors always look like:

```json
{ "error": { "code": "busy", "message": "Another fingerprint session is already running." } }
```

### 3.1 `GET /v1/health`

```json
{
  "protocolVersion": 1,
  "agentVersion": "1.0.0",
  "readerConnected": true,
  "busy": false,
  "readerModel": "ZK9500",
  "readerSerial": "1234567890",
  "mockReader": false
}
```

`mockReader: true` means the agent runs with `--mock`. **Never accept a mock
scan in production**; the backend should reject approvals from serial `MOCK-0001`.

### 3.2 `POST /v1/sessions`: open a session

Request (`SessionRequest`):

| Field | Type | Notes |
|---|---|---|
| `mode` | `"capture"` \| `"verify"` \| `"enroll"` | required |
| `purpose` | string | shown on the agent screen and log, e.g. `"Refund invoice #1042"` |
| `timeoutSeconds` | int 5–120, default 30 | wait per finger press |
| `includeImage` | bool | capture only: also return a BMP |
| `candidates` | `[{id, template}]` | verify only, 1–200 items, `template` = Base64 from an enroll |

Response `201` (`SessionTicket`):

```json
{
  "sessionId": "q2W…",
  "socketUrl": "ws://127.0.0.1:8899/v1/sessions/q2W…/socket?token=Xy…",
  "expiresAt": "2026-12-06T10:15:30.000Z"
}
```

Connect to `socketUrl` **within 10 seconds** or the session is dropped. The
token is single-use; don't log the URL.

Errors: `400 invalidRequest`, `403 forbidden` (origin), `409 busy`,
`503 readerNotConnected`.

### 3.3 `GET /v1/sessions/{id}/socket?token=…`: the session socket

The agent starts working as soon as the socket connects. It pushes events
(`BridgeEvent`) as JSON text frames:

| `type` | Fields | Final? |
|---|---|---|
| `ready` | `sessionId`, `mode` | no |
| `placeFinger` | `step`, `total`, `hint?` | no |
| `liftFinger` | `step`, `total` | no (enroll only) |
| `captured` | `template`, `imageBmp?`, `readerSerial?` | **yes** |
| `verified` | `matched`, `candidateId?`, `score`, `readerSerial?` | **yes** |
| `enrolled` | `template`, `readerSerial?` | **yes** |
| `failed` | `code`, `message` | **yes** |

Exactly one final event is sent, then the agent closes the socket (code 1000).

The client may send one message: `{"type":"cancel"}`. A `failed` event with
`code: "cancelled"` follows. Closing the socket also cancels.

### 3.4 `DELETE /v1/sessions/{id}`

Cancels a session (204, or 404 if it already ended). Rarely needed; closing the
socket does the same.

### 3.5 Error codes (`BridgeErrorCode`)

| Code | Meaning | Show the user |
|---|---|---|
| `agentUnavailable` | *client side*: agent not running **or** site not allowed (browsers hide CORS errors) | "Start the ZK Fingerprint Agent" |
| `readerNotConnected` | agent running, no reader / driver | "Plug in the reader" |
| `busy` | another session uses the reader | "Finish in the other window" |
| `timeout` | no finger in time, or socket never connected | "Try again" |
| `cancelled` | user cancelled / page closed | close the dialog silently |
| `differentFinger` | enroll presses kept mismatching | "Use one finger" |
| `invalidRequest`, `sessionNotFound` | programming error | log it |
| `forbidden` | origin not in allow list (only seen by non-browser clients) | fix `zk_agent.json` |
| `connectionLost` | *client side*: socket dropped mid-session | "Try again" |
| `readerError`, `internal` | SDK or agent fault | message + log |

### 3.6 Modes: which one to use

| Need | Mode | Where matching happens |
|---|---|---|
| Register an admin's finger | `enroll` (3 presses, merged) | n/a; store the template on the backend |
| Admin approves an action | `verify` with that admin set as candidates | on the agent (ZK algorithm) |
| Backend does the matching (ZKFinger SDK on the server) | `capture` | on your server |

Templates are different on every scan, even for the same finger. Never compare
them with `==` or use them as keys.

---

## 4. The admin approval flow

```
Cashier clicks "Refund"            Web app                           Agent                Backend
        │                             │                                │                     │
        │──── click ─────────────────►│ GET admin templates (dio) ─────┼────────────────────►│
        │                             │◄───────────────────────────────┼──── [{id,template}] │
        │                             │ POST /v1/sessions {verify, candidates}               │
        │                             │───────────────────────────────►│                     │
        │                             │◄── 201 {socketUrl} ────────────│                     │
        │                             │ WS connect ───────────────────►│                     │
        │                             │◄── ready, placeFinger ─────────│                     │
        │   admin puts finger ────────┼────────────────────────────────► reader              │
        │                             │◄── verified {matched, candidateId, score} ───────────│
        │                             │    (agent closes socket)       │                     │
        │                             │ POST /approvals {action, adminId, score, serial} ───►│
        │                             │◄─────────────────────────────── 200 / 403 ───────────│
        │◄── refund done ─────────────│                                │                     │
```

---

## 5. Applying it to your Flutter Web app

### 5.1 Add the package

`pubspec.yaml` of the web app:

```yaml
dependencies:
  flutter_bloc: ^9.1.1   # 8.1+ also works
  dio: ^5.4.0
  zk_bridge:
    git:
      url: https://github.com/<owner>/<this-repo>.git
      path: packages/zk_bridge
      ref: main           # pin a tag or commit for releases
```

For a private repo the build machine needs git access. The alternative is to
copy `packages/zk_bridge` into your repo and use `path:`.

Import **only** `package:zk_bridge/client.dart` in the web app.

### 5.2 Provide the bridge and the status cubit

Near the root of the app (once):

```dart
const agentUrl = String.fromEnvironment('ZK_AGENT_URL', defaultValue: 'http://127.0.0.1:8899');

final bridge = HttpFingerprintBridge(agentUrl: Uri.parse(agentUrl));

MultiRepositoryProvider(
  providers: [RepositoryProvider<FingerprintBridge>.value(value: bridge)],
  child: BlocProvider(
    create: (_) => AgentStatusCubit(bridge)..start(), // polls /v1/health every 5 s
    child: App(),
  ),
);
```

Rules:

- `HttpFingerprintBridge` creates **its own** Dio. Do not pass your API Dio;
  its auth interceptor must never send tokens to localhost.
- Start `AgentStatusCubit` only on screens/roles that need fingerprints if you
  want to avoid polling for everyone.

### 5.3 Copy the dialog and the approval helper

Copy these from `apps/web_demo/lib` into your app (adjust imports and theme):

- `fingerprint/fingerprint_dialog.dart`: `FingerprintDialog.show(context, request:, title:)`.
  Creates a fresh `FingerprintSessionBloc` per dialog, shows progress, Cancel,
  Try again, and friendly errors. It returns the `SessionResult` or `null`.
- `fingerprint/agent_status_chip.dart`: optional status chip for the app bar.
- `admin/admin_approval.dart`: `requestAdminApproval(context, action:)`.

Use it at every protected action:

```dart
final admin = await requestAdminApproval(context, action: 'Refund invoice #${invoice.no}');
if (admin == null) return;              // cancelled, no match, or agent missing
await refunds.approve(invoice.id, approvedBy: admin.id);
```

### 5.4 Wire the repository to your backend (dio)

Replace `InMemoryAdminRepository` with `ApiAdminRepository` (in
`admin/admin_repository.dart`) using your **authenticated** API Dio. Map the
endpoints to your API. The backend needs:

| Endpoint (example) | Purpose |
|---|---|
| `GET /admins` → `[{id, name, fingerprintTemplate?}]` | candidates for verify. Only for logged-in staff of that branch. |
| `PUT /admins/{id}/fingerprint {template}` | save an enrollment. Only an admin may enroll themselves or others. |
| `POST /approvals {action, adminId, score, readerSerial, sessionId}` | audit log, **recommended**. |

If you have many admins, filter candidates server side (branch, role) so a
verify session never carries more than a few dozen templates.

### 5.5 Enrollment screen

```dart
final result = await FingerprintDialog.show(
  context,
  title: 'Enroll ${admin.name}',
  request: SessionRequest.enroll(purpose: 'Enroll ${admin.name}'),
);
if (result is FingerEnrolled) {
  await adminRepository.saveFingerprint(admin.id, result.template);
}
```

### 5.6 Without the dialog (headless)

```dart
final result = await bridge.run(SessionRequest.verify(candidates, purpose: 'Void sale'));
// FingerVerified / FingerCaptured / FingerEnrolled, or throws BridgeException
```

### 5.7 Bloc usage directly (custom UI)

```dart
BlocProvider(
  create: (ctx) => FingerprintSessionBloc(ctx.read<FingerprintBridge>())
    ..add(FingerprintSessionStarted(SessionRequest.capture())),
  child: BlocBuilder<FingerprintSessionBloc, FingerprintSessionState>(
    builder: (context, state) => switch (state) {
      FingerprintSessionIdle() || FingerprintSessionConnecting() => const Text('Connecting…'),
      FingerprintSessionWaiting(:final liftFinger) => Text(liftFinger ? 'Lift' : 'Place finger'),
      FingerprintSessionSucceeded(:final result) => Text('Done: $result'),
      FingerprintSessionFailed(:final message) => Text(message),
    },
  ),
);
// cancel: context.read<FingerprintSessionBloc>().add(const FingerprintSessionCancelled());
```

---

## 6. Security model: read before shipping

What the agent enforces:

1. **Loopback only.** The server binds `127.0.0.1`; nothing on the LAN can reach it.
2. **Host header check.** Only `127.0.0.1`, `localhost`, `[::1]` are accepted.
   This blocks DNS-rebinding pages.
3. **Origin allow list.** Browsers always send `Origin`, and WebSockets are not
   protected by CORS, so this check is what stops a random website from using
   the reader. Requests **without** an Origin come from local programs and are
   allowed: a local program could load the DLL itself anyway.
4. **One-time socket token** returned only to the page that opened the session.
5. **One session at a time**, a 10 s connect window, per-press timeouts, and
   cleanup when the page disconnects, so a crashed tab cannot leave the reader stuck.

What it does **not** give you, and what to do about it:

- **The browser is not a trusted party.** In `verify` mode the matching happens
  on the user's PC, and someone with dev tools can forge `{matched: true}` in
  their own browser. For admin approval of money actions:
  - log every approval server side (who, what, score, reader serial, time), **and**
  - for high-value actions, prefer `capture` mode and match on the server with
    the ZKFinger SDK (Windows/Linux builds exist) using the stored templates.
    Then the browser never sees admin templates and cannot fake a match.
- **Templates are biometric personal data.** Encrypt at rest, HTTPS only,
  never log them, send candidate templates only to authenticated staff pages,
  and delete them when an admin leaves.
- **Mock mode.** Reject `readerSerial == "MOCK-0001"` on the backend in production.

---

## 7. Deploying the agent

### 7.1 Build

```powershell
cd apps/zk_agent
# copy the x64 DLLs from the ZKFinger SDK into windows/zkfp/ first
flutter build windows --release
```

Ship the whole `build/windows/x64/runner/Release/` folder.

### 7.2 Per-PC prerequisites

- ZKFinger SDK driver installed (the SDK `setup.exe`). Check the SDK demo first;
  if it can't capture, the agent can't either.
- `libzkfp.dll` **x64** next to `zk_agent.exe` (bundled from `windows/zkfp/`)
  or in `System32`.
- Close ZKBio / the SDK demo; only one program can hold the reader.

### 7.3 `zk_agent.json` (next to the exe)

```json
{
  "port": 8899,
  "allowedOrigins": ["https://erp.example.com", "https://staging.erp.example.com"],
  "matchThreshold": 50,
  "mockReader": false
}
```

- `http://localhost:*` and `http://127.0.0.1:*` are always allowed (development).
- `matchThreshold`: the SDK demo treats any score > 0 as a match; 50 is a
  stricter start for admin approval. Tune it with your own readers: log scores
  for genuine and wrong fingers for a week, then pick the value.
- Command line overrides: `zk_agent.exe --mock`, `--port=9000`.

### 7.4 Installer, autostart, launch from the browser

`installer/zk_agent.iss` (Inno Setup 6):

- installs to `Program Files\ZK Fingerprint Agent`, with `zk_agent.json`,
- starts the agent at Windows login (`HKCU\…\Run`),
- registers the `zkagent://` URL protocol, so the web app can offer a
  "Start agent" link when `/v1/health` fails:

```dart
// package:url_launcher
launchUrl(Uri.parse('zkagent://start'));
```

The agent refuses to start twice: the second copy finds the port taken and
says so.

### 7.5 Browser notes

- An HTTPS page calling `http://127.0.0.1` is allowed by Chrome, Edge and Firefox
  (loopback counts as secure), so no certificate is needed.
- Chrome's Private Network Access preflight is answered (`Access-Control-Allow-Private-Network`).
- Newer Chrome versions ask the user once for permission before a public site
  connects to local devices or apps. Tell users to click **Allow**, or on managed
  PCs pre-allow your origin with the Chrome/Edge enterprise policy for local
  network access (check the current policy name in Chrome Enterprise docs for
  your version).

---

## 8. Developing without a reader

```powershell
# terminal 1: fake reader, every press succeeds after 1.5 s
cd apps/zk_agent; flutter run -d windows --dart-entrypoint-args=--mock

# terminal 2
cd apps/web_demo; flutter run -d chrome --web-port 5000
```

Manual API checks:

```powershell
curl.exe http://127.0.0.1:8899/v1/health
curl.exe -X POST http://127.0.0.1:8899/v1/sessions -H "content-type: application/json" -d "{\"mode\":\"capture\"}"
```

The agent's own tests (`apps/zk_agent/test/agent_server_test.dart`) run the
real server with the mock reader and the real client, so they are the
executable spec of the protocol.

---

## 9. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| Web says "agent not running" but it is | The site's origin is not in `allowedOrigins`. The agent log shows "Blocked a request from …". |
| `readerNotConnected` | Driver missing, cable, or ZKBio holds the reader. The agent retries every 5 s; "Retry now" forces it. |
| Agent card: "libzkfp.dll could not be loaded" | Install the SDK or put the x64 DLLs next to the exe. Error 193 = x86 DLL. |
| `busy` all the time | Another tab has a dialog open. Sessions also end on their own after the timeout. |
| Verify never matches | Admin enrolled a different finger, `matchThreshold` too high, or templates from another vendor/algorithm. |
| "Port 8899 is taken" | The agent is already running (tray/autostart), or another app uses the port; change `port` and `ZK_AGENT_URL`. |
| Chrome shows a local-network permission prompt | Expected on newer Chrome: allow it, or use the enterprise policy. |

---

## 10. Acceptance checklist (for the agent applying this)

- [ ] `zk_bridge` added; web app imports only `package:zk_bridge/client.dart`.
- [ ] One `HttpFingerprintBridge` provided as `FingerprintBridge`; it uses its own Dio.
- [ ] `FingerprintDialog` + `requestAdminApproval` copied and themed.
- [ ] `AdminRepository` talks to the real backend with the authenticated Dio.
- [ ] Every protected action awaits `requestAdminApproval` and aborts on `null`.
- [ ] Backend endpoints exist: list candidates (authorized), save enrollment, log approval.
- [ ] Backend rejects approvals from mock readers in production.
- [ ] Production web origin(s) added to `zk_agent.json` on every reader PC.
- [ ] Tested with `--mock`: enroll, approve (match), approve (other finger → denied),
      cancel, agent stopped (friendly error), two tabs (busy).
- [ ] Tested with the real reader on one PC before rollout; `matchThreshold` tuned.
