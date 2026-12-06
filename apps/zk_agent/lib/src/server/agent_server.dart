import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:zk_bridge/protocol.dart';

import '../config/agent_config.dart';
import '../reader/reader_supervisor.dart';
import 'origin_policy.dart';
import 'session_manager.dart';

const agentVersion = '1.0.0';

/// The local API. Binds to 127.0.0.1 only, so nothing on the network can
/// reach it; only pages in the browser on this computer.
///
///   GET    /v1/health                  agent + reader status
///   POST   /v1/sessions                open a session, returns the socket URL
///   DELETE /v1/sessions/{id}           cancel a session
///   GET    /v1/sessions/{id}/socket    WebSocket with the session's events
class AgentServer {
  AgentServer({
    required this.config,
    required ReaderSupervisor readers,
    required SessionManager sessions,
  }) : _readers = readers,
       _sessions = sessions,
       _origins = OriginPolicy(config.allowedOrigins);

  final AgentConfig config;
  final ReaderSupervisor _readers;
  final SessionManager _sessions;
  final OriginPolicy _origins;
  final _rejectedOrigins = StreamController<String>.broadcast();
  HttpServer? _server;

  /// The real port; differs from the config when it says 0 (tests).
  int get port => _server?.port ?? config.port;

  /// Pages that were turned away, so the UI can explain why a site "can't
  /// find the agent". The browser itself only reports a CORS error.
  Stream<String> get rejectedOrigins => _rejectedOrigins.stream;

  Future<void> start() async {
    final router =
        Router(
            notFoundHandler: (_) => _error(
              404,
              const BridgeException(
                BridgeErrorCode.invalidRequest,
                'Unknown endpoint',
              ),
            ),
          )
          ..get('/v1/health', _health)
          ..post('/v1/sessions', _openSession)
          ..delete('/v1/sessions/<id>', _cancelSession)
          ..get('/v1/sessions/<id>/socket', _socket);

    final handler = const Pipeline()
        .addMiddleware(_guard)
        .addHandler(router.call);
    _server = await shelf_io.serve(
      handler,
      InternetAddress.loopbackIPv4,
      config.port,
    );
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  Response _health(Request request) {
    final reader = _readers.status;
    return _json(
      200,
      AgentHealth(
        protocolVersion: bridgeProtocolVersion,
        agentVersion: agentVersion,
        readerConnected: reader.isConnected,
        busy: _sessions.isBusy,
        readerModel: reader.info?.model,
        readerSerial: reader.info?.serial,
        mockReader: reader.info?.mock ?? false,
      ).toJson(),
    );
  }

  Future<Response> _openSession(Request request) async {
    try {
      final Object? body;
      try {
        body = jsonDecode(await request.readAsString());
      } on FormatException {
        throw const BridgeException(
          BridgeErrorCode.invalidRequest,
          'The body must be JSON.',
        );
      }
      if (body is! Map) {
        throw const BridgeException(
          BridgeErrorCode.invalidRequest,
          'The body must be a JSON object.',
        );
      }

      final session = _sessions.open(
        SessionRequest.fromJson(body.cast()),
        origin: request.headers['origin'],
      );
      final socketUrl = Uri(
        scheme: 'ws',
        host: request.requestedUri.host,
        port: port,
        path: '/v1/sessions/${session.id}/socket',
        queryParameters: {'token': session.token},
      );
      return _json(
        201,
        SessionTicket(
          sessionId: session.id,
          socketUrl: socketUrl,
          expiresAt: session.expiresAt,
        ).toJson(),
      );
    } on BridgeException catch (e) {
      return _error(_statusFor(e.code), e);
    }
  }

  Response _cancelSession(Request request, String id) {
    if (_sessions.cancel(id)) return Response(204);
    return _error(
      404,
      const BridgeException(
        BridgeErrorCode.sessionNotFound,
        'No such session.',
      ),
    );
  }

  FutureOr<Response> _socket(Request request, String id) {
    final session = _sessions.find(id);
    if (session == null) {
      return _error(
        404,
        const BridgeException(
          BridgeErrorCode.sessionNotFound,
          'The session has ended or never existed.',
        ),
      );
    }
    if (request.url.queryParameters['token'] != session.token) {
      return _error(
        403,
        const BridgeException(
          BridgeErrorCode.forbidden,
          'Wrong session token.',
        ),
      );
    }
    return webSocketHandler((socket, _) => _sessions.attach(session, socket))(
      request,
    );
  }

  /// Every request passes through here first:
  ///  * Host must be loopback: blocks DNS-rebinding pages that resolve their
  ///    own domain to 127.0.0.1.
  ///  * Origin must be allow-listed. Browsers always send it, and WebSockets
  ///    are not covered by CORS, so this check is what protects the socket.
  ///    Requests with no Origin come from local programs, not web pages.
  Handler _guard(Handler inner) => (request) async {
    if (!_isLoopbackHost(request.headers['host'])) {
      return _error(
        403,
        const BridgeException(
          BridgeErrorCode.forbidden,
          'Unexpected Host header.',
        ),
      );
    }

    final origin = request.headers['origin'];
    if (origin != null && !_origins.allows(origin)) {
      _rejectedOrigins.add(origin);
      return _error(
        403,
        BridgeException(
          BridgeErrorCode.forbidden,
          'Origin $origin is not allowed. Add it to allowedOrigins in zk_agent.json.',
        ),
      );
    }

    final cors = {
      'access-control-allow-origin': ?origin,
      'access-control-allow-methods': 'GET, POST, DELETE, OPTIONS',
      'access-control-allow-headers': 'content-type',
      // Chrome asks this before letting a public site talk to localhost.
      'access-control-allow-private-network': 'true',
      'access-control-max-age': '600',
      'vary': 'Origin',
    };
    if (request.method == 'OPTIONS') return Response(204, headers: cors);

    final response = await inner(request);
    return response.change(headers: cors);
  };

  bool _isLoopbackHost(String? host) {
    if (host == null) return false;
    final name = host.startsWith('[')
        ? host.substring(0, host.indexOf(']') + 1)
        : host.split(':').first;
    return const {
      '127.0.0.1',
      'localhost',
      '[::1]',
    }.contains(name.toLowerCase());
  }

  static int _statusFor(BridgeErrorCode code) => switch (code) {
    BridgeErrorCode.invalidRequest => 400,
    BridgeErrorCode.forbidden => 403,
    BridgeErrorCode.sessionNotFound => 404,
    BridgeErrorCode.busy => 409,
    BridgeErrorCode.readerNotConnected => 503,
    _ => 500,
  };

  static Response _json(int status, Object body) => Response(
    status,
    body: jsonEncode(body),
    headers: {'content-type': 'application/json'},
  );

  static Response _error(int status, BridgeException e) =>
      _json(status, {'error': e.toJson()});
}
