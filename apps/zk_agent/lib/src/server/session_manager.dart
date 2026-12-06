import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:zk_bridge/protocol.dart';

import '../reader/bmp.dart';
import '../reader/fingerprint_reader.dart';
import '../reader/reader_supervisor.dart';

class BridgeSession {
  BridgeSession({
    required this.id,
    required this.token,
    required this.request,
    required this.candidates,
    required this.expiresAt,
    this.origin,
  });

  final String id;
  final String token;
  final SessionRequest request;
  final List<({String id, Uint8List template})> candidates;
  final DateTime expiresAt;
  final String? origin;

  WebSocketChannel? socket;
  Timer? expiry;
  bool cancelled = false;
  bool finished = false;
}

/// Something worth showing on the agent screen.
class SessionActivity {
  SessionActivity(this.session, this.message, {this.result})
    : at = DateTime.now();

  final BridgeSession session;
  final String message;

  /// Set once the session is over.
  final BridgeEvent? result;
  final DateTime at;

  bool get finished => result != null;
  bool get succeeded => result is SessionResult;
}

/// Owns the session lifecycle:
///
///   open (HTTP)  ->  attach socket (WS)  ->  run  ->  one final event  ->  close
///
/// There is one reader, so there is at most one session at a time. A session
/// whose page never connects, or whose socket drops, is cleaned up on its own
/// so a crashed tab can't leave the reader stuck as "busy".
class SessionManager {
  SessionManager({
    required ReaderSupervisor readers,
    this.matchThreshold = 50,
    this.connectWindow = const Duration(seconds: 10),
    this.liftPause = const Duration(milliseconds: 1200),
  }) : _readers = readers;

  final ReaderSupervisor _readers;
  final int matchThreshold;

  /// How long the page has to connect the socket after opening a session.
  final Duration connectWindow;

  /// Pause between enrollment presses so the same press isn't read twice.
  final Duration liftPause;

  final _activity = StreamController<SessionActivity>.broadcast();
  final _random = Random.secure();
  BridgeSession? _active;

  Stream<SessionActivity> get activity => _activity.stream;
  bool get isBusy => _active != null;

  BridgeSession open(SessionRequest request, {String? origin}) {
    if (_active != null) {
      throw const BridgeException(
        BridgeErrorCode.busy,
        'Another fingerprint session is already running.',
      );
    }
    _readers.reader; // Fail now, with a clear error, if there is no reader.

    final session = BridgeSession(
      id: _randomId(),
      token: _randomId(),
      request: request,
      candidates: _decodeCandidates(request.candidates),
      expiresAt: DateTime.now().add(connectWindow),
      origin: origin,
    );
    session.expiry = Timer(connectWindow, () {
      _finish(
        session,
        const SessionFailed(
          BridgeErrorCode.timeout,
          'The page did not connect to the session in time.',
        ),
      );
    });
    _active = session;
    _report(session, 'Waiting for the page to connect');
    return session;
  }

  BridgeSession? find(String id) => _active?.id == id ? _active : null;

  void attach(BridgeSession session, WebSocketChannel socket) {
    if (session.socket != null || session.finished) {
      socket.sink.close(ws_status.policyViolation, 'Session already in use');
      return;
    }
    session.expiry?.cancel();
    session.socket = socket;
    socket.stream.listen(
      (message) {
        if (_isCancel(message)) cancel(session.id);
      },
      // The page closed the tab or navigated away.
      onDone: () => cancel(session.id),
      onError: (_) => cancel(session.id),
    );
    unawaited(_run(session));
  }

  /// Returns false when there is no such session.
  bool cancel(String id) {
    final session = find(id);
    if (session == null) return false;
    session.cancelled = true;
    if (session.socket == null) {
      _finish(
        session,
        const SessionFailed(BridgeErrorCode.cancelled, 'Cancelled'),
      );
    } else {
      // The running capture throws "cancelled" and _run finishes the session.
      try {
        unawaited(_readers.reader.cancel());
      } on BridgeException {
        // No reader anymore; _run is already failing on its own.
      }
    }
    return true;
  }

  Future<void> dispose() async {
    final session = _active;
    if (session != null) {
      _finish(
        session,
        const SessionFailed(
          BridgeErrorCode.cancelled,
          'The agent is shutting down.',
        ),
      );
    }
    await _activity.close();
  }

  Future<void> _run(BridgeSession session) async {
    BridgeEvent result;
    try {
      _send(
        session,
        SessionReady(sessionId: session.id, mode: session.request.mode),
      );
      final reader = _readers.reader;
      result = switch (session.request.mode) {
        SessionMode.capture => await _capture(session, reader),
        SessionMode.verify => await _verify(session, reader),
        SessionMode.enroll => await _enroll(session, reader),
      };
    } on BridgeException catch (e) {
      result = SessionFailed(e.code, e.message);
    } on ReaderException catch (e) {
      if (e.kind == ReaderErrorKind.deviceLost) {
        unawaited(_readers.reportLost(e));
      }
      result = SessionFailed(_errorCodeFor(e.kind), e.message);
    } catch (e) {
      result = SessionFailed(BridgeErrorCode.internal, '$e');
    }
    _finish(session, result);
  }

  Future<SessionResult> _capture(
    BridgeSession session,
    FingerprintReader reader,
  ) async {
    final scan = await _press(session, reader);
    return FingerCaptured(
      template: base64Encode(scan.template),
      imageBmp: session.request.includeImage
          ? base64Encode(grayToBmp(scan.image, scan.width, scan.height))
          : null,
      readerSerial: _readerSerial,
    );
  }

  Future<SessionResult> _verify(
    BridgeSession session,
    FingerprintReader reader,
  ) async {
    final scan = await _press(session, reader);
    _report(
      session,
      'Matching against ${session.candidates.length} template(s)',
    );

    String? bestId;
    var bestScore = 0;
    for (final candidate in session.candidates) {
      final score = await reader.match(candidate.template, scan.template);
      if (score > bestScore) {
        bestScore = score;
        bestId = candidate.id;
      }
    }
    final matched = bestScore >= matchThreshold;
    return FingerVerified(
      matched: matched,
      candidateId: matched ? bestId : null,
      score: bestScore,
      readerSerial: _readerSerial,
    );
  }

  Future<SessionResult> _enroll(
    BridgeSession session,
    FingerprintReader reader,
  ) async {
    final presses = <Uint8List>[];
    var mismatches = 0;
    String? hint;

    while (presses.length < enrollPresses) {
      final step = presses.length + 1;
      final scan = await _press(
        session,
        reader,
        step: step,
        total: enrollPresses,
        hint: hint,
      );

      final sameFinger =
          presses.isEmpty ||
          await reader.match(presses.first, scan.template) >= matchThreshold;
      if (sameFinger) {
        presses.add(scan.template);
        hint = null;
      } else {
        if (++mismatches == 3) {
          throw const BridgeException(
            BridgeErrorCode.differentFinger,
            'The presses did not match. Start again and use one finger.',
          );
        }
        hint =
            'That was a different finger. Use the same finger as the first press.';
      }

      if (presses.length < enrollPresses) {
        _send(session, LiftFinger(step: step, total: enrollPresses));
        await Future<void>.delayed(liftPause);
      }
    }

    _throwIfCancelled(session);
    final merged = await reader.merge(presses[0], presses[1], presses[2]);
    return FingerEnrolled(
      template: base64Encode(merged),
      readerSerial: _readerSerial,
    );
  }

  Future<ReaderCapture> _press(
    BridgeSession session,
    FingerprintReader reader, {
    int step = 1,
    int total = 1,
    String? hint,
  }) async {
    _throwIfCancelled(session);
    _send(session, PlaceFinger(step: step, total: total, hint: hint));
    _report(
      session,
      total > 1 ? 'Place finger ($step of $total)' : 'Place finger',
    );
    final scan = await reader.capture(
      timeout: Duration(seconds: session.request.timeoutSeconds),
    );
    _throwIfCancelled(session);
    return scan;
  }

  void _finish(BridgeSession session, BridgeEvent result) {
    if (session.finished) return;
    _send(session, result);
    session.finished = true;
    session.expiry?.cancel();
    session.socket?.sink.close(ws_status.normalClosure);
    if (identical(_active, session)) _active = null;
    _report(session, _describe(result), result: result);
  }

  void _send(BridgeSession session, BridgeEvent event) {
    if (session.finished) return;
    try {
      session.socket?.sink.add(jsonEncode(event.toJson()));
    } catch (_) {
      // The page is gone; the socket's onDone handler cancels the session.
    }
  }

  void _report(BridgeSession session, String message, {BridgeEvent? result}) {
    if (!_activity.isClosed) {
      _activity.add(SessionActivity(session, message, result: result));
    }
  }

  void _throwIfCancelled(BridgeSession session) {
    if (session.cancelled) {
      throw const BridgeException(BridgeErrorCode.cancelled, 'Cancelled');
    }
  }

  String? get _readerSerial => _readers.status.info?.serial;

  String _randomId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static List<({String id, Uint8List template})> _decodeCandidates(
    List<FingerprintCandidate> candidates,
  ) {
    try {
      return [
        for (final c in candidates)
          (id: c.id, template: base64Decode(c.template)),
      ];
    } on FormatException {
      throw const BridgeException(
        BridgeErrorCode.invalidRequest,
        'A candidate template is not valid Base64.',
      );
    }
  }

  static bool _isCancel(Object? message) {
    if (message is! String) return false;
    try {
      final json = jsonDecode(message);
      return json is Map && json['type'] == cancelCommand;
    } on FormatException {
      return false;
    }
  }

  static BridgeErrorCode _errorCodeFor(ReaderErrorKind kind) => switch (kind) {
    ReaderErrorKind.timeout => BridgeErrorCode.timeout,
    ReaderErrorKind.cancelled => BridgeErrorCode.cancelled,
    ReaderErrorKind.deviceLost => BridgeErrorCode.readerNotConnected,
    ReaderErrorKind.failed => BridgeErrorCode.readerError,
  };

  static String _describe(BridgeEvent result) => switch (result) {
    FingerCaptured() => 'Fingerprint captured',
    FingerVerified(matched: true, :final candidateId) =>
      'Verified: $candidateId',
    FingerVerified() => 'No match',
    FingerEnrolled() => 'Enrolled',
    SessionFailed(:final message) => message,
    _ => '',
  };
}
