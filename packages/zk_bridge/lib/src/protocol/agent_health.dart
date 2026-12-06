import 'constants.dart';

/// What `GET /v1/health` returns.
class AgentHealth {
  const AgentHealth({
    required this.protocolVersion,
    required this.agentVersion,
    required this.readerConnected,
    required this.busy,
    this.readerModel,
    this.readerSerial,
    this.mockReader = false,
  });

  factory AgentHealth.fromJson(Map<String, Object?> json) => AgentHealth(
        protocolVersion: json['protocolVersion'] as int,
        agentVersion: json['agentVersion'] as String,
        readerConnected: json['readerConnected'] as bool,
        busy: json['busy'] as bool,
        readerModel: json['readerModel'] as String?,
        readerSerial: json['readerSerial'] as String?,
        mockReader: json['mockReader'] as bool? ?? false,
      );

  final int protocolVersion;
  final String agentVersion;
  final bool readerConnected;

  /// A session is running right now.
  final bool busy;

  final String? readerModel;
  final String? readerSerial;

  /// The agent was started with `--mock`: scans are fake. Never trust them.
  final bool mockReader;

  bool get isCompatible => protocolVersion == bridgeProtocolVersion;

  Map<String, Object?> toJson() => {
        'protocolVersion': protocolVersion,
        'agentVersion': agentVersion,
        'readerConnected': readerConnected,
        'busy': busy,
        if (readerModel != null) 'readerModel': readerModel,
        if (readerSerial != null) 'readerSerial': readerSerial,
        if (mockReader) 'mockReader': true,
      };
}
