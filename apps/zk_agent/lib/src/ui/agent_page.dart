import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:zk_bridge/protocol.dart';

import '../reader/reader_supervisor.dart';
import 'agent_cubit.dart';
import 'agent_state.dart';

class AgentPage extends StatelessWidget {
  const AgentPage({super.key});

  @override
  Widget build(BuildContext context) {
    final config = context.read<AgentCubit>().config;
    return Scaffold(
      appBar: AppBar(
        title: const Text('ZK Fingerprint Agent'),
        actions: [
          if (config.mockReader)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Chip(
                avatar: Icon(Icons.science_outlined, size: 18),
                label: Text('MOCK READER: scans are fake'),
              ),
            ),
        ],
      ),
      body: BlocBuilder<AgentCubit, AgentState>(
        builder: (context, state) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _ReaderCard(state.reader)),
                const SizedBox(width: 12),
                Expanded(child: _ServerCard(state, config.allowedOrigins)),
              ],
            ),
            const SizedBox(height: 12),
            _SessionCard(state),
            const SizedBox(height: 24),
            Text(
              'Recent activity',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (state.log.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'Nothing yet. Sessions from the web app show up here.',
                  ),
                ),
              ),
            for (final entry in state.log) _LogTile(entry),
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.lines,
    this.action,
  });

  final IconData icon;
  final Color color;
  final String title;
  final List<String> lines;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleMedium),
                  for (final line in lines)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(line, style: text.bodySmall),
                    ),
                  if (action != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: action,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReaderCard extends StatelessWidget {
  const _ReaderCard(this.status);

  final ReaderStatus status;

  @override
  Widget build(BuildContext context) {
    final info = status.info;
    return switch (status.state) {
      ReaderState.connected => _StatusCard(
        icon: Icons.fingerprint,
        color: Colors.green,
        title: 'Reader connected',
        lines: [
          if (info?.model != null) info!.model!,
          if (info?.serial != null) 'Serial ${info!.serial}',
          if (info != null) 'Image ${info.width} × ${info.height}',
        ],
      ),
      ReaderState.connecting => const _StatusCard(
        icon: Icons.usb,
        color: Colors.orange,
        title: 'Looking for the reader…',
        lines: [],
      ),
      ReaderState.disconnected => _StatusCard(
        icon: Icons.usb_off,
        color: Colors.red,
        title: 'No reader',
        lines: [
          status.error ?? 'Plug in the ZKTeco reader.',
          'Retrying every few seconds.',
        ],
        action: OutlinedButton(
          onPressed: context.read<AgentCubit>().retryReader,
          child: const Text('Retry now'),
        ),
      ),
    };
  }
}

class _ServerCard extends StatelessWidget {
  const _ServerCard(this.state, this.origins);

  final AgentState state;
  final List<String> origins;

  @override
  Widget build(BuildContext context) => switch (state.server) {
    ServerState.starting => const _StatusCard(
      icon: Icons.lan_outlined,
      color: Colors.orange,
      title: 'Starting…',
      lines: [],
    ),
    ServerState.running => _StatusCard(
      icon: Icons.lan,
      color: Colors.green,
      title: 'Listening on ${state.serverMessage}',
      lines: ['Allowed sites: ${origins.join(', ')}'],
    ),
    ServerState.failed => _StatusCard(
      icon: Icons.error_outline,
      color: Colors.red,
      title: 'Server not running',
      lines: [state.serverMessage ?? ''],
    ),
  };
}

class _SessionCard extends StatelessWidget {
  const _SessionCard(this.state);

  final AgentState state;

  @override
  Widget build(BuildContext context) {
    final activity = state.activeSession;
    if (activity == null) {
      return const _StatusCard(
        icon: Icons.hourglass_empty,
        color: Colors.grey,
        title: 'Idle',
        lines: ['Waiting for a web page to open a session.'],
      );
    }
    final request = activity.session.request;
    return _StatusCard(
      icon: Icons.touch_app,
      color: Colors.blue,
      title: activity.message,
      lines: [
        '${request.mode.name.toUpperCase()}${request.purpose == null ? '' : ' · ${request.purpose}'}',
        if (activity.session.origin != null) 'From ${activity.session.origin}',
        if (request.mode == SessionMode.verify)
          '${request.candidates.length} candidate(s)',
      ],
    );
  }
}

class _LogTile extends StatelessWidget {
  const _LogTile(this.entry);

  final LogEntry entry;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (entry.kind) {
      LogKind.success => (Icons.check_circle, Colors.green),
      LogKind.failure => (Icons.cancel, Colors.red),
      LogKind.warning => (Icons.warning_amber, Colors.orange),
    };
    final time = TimeOfDay.fromDateTime(entry.at).format(context);
    return ListTile(
      dense: true,
      leading: Icon(icon, color: color),
      title: Text(entry.title),
      subtitle: entry.detail == null || entry.detail!.isEmpty
          ? null
          : Text(entry.detail!),
      trailing: Text(time),
    );
  }
}
