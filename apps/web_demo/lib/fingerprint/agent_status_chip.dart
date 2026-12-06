import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:zk_bridge/client.dart';

class AgentStatusChip extends StatelessWidget {
  const AgentStatusChip({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AgentStatusCubit, AgentStatus>(
      builder: (context, status) {
        final (icon, color, label) = switch (status.availability) {
          AgentAvailability.checking => (
            Icons.sync,
            Colors.grey,
            'Checking reader…',
          ),
          AgentAvailability.offline => (
            Icons.link_off,
            Colors.red,
            'Agent not running',
          ),
          AgentAvailability.notReady => (
            Icons.usb_off,
            Colors.orange,
            'No reader',
          ),
          AgentAvailability.ready => (
            Icons.fingerprint,
            Colors.green,
            status.health!.mockReader ? 'Reader ready (MOCK)' : 'Reader ready',
          ),
        };
        return Tooltip(
          message: status.message ?? status.health?.readerModel ?? '',
          child: ActionChip(
            avatar: Icon(icon, color: color, size: 18),
            label: Text(label),
            onPressed: context.read<AgentStatusCubit>().refresh,
          ),
        );
      },
    );
  }
}
