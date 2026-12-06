import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:zk_bridge/client.dart';

import 'admin/admin_approval.dart';
import 'admin/admin_repository.dart';
import 'admin/admins_cubit.dart';
import 'fingerprint/agent_status_chip.dart';
import 'fingerprint/fingerprint_dialog.dart';

class DemoPage extends StatelessWidget {
  const DemoPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fingerprint approval demo'),
        actions: const [AgentStatusChip(), SizedBox(width: 16)],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AdminsSection(),
                  SizedBox(height: 16),
                  _ApprovalSection(),
                  SizedBox(height: 16),
                  _CaptureSection(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: text.titleLarge),
            const SizedBox(height: 4),
            Text(subtitle, style: text.bodyMedium),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }
}

class _AdminsSection extends StatelessWidget {
  const _AdminsSection();

  Future<void> _enroll(BuildContext context, Admin admin) async {
    final admins = context.read<AdminsCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final result = await FingerprintDialog.show(
      context,
      title: 'Enroll ${admin.name}',
      request: SessionRequest.enroll(purpose: 'Enroll ${admin.name}'),
    );
    if (result is! FingerEnrolled) return;
    await admins.saveFingerprint(admin.id, result.template);
    messenger.showSnackBar(SnackBar(content: Text('${admin.name} enrolled.')));
  }

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: '1. Enroll admins',
      subtitle:
          'Each admin presses the same finger three times. The merged '
          'template is what your backend stores.',
      child: BlocBuilder<AdminsCubit, List<Admin>>(
        builder: (context, admins) => Column(
          children: [
            for (final admin in admins)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  admin.hasFingerprint
                      ? Icons.verified_user
                      : Icons.person_outline,
                  color: admin.hasFingerprint ? Colors.green : null,
                ),
                title: Text(admin.name),
                subtitle: Text(
                  admin.hasFingerprint
                      ? 'Fingerprint enrolled'
                      : 'Not enrolled',
                ),
                trailing: OutlinedButton.icon(
                  icon: const Icon(Icons.fingerprint),
                  label: Text(admin.hasFingerprint ? 'Re-enroll' : 'Enroll'),
                  onPressed: () => _enroll(context, admin),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ApprovalSection extends StatefulWidget {
  const _ApprovalSection();

  @override
  State<_ApprovalSection> createState() => _ApprovalSectionState();
}

class _ApprovalSectionState extends State<_ApprovalSection> {
  String? _outcome;

  Future<void> _approveRefund() async {
    final admin = await requestAdminApproval(
      context,
      action: 'Refund invoice #1042',
    );
    setState(
      () => _outcome = admin == null
          ? 'Refund not approved.'
          : 'Refund approved by ${admin.name} at ${TimeOfDay.now().format(context)}.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: '2. Protected action',
      subtitle:
          'A cashier asks for a refund; any enrolled admin approves it '
          'with a finger. One short session opens and closes per approval.',
      child: Row(
        children: [
          FilledButton.icon(
            icon: const Icon(Icons.lock_open),
            label: const Text('Refund invoice #1042'),
            onPressed: _approveRefund,
          ),
          const SizedBox(width: 16),
          if (_outcome != null) Expanded(child: Text(_outcome!)),
        ],
      ),
    );
  }
}

class _CaptureSection extends StatefulWidget {
  const _CaptureSection();

  @override
  State<_CaptureSection> createState() => _CaptureSectionState();
}

class _CaptureSectionState extends State<_CaptureSection> {
  FingerCaptured? _capture;

  Future<void> _scan() async {
    final result = await FingerprintDialog.show(
      context,
      title: 'Capture',
      request: const SessionRequest.capture(
        includeImage: true,
        purpose: 'Raw capture',
      ),
    );
    if (result is FingerCaptured) setState(() => _capture = result);
  }

  @override
  Widget build(BuildContext context) {
    final capture = _capture;
    return _Section(
      title: '3. Raw capture',
      subtitle:
          'One press, template returned as Base64. Use this when your '
          'server does the matching.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.fingerprint),
            label: const Text('Scan a finger'),
            onPressed: _scan,
          ),
          if (capture != null) ...[
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (capture.imageBmp != null)
                  Container(
                    width: 128,
                    height: 144,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.black12),
                    ),
                    child: Image.memory(
                      base64Decode(capture.imageBmp!),
                      fit: BoxFit.contain,
                    ),
                  ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Template (${base64Decode(capture.template).length} bytes)',
                          ),
                          IconButton(
                            tooltip: 'Copy',
                            icon: const Icon(Icons.copy, size: 18),
                            onPressed: () => Clipboard.setData(
                              ClipboardData(text: capture.template),
                            ),
                          ),
                        ],
                      ),
                      SelectableText(
                        capture.template,
                        maxLines: 4,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
