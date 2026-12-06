import 'dart:convert';
import 'dart:io';

import 'package:zk_bridge/protocol.dart';

/// Settings for one installation. Read from `zk_agent.json` next to the exe,
/// then command-line flags on top:
///
///     zk_agent.exe --mock --port=9000
class AgentConfig {
  const AgentConfig({
    this.port = defaultAgentPort,
    this.allowedOrigins = defaultOrigins,
    this.matchThreshold = 50,
    this.mockReader = false,
    this.source,
    this.warning,
  });

  /// Local development only. Production web origins go in zk_agent.json.
  static const defaultOrigins = ['http://localhost:*', 'http://127.0.0.1:*'];

  final int port;

  /// Web origins allowed to open sessions. `http://localhost:*` matches any port.
  final List<String> allowedOrigins;

  /// Lowest match score that counts as the same finger. The SDK demo accepts
  /// anything above 0; for admin approval we want to be stricter. Tune it
  /// with your own readers and fingers.
  final int matchThreshold;

  /// Fake reader for development. Never ship with this on.
  final bool mockReader;

  /// The config file that was read, for the UI.
  final String? source;

  /// Set when the config file could not be read and defaults were used.
  final String? warning;

  static Future<AgentConfig> load(List<String> args) async {
    final file = File.fromUri(
      File(Platform.resolvedExecutable).parent.uri.resolve('zk_agent.json'),
    );

    var json = const <String, Object?>{};
    String? warning;
    if (await file.exists()) {
      try {
        json = (jsonDecode(await file.readAsString()) as Map).cast();
      } catch (e) {
        warning = 'Ignored ${file.path}: $e';
      }
    }

    int? portArg;
    for (final arg in args) {
      if (arg.startsWith('--port=')) portArg = int.tryParse(arg.substring(7));
    }

    return AgentConfig(
      port: portArg ?? (json['port'] as int?) ?? defaultAgentPort,
      allowedOrigins: [
        ...defaultOrigins,
        ...?(json['allowedOrigins'] as List?)?.cast<String>(),
      ],
      matchThreshold: (json['matchThreshold'] as int?) ?? 50,
      mockReader: args.contains('--mock') || json['mockReader'] == true,
      source: json.isEmpty ? null : file.path,
      warning: warning,
    );
  }
}
