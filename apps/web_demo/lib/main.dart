import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:zk_bridge/client.dart';

import 'admin/admin_repository.dart';
import 'admin/admins_cubit.dart';
import 'demo_page.dart';

/// Override at build time if the agent runs on another port:
///   flutter run -d chrome --dart-define=ZK_AGENT_URL=http://127.0.0.1:9000
const agentUrl = String.fromEnvironment(
  'ZK_AGENT_URL',
  defaultValue: 'http://127.0.0.1:8899',
);

/// Set to use a real backend for admins instead of the in-memory demo data.
const apiUrl = String.fromEnvironment('API_URL');

void main() {
  final bridge = HttpFingerprintBridge(agentUrl: Uri.parse(agentUrl));
  final AdminRepository admins = apiUrl.isEmpty
      ? InMemoryAdminRepository()
      : ApiAdminRepository(Dio(BaseOptions(baseUrl: apiUrl)));

  runApp(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<FingerprintBridge>.value(value: bridge),
        RepositoryProvider<AdminRepository>.value(value: admins),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => AgentStatusCubit(bridge)..start()),
          BlocProvider(create: (_) => AdminsCubit(admins)..load()),
        ],
        child: MaterialApp(
          title: 'Fingerprint approval demo',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
          home: const DemoPage(),
        ),
      ),
    ),
  );
}
