import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'src/config/agent_config.dart';
import 'src/reader/mock_fingerprint_reader.dart';
import 'src/reader/reader_supervisor.dart';
import 'src/reader/zk_fingerprint_reader.dart';
import 'src/server/agent_server.dart';
import 'src/server/session_manager.dart';
import 'src/ui/agent_cubit.dart';
import 'src/ui/agent_page.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  final config = await AgentConfig.load(args);
  final readers = ReaderSupervisor(
    config.mockReader ? MockFingerprintReader.new : ZkFingerprintReader.new,
  );
  final sessions = SessionManager(
    readers: readers,
    matchThreshold: config.matchThreshold,
  );
  final server = AgentServer(
    config: config,
    readers: readers,
    sessions: sessions,
  );

  runApp(
    BlocProvider(
      create: (_) => AgentCubit(
        config: config,
        readers: readers,
        sessions: sessions,
        server: server,
      )..start(),
      child: MaterialApp(
        title: 'ZK Fingerprint Agent',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
        home: const AgentPage(),
      ),
    ),
  );
}
