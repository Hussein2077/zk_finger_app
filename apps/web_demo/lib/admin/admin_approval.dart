import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:zk_bridge/client.dart';

import '../fingerprint/fingerprint_dialog.dart';
import 'admin_repository.dart';

/// Asks an admin to approve [action] with their fingerprint.
/// Returns the admin who approved, or null if nobody did.
///
/// Call it from anywhere a cashier/user needs a manager's OK:
///
///     final admin = await requestAdminApproval(context, action: 'Refund #1042');
///     if (admin == null) return;
Future<Admin?> requestAdminApproval(
  BuildContext context, {
  required String action,
}) async {
  final repository = context.read<AdminRepository>();
  final messenger = ScaffoldMessenger.of(context);

  final candidates = await repository.fingerprintCandidates();
  if (candidates.isEmpty) {
    messenger.showSnackBar(
      const SnackBar(content: Text('No admin has enrolled a fingerprint yet.')),
    );
    return null;
  }
  if (!context.mounted) return null;

  final result = await FingerprintDialog.show(
    context,
    title: 'Admin approval needed',
    request: SessionRequest.verify(candidates, purpose: action),
  );
  if (result is! FingerVerified || !result.matched) return null;

  final admins = await repository.admins();
  return admins.firstWhere((admin) => admin.id == result.candidateId);
}
