enum BridgeErrorCode {
  /// The agent is not running, or the browser refused to reach it.
  /// Raised by the client only; the agent never sends it.
  agentUnavailable,

  /// The agent is running but no reader is plugged in (or the driver is missing).
  readerNotConnected,

  /// Another session is using the reader. There is one reader, so one session.
  busy,

  /// Nobody put a finger on the reader in time, or the page never connected.
  timeout,

  cancelled,

  /// Enrollment presses kept coming from different fingers.
  differentFinger,

  invalidRequest,
  sessionNotFound,

  /// The page's origin is not in the agent's allow list.
  forbidden,

  /// The socket dropped before a final event arrived. Client side only.
  connectionLost,

  readerError,
  internal;

  static BridgeErrorCode parse(Object? name) =>
      values.firstWhere((code) => code.name == name, orElse: () => internal);
}

class BridgeException implements Exception {
  const BridgeException(this.code, this.message);

  factory BridgeException.fromJson(Map<String, Object?> json) =>
      BridgeException(
        BridgeErrorCode.parse(json['code']),
        json['message'] as String? ?? 'Unknown error',
      );

  final BridgeErrorCode code;
  final String message;

  Map<String, Object?> toJson() => {'code': code.name, 'message': message};

  @override
  String toString() => 'BridgeException(${code.name}): $message';
}
