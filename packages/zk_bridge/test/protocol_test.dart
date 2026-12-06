import 'dart:convert';

import 'package:test/test.dart';
import 'package:zk_bridge/protocol.dart';

BridgeEvent roundTrip(BridgeEvent event) =>
    BridgeEvent.fromJson(jsonDecode(jsonEncode(event.toJson())));

void main() {
  group('BridgeEvent', () {
    test('survives a JSON round trip', () {
      final verified = roundTrip(const FingerVerified(
          matched: true,
          score: 87,
          candidateId: 'admin-7',
          readerSerial: 'SN1'));
      expect(verified, isA<FingerVerified>());
      verified as FingerVerified;
      expect(verified.matched, isTrue);
      expect(verified.candidateId, 'admin-7');
      expect(verified.score, 87);
      expect(verified.readerSerial, 'SN1');

      final place =
          roundTrip(const PlaceFinger(step: 2, total: 3, hint: 'Same finger'));
      expect((place as PlaceFinger).hint, 'Same finger');

      final failed =
          roundTrip(const SessionFailed(BridgeErrorCode.busy, 'In use'));
      expect((failed as SessionFailed).code, BridgeErrorCode.busy);
    });

    test('only results and failures are final', () {
      expect(const PlaceFinger(step: 1, total: 1).isFinal, isFalse);
      expect(const FingerEnrolled(template: 'x').isFinal, isTrue);
      expect(const SessionFailed(BridgeErrorCode.timeout, '').isFinal, isTrue);
    });

    test('unknown error codes fall back to internal', () {
      final event =
          BridgeEvent.fromJson({'type': 'failed', 'code': 'newThing'});
      expect((event as SessionFailed).code, BridgeErrorCode.internal);
    });
  });

  group('SessionRequest', () {
    test('round trips', () {
      final request = SessionRequest.fromJson(const SessionRequest.verify(
        [FingerprintCandidate(id: '1', template: 'AAA=')],
        purpose: 'Refund',
      ).toJson());
      expect(request.mode, SessionMode.verify);
      expect(request.candidates.single.id, '1');
      expect(request.purpose, 'Refund');
    });

    test('rejects a verify without candidates', () {
      expect(
        () => SessionRequest.fromJson({'mode': 'verify'}),
        throwsA(isA<BridgeException>()
            .having((e) => e.code, 'code', BridgeErrorCode.invalidRequest)),
      );
    });

    test('rejects garbage', () {
      expect(() => SessionRequest.fromJson({'mode': 'dance'}),
          throwsA(isA<BridgeException>()));
      expect(
          () => SessionRequest.fromJson(
              {'mode': 'capture', 'timeoutSeconds': 999}),
          throwsA(isA<BridgeException>()));
    });
  });
}
