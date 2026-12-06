import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../protocol/agent_health.dart';
import '../protocol/bridge_error.dart';
import '../protocol/bridge_event.dart';
import '../protocol/constants.dart';
import '../protocol/session_request.dart';
import '../protocol/session_ticket.dart';
import 'fingerprint_bridge.dart';

typedef SocketConnector = WebSocketChannel Function(Uri url);

/// Talks to the agent on this computer: dio for the HTTP endpoints, a
/// WebSocket for each session.
///
/// Give it its own [Dio]. Don't pass your API client: its interceptors
/// (auth headers, base URL) have no business on localhost.
class HttpFingerprintBridge implements FingerprintBridge {
  HttpFingerprintBridge({
    Uri? agentUrl,
    Dio? dio,
    SocketConnector? connectSocket,
  })  : agentUrl = agentUrl ?? Uri.parse('http://127.0.0.1:$defaultAgentPort'),
        _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 3),
              receiveTimeout: const Duration(seconds: 10),
            )),
        _connectSocket = connectSocket ?? WebSocketChannel.connect;

  final Uri agentUrl;
  final Dio _dio;
  final SocketConnector _connectSocket;

  @override
  Future<AgentHealth> health() async {
    final data = await _send(() => _dio.getUri(_url('/v1/health')));
    return AgentHealth.fromJson(data);
  }

  @override
  Future<BridgeConnection> open(SessionRequest request) async {
    final data = await _send(
      () => _dio.postUri(_url('/v1/sessions'), data: request.toJson()),
    );
    final ticket = SessionTicket.fromJson(data);

    final channel = _connectSocket(ticket.socketUrl);
    try {
      await channel.ready;
    } catch (_) {
      throw const BridgeException(BridgeErrorCode.agentUnavailable,
          'Could not connect to the fingerprint session.');
    }
    return _SocketConnection(ticket.sessionId, channel);
  }

  Uri _url(String path) => agentUrl.replace(path: path);

  Future<Map<String, Object?>> _send(
    Future<Response<Object?>> Function() request,
  ) async {
    try {
      final response = await request();
      return _asMap(response.data) ?? const {};
    } on DioException catch (e) {
      throw _toBridgeException(e);
    }
  }

  BridgeException _toBridgeException(DioException e) {
    final response = e.response;
    if (response == null) {
      // In a browser this is also what a CORS rejection looks like, so the
      // message covers both cases.
      return const BridgeException(
        BridgeErrorCode.agentUnavailable,
        'The ZK Fingerprint Agent is not running on this computer, '
        'or it does not allow this website.',
      );
    }
    final error = _asMap(_asMap(response.data)?['error']);
    if (error != null) return BridgeException.fromJson(error);
    return BridgeException(BridgeErrorCode.internal,
        'The agent answered with HTTP ${response.statusCode}.');
  }

  /// Dio hands back a decoded map for JSON responses and a string when the
  /// content type is missing; accept both.
  static Map<String, Object?>? _asMap(Object? data) {
    if (data is String && data.isNotEmpty) {
      try {
        data = jsonDecode(data);
      } on FormatException {
        return null;
      }
    }
    return data is Map ? data.cast<String, Object?>() : null;
  }
}

class _SocketConnection implements BridgeConnection {
  _SocketConnection(this.sessionId, this._channel);

  @override
  final String sessionId;

  final WebSocketChannel _channel;

  @override
  late final Stream<BridgeEvent> events = _read();

  Stream<BridgeEvent> _read() async* {
    try {
      await for (final message in _channel.stream) {
        final json =
            (jsonDecode(message as String) as Map).cast<String, Object?>();
        final event = BridgeEvent.fromJson(json);
        yield event;
        if (event.isFinal) return;
      }
    } catch (_) {
      // A broken socket or a garbled message ends the session the same way.
    }
    yield const SessionFailed(BridgeErrorCode.connectionLost,
        'Lost the connection to the fingerprint agent.');
  }

  @override
  void cancel() {
    try {
      _channel.sink.add(jsonEncode({'type': cancelCommand}));
    } catch (_) {
      // Already closed: nothing left to cancel.
    }
  }

  @override
  Future<void> close() async {
    try {
      await _channel.sink.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }
}
