import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/io.dart';
import 'package:zk_agent/src/config/agent_config.dart';
import 'package:zk_agent/src/reader/fingerprint_reader.dart';
import 'package:zk_agent/src/reader/mock_fingerprint_reader.dart';
import 'package:zk_agent/src/reader/reader_supervisor.dart';
import 'package:zk_agent/src/server/agent_server.dart';
import 'package:zk_agent/src/server/session_manager.dart';
import 'package:zk_bridge/client.dart';

const webOrigin = 'http://localhost:5000';

class MissingReader extends MockFingerprintReader {
  @override
  Future<ReaderInfo> open() async =>
      throw const ReaderException(ReaderErrorKind.failed, 'No reader found');
}

void main() {
  // flutter_test fakes HttpClient; these tests need real sockets.
  setUpAll(() => HttpOverrides.global = null);

  late MockFingerprintReader reader;
  late ReaderSupervisor readers;
  late SessionManager sessions;
  late AgentServer server;

  Future<void> startAgent({FingerprintReader? withReader}) async {
    reader = MockFingerprintReader(
      pressDelay: const Duration(milliseconds: 30),
    );
    readers = ReaderSupervisor(() => withReader ?? reader);
    await readers.connect();
    sessions = SessionManager(
      readers: readers,
      connectWindow: const Duration(milliseconds: 400),
      liftPause: Duration.zero,
    );
    server = AgentServer(
      config: const AgentConfig(port: 0),
      readers: readers,
      sessions: sessions,
    );
    await server.start();
  }

  tearDown(() async {
    await server.stop();
    await sessions.dispose();
    await readers.dispose();
  });

  Uri agentUrl() => Uri.parse('http://127.0.0.1:${server.port}');

  HttpFingerprintBridge bridge({String origin = webOrigin}) =>
      HttpFingerprintBridge(
        agentUrl: agentUrl(),
        dio: Dio(BaseOptions(headers: {'origin': origin})),
        connectSocket: (url) =>
            IOWebSocketChannel.connect(url, headers: {'origin': origin}),
      );

  String templateOf(String finger) =>
      base64Encode(MockFingerprintReader.templateFor(finger));

  group('with a reader', () {
    setUp(startAgent);

    test('health reports the reader', () async {
      final health = await bridge().health();
      expect(health.readerConnected, isTrue);
      expect(health.mockReader, isTrue);
      expect(health.isCompatible, isTrue);
      expect(health.busy, isFalse);
    });

    test('capture returns a template and image', () async {
      final events = <BridgeEvent>[];
      final result = await bridge().run(
        const SessionRequest.capture(includeImage: true, purpose: 'test'),
        onEvent: events.add,
      );
      expect(events.first, isA<SessionReady>());
      expect(events[1], isA<PlaceFinger>());
      result as FingerCaptured;
      expect(result.template, isNotEmpty);
      expect(base64Decode(result.imageBmp!).take(2), [0x42, 0x4D]);
      expect(result.readerSerial, 'MOCK-0001');
    });

    test('verify picks the admin whose finger matches', () async {
      final result =
          await bridge().run(
                SessionRequest.verify([
                  FingerprintCandidate(id: 'mona', template: templateOf('B')),
                  FingerprintCandidate(id: 'omar', template: templateOf('A')),
                ]),
              )
              as FingerVerified;
      expect(result.matched, isTrue);
      expect(result.candidateId, 'omar');
    });

    test('verify reports no match for a stranger', () async {
      final result =
          await bridge().run(
                SessionRequest.verify([
                  FingerprintCandidate(id: 'mona', template: templateOf('B')),
                ]),
              )
              as FingerVerified;
      expect(result.matched, isFalse);
      expect(result.candidateId, isNull);
    });

    test('enroll takes three presses and merges them', () async {
      final events = <BridgeEvent>[];
      final result = await bridge().run(
        const SessionRequest.enroll(),
        onEvent: events.add,
      );
      expect(result, isA<FingerEnrolled>());
      expect(events.whereType<PlaceFinger>().map((e) => e.step), [1, 2, 3]);
      expect(events.whereType<LiftFinger>(), hasLength(2));
    });

    test('sessions open and close many times in a row', () async {
      for (var i = 0; i < 5; i++) {
        expect(
          await bridge().run(const SessionRequest.capture()),
          isA<FingerCaptured>(),
        );
      }
      expect((await bridge().health()).busy, isFalse);
    });

    test('a second session is refused while one runs', () async {
      final first = await bridge().open(const SessionRequest.capture());
      await expectLater(
        bridge().open(const SessionRequest.capture()),
        throwsA(
          isA<BridgeException>().having(
            (e) => e.code,
            'code',
            BridgeErrorCode.busy,
          ),
        ),
      );
      await first.close();
    });

    test('a session nobody connects to expires', () async {
      final response = await Dio().post<Map<String, dynamic>>(
        '${agentUrl()}/v1/sessions',
        data: {'mode': 'capture'},
      );
      expect(response.statusCode, 201);
      expect((await bridge().health()).busy, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect((await bridge().health()).busy, isFalse);
    });

    test('a socket with the wrong token is refused', () async {
      final ticket = (await Dio().post<Map<String, dynamic>>(
        '${agentUrl()}/v1/sessions',
        data: {'mode': 'capture'},
      )).data!;
      final url = Uri.parse(
        ticket['socketUrl'] as String,
      ).replace(queryParameters: {'token': 'guess'});
      final socket = IOWebSocketChannel.connect(url);
      await expectLater(socket.ready, throwsA(anything));
    });

    test('unknown sites are blocked', () async {
      await expectLater(
        bridge(origin: 'https://evil.example').health(),
        throwsA(
          isA<BridgeException>().having(
            (e) => e.code,
            'code',
            BridgeErrorCode.forbidden,
          ),
        ),
      );
      final socketUrl = agentUrl().replace(
        scheme: 'ws',
        path: '/v1/sessions/x/socket',
      );
      final socket = IOWebSocketChannel.connect(
        socketUrl,
        headers: {'origin': 'https://evil.example'},
      );
      await expectLater(socket.ready, throwsA(anything));
    });

    test('bad requests get a clear error', () async {
      await expectLater(
        bridge().open(const SessionRequest(mode: SessionMode.verify)),
        throwsA(
          isA<BridgeException>().having(
            (e) => e.code,
            'code',
            BridgeErrorCode.invalidRequest,
          ),
        ),
      );
    });
  });

  MockFingerprintReader slowReader() =>
      MockFingerprintReader(pressDelay: const Duration(seconds: 10));

  test('cancel ends the session', () async {
    await startAgent(withReader: slowReader());

    final connection = await bridge().open(const SessionRequest.capture());
    final events = <BridgeEvent>[];
    final done = connection.events.forEach(events.add);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    connection.cancel();
    await done.timeout(const Duration(seconds: 2));

    expect(
      events.last,
      isA<SessionFailed>().having(
        (e) => e.code,
        'code',
        BridgeErrorCode.cancelled,
      ),
    );
    expect((await bridge().health()).busy, isFalse);
  });

  test('closing the page frees the reader', () async {
    await startAgent(withReader: slowReader());

    final connection = await bridge().open(const SessionRequest.capture());
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await connection.close();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect((await bridge().health()).busy, isFalse);
  });

  test('no reader: sessions are refused with readerNotConnected', () async {
    await startAgent(withReader: MissingReader());
    expect((await bridge().health()).readerConnected, isFalse);
    await expectLater(
      bridge().open(const SessionRequest.capture()),
      throwsA(
        isA<BridgeException>().having(
          (e) => e.code,
          'code',
          BridgeErrorCode.readerNotConnected,
        ),
      ),
    );
  });

  test('agent not running: agentUnavailable', () async {
    await startAgent();
    final port = server.port;
    await server.stop();
    final offline = HttpFingerprintBridge(
      agentUrl: Uri.parse('http://127.0.0.1:$port'),
    );
    await expectLater(
      offline.health(),
      throwsA(
        isA<BridgeException>().having(
          (e) => e.code,
          'code',
          BridgeErrorCode.agentUnavailable,
        ),
      ),
    );
  });
}
