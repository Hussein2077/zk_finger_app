import 'bridge_error.dart';

enum SessionMode {
  /// One press. Returns the template so your server can match it.
  capture,

  /// One press, matched on the agent against the templates sent with the
  /// request. Returns which candidate matched.
  verify,

  /// Three presses of the same finger merged into one template. Store that
  /// template; it is what later verify sessions compare against.
  enroll,
}

class FingerprintCandidate {
  const FingerprintCandidate({required this.id, required this.template});

  factory FingerprintCandidate.fromJson(Map<String, Object?> json) =>
      FingerprintCandidate(
        id: json['id'] as String,
        template: json['template'] as String,
      );

  /// Your own id for the template, usually the user id.
  final String id;

  /// Base64 template from an enroll session.
  final String template;

  Map<String, Object?> toJson() => {'id': id, 'template': template};
}

class SessionRequest {
  const SessionRequest({
    required this.mode,
    this.purpose,
    this.timeoutSeconds = defaultTimeoutSeconds,
    this.includeImage = false,
    this.candidates = const [],
  });

  const SessionRequest.capture({
    String? purpose,
    bool includeImage = false,
    int timeoutSeconds = defaultTimeoutSeconds,
  }) : this(
          mode: SessionMode.capture,
          purpose: purpose,
          includeImage: includeImage,
          timeoutSeconds: timeoutSeconds,
        );

  const SessionRequest.verify(
    List<FingerprintCandidate> candidates, {
    String? purpose,
    int timeoutSeconds = defaultTimeoutSeconds,
  }) : this(
          mode: SessionMode.verify,
          candidates: candidates,
          purpose: purpose,
          timeoutSeconds: timeoutSeconds,
        );

  const SessionRequest.enroll({
    String? purpose,
    int timeoutSeconds = defaultTimeoutSeconds,
  }) : this(
          mode: SessionMode.enroll,
          purpose: purpose,
          timeoutSeconds: timeoutSeconds,
        );

  /// Parses and validates a request body.
  /// Throws a [BridgeException] with [BridgeErrorCode.invalidRequest].
  factory SessionRequest.fromJson(Map<String, Object?> json) {
    final SessionRequest request;
    try {
      request = SessionRequest(
        mode: SessionMode.values.byName(json['mode'] as String),
        purpose: json['purpose'] as String?,
        timeoutSeconds:
            (json['timeoutSeconds'] as num?)?.toInt() ?? defaultTimeoutSeconds,
        includeImage: json['includeImage'] as bool? ?? false,
        candidates: [
          for (final item in json['candidates'] as List? ?? const [])
            FingerprintCandidate.fromJson((item as Map).cast()),
        ],
      );
    } catch (e) {
      throw BridgeException(
          BridgeErrorCode.invalidRequest, 'Malformed session request: $e');
    }
    request.validate();
    return request;
  }

  static const defaultTimeoutSeconds = 30;
  static const maxCandidates = 200;

  final SessionMode mode;

  /// Shown on the agent screen and in its log, e.g. "Approve refund #1042".
  final String? purpose;

  /// How long the reader waits for each press.
  final int timeoutSeconds;

  /// Capture mode only: also return the scan as a Base64 BMP.
  final bool includeImage;

  /// Verify mode only.
  final List<FingerprintCandidate> candidates;

  void validate() {
    String? problem;
    if (timeoutSeconds < 5 || timeoutSeconds > 120) {
      problem = 'timeoutSeconds must be between 5 and 120';
    } else if (mode == SessionMode.verify && candidates.isEmpty) {
      problem = 'A verify session needs at least one candidate';
    } else if (candidates.length > maxCandidates) {
      problem = 'At most $maxCandidates candidates per session';
    }
    if (problem != null) {
      throw BridgeException(BridgeErrorCode.invalidRequest, problem);
    }
  }

  Map<String, Object?> toJson() => {
        'mode': mode.name,
        if (purpose != null) 'purpose': purpose,
        'timeoutSeconds': timeoutSeconds,
        if (includeImage) 'includeImage': true,
        if (candidates.isNotEmpty)
          'candidates': [for (final c in candidates) c.toJson()],
      };
}
