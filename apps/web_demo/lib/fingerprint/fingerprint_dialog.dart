import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:zk_bridge/client.dart';

/// Runs one fingerprint session in a dialog and returns its result, or null
/// when the user gives up. Each call opens and closes its own session.
///
/// A verify with no match stays open with a "Try again" button instead of
/// returning, so callers only ever see a matched [FingerVerified].
class FingerprintDialog extends StatelessWidget {
  const FingerprintDialog._({required this.request, required this.title});

  final SessionRequest request;
  final String title;

  static Future<SessionResult?> show(
    BuildContext context, {
    required SessionRequest request,
    required String title,
  }) {
    final bridge = context.read<FingerprintBridge>();
    return showDialog<SessionResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BlocProvider(
        create: (_) =>
            FingerprintSessionBloc(bridge)
              ..add(FingerprintSessionStarted(request)),
        child: FingerprintDialog._(request: request, title: title),
      ),
    );
  }

  static bool _accepted(SessionResult result) =>
      result is! FingerVerified || result.matched;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<FingerprintSessionBloc, FingerprintSessionState>(
      listener: (context, state) {
        switch (state) {
          case FingerprintSessionSucceeded(:final result)
              when _accepted(result):
            Navigator.of(context).pop(result);
          case FingerprintSessionFailed(code: BridgeErrorCode.cancelled):
            Navigator.of(context).pop();
          default:
            break;
        }
      },
      builder: (context, state) {
        final bloc = context.read<FingerprintSessionBloc>();
        final retry = TextButton(
          onPressed: () => bloc.add(FingerprintSessionStarted(request)),
          child: const Text('Try again'),
        );
        final close = TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        );

        return AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 340,
            child: switch (state) {
              FingerprintSessionIdle() ||
              FingerprintSessionConnecting() => const _Status(
                busy: true,
                text: 'Connecting to the fingerprint reader…',
              ),
              FingerprintSessionWaiting() => _WaitingView(state),
              FingerprintSessionSucceeded() => const _Status(
                icon: Icons.gpp_bad_outlined,
                color: Colors.red,
                text: 'Fingerprint not recognised.',
              ),
              FingerprintSessionFailed(:final code, :final message) => _Status(
                icon: Icons.error_outline,
                color: Colors.red,
                text: friendlyError(code, message),
              ),
            },
          ),
          actions: state.isBusy
              ? [
                  TextButton(
                    onPressed: () =>
                        bloc.add(const FingerprintSessionCancelled()),
                    child: const Text('Cancel'),
                  ),
                ]
              : [close, retry],
        );
      },
    );
  }
}

String friendlyError(BridgeErrorCode code, String message) => switch (code) {
  BridgeErrorCode.agentUnavailable =>
    'The ZK Fingerprint Agent is not running on this computer. '
        'Start it from the Start menu, then try again.',
  BridgeErrorCode.readerNotConnected =>
    'No fingerprint reader is plugged in. Connect it and try again.',
  BridgeErrorCode.busy =>
    'The reader is being used by another window. Finish there first.',
  BridgeErrorCode.timeout => 'No finger was detected. Try again.',
  _ => message,
};

class _WaitingView extends StatelessWidget {
  const _WaitingView(this.state);

  final FingerprintSessionWaiting state;

  @override
  Widget build(BuildContext context) {
    final multiStep = state.total > 1;
    final text = state.liftFinger
        ? 'Lift your finger'
        : multiStep
        ? 'Place the same finger on the reader (${state.step} of ${state.total})'
        : 'Place your finger on the reader';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Status(
          icon: state.liftFinger ? Icons.back_hand_outlined : Icons.fingerprint,
          color: Theme.of(context).colorScheme.primary,
          text: text,
        ),
        if (state.hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              state.hint!,
              style: const TextStyle(color: Colors.orange),
            ),
          ),
        if (multiStep)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: LinearProgressIndicator(
              value: (state.step - (state.liftFinger ? 0 : 1)) / state.total,
            ),
          ),
      ],
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({required this.text, this.icon, this.color, this.busy = false});

  final String text;
  final IconData? icon;
  final Color? color;
  final bool busy;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        height: 72,
        child: Center(
          child: busy
              ? const CircularProgressIndicator()
              : Icon(icon, size: 64, color: color),
        ),
      ),
      const SizedBox(height: 12),
      Text(text, textAlign: TextAlign.center),
    ],
  );
}
