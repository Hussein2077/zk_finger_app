import 'bridge_error.dart';
import 'session_request.dart';

/// Messages the agent pushes over a session socket.
///
/// Order: [SessionReady], then any number of [PlaceFinger] / [LiftFinger],
/// then exactly one final event (a [SessionResult] or [SessionFailed]).
/// The agent closes the socket right after the final event.
sealed class BridgeEvent {
  const BridgeEvent();

  factory BridgeEvent.fromJson(Map<String, Object?> json) {
    final readerSerial = json['readerSerial'] as String?;
    return switch (json['type']) {
      'ready' => SessionReady(
          sessionId: json['sessionId'] as String,
          mode: SessionMode.values.byName(json['mode'] as String),
        ),
      'placeFinger' => PlaceFinger(
          step: json['step'] as int,
          total: json['total'] as int,
          hint: json['hint'] as String?,
        ),
      'liftFinger' => LiftFinger(
          step: json['step'] as int,
          total: json['total'] as int,
        ),
      'captured' => FingerCaptured(
          template: json['template'] as String,
          imageBmp: json['imageBmp'] as String?,
          readerSerial: readerSerial,
        ),
      'verified' => FingerVerified(
          matched: json['matched'] as bool,
          candidateId: json['candidateId'] as String?,
          score: json['score'] as int,
          readerSerial: readerSerial,
        ),
      'enrolled' => FingerEnrolled(
          template: json['template'] as String,
          readerSerial: readerSerial,
        ),
      'failed' => SessionFailed(
          BridgeErrorCode.parse(json['code']),
          json['message'] as String? ?? '',
        ),
      final type => throw FormatException('Unknown bridge event "$type"'),
    };
  }

  bool get isFinal => false;

  Map<String, Object?> toJson();
}

final class SessionReady extends BridgeEvent {
  const SessionReady({required this.sessionId, required this.mode});

  final String sessionId;
  final SessionMode mode;

  @override
  Map<String, Object?> toJson() =>
      {'type': 'ready', 'sessionId': sessionId, 'mode': mode.name};
}

/// The reader is waiting. [step] counts presses (1-based); [total] is 1
/// except during enrollment.
final class PlaceFinger extends BridgeEvent {
  const PlaceFinger({required this.step, required this.total, this.hint});

  final int step;
  final int total;

  /// Set when the previous press was rejected, e.g. a different finger.
  final String? hint;

  @override
  Map<String, Object?> toJson() => {
        'type': 'placeFinger',
        'step': step,
        'total': total,
        if (hint != null) 'hint': hint,
      };
}

final class LiftFinger extends BridgeEvent {
  const LiftFinger({required this.step, required this.total});

  final int step;
  final int total;

  @override
  Map<String, Object?> toJson() =>
      {'type': 'liftFinger', 'step': step, 'total': total};
}

/// A finished session. Which subclass depends on the [SessionMode].
sealed class SessionResult extends BridgeEvent {
  const SessionResult({this.readerSerial});

  /// Serial of the reader that took the scan, for your audit log.
  final String? readerSerial;

  @override
  bool get isFinal => true;
}

final class FingerCaptured extends SessionResult {
  const FingerCaptured({
    required this.template,
    this.imageBmp,
    super.readerSerial,
  });

  /// Base64 ZKFinger template. Differs on every scan, even for the same
  /// finger, so compare with the matcher, never with `==`.
  final String template;

  /// Base64 grayscale BMP, only when the request asked for it.
  final String? imageBmp;

  @override
  Map<String, Object?> toJson() => {
        'type': 'captured',
        'template': template,
        if (imageBmp != null) 'imageBmp': imageBmp,
        if (readerSerial != null) 'readerSerial': readerSerial,
      };
}

final class FingerVerified extends SessionResult {
  const FingerVerified({
    required this.matched,
    required this.score,
    this.candidateId,
    super.readerSerial,
  });

  final bool matched;

  /// The matching candidate's id. Null when nothing matched.
  final String? candidateId;

  /// Best score across all candidates.
  final int score;

  @override
  Map<String, Object?> toJson() => {
        'type': 'verified',
        'matched': matched,
        if (candidateId != null) 'candidateId': candidateId,
        'score': score,
        if (readerSerial != null) 'readerSerial': readerSerial,
      };
}

final class FingerEnrolled extends SessionResult {
  const FingerEnrolled({required this.template, super.readerSerial});

  /// Base64 merged template. Store this one.
  final String template;

  @override
  Map<String, Object?> toJson() => {
        'type': 'enrolled',
        'template': template,
        if (readerSerial != null) 'readerSerial': readerSerial,
      };
}

final class SessionFailed extends BridgeEvent {
  const SessionFailed(this.code, this.message);

  final BridgeErrorCode code;
  final String message;

  @override
  bool get isFinal => true;

  BridgeException toException() => BridgeException(code, message);

  @override
  Map<String, Object?> toJson() =>
      {'type': 'failed', 'code': code.name, 'message': message};
}
