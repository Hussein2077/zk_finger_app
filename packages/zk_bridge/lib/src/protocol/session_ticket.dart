/// What `POST /v1/sessions` returns.
class SessionTicket {
  const SessionTicket({
    required this.sessionId,
    required this.socketUrl,
    required this.expiresAt,
  });

  factory SessionTicket.fromJson(Map<String, Object?> json) => SessionTicket(
        sessionId: json['sessionId'] as String,
        socketUrl: Uri.parse(json['socketUrl'] as String),
        expiresAt: DateTime.parse(json['expiresAt'] as String),
      );

  final String sessionId;

  /// The WebSocket to connect to. It carries a one-time token, so don't log it.
  final Uri socketUrl;

  /// Connect before this or the agent drops the session.
  final DateTime expiresAt;

  Map<String, Object?> toJson() => {
        'sessionId': sessionId,
        'socketUrl': socketUrl.toString(),
        'expiresAt': expiresAt.toUtc().toIso8601String(),
      };
}
