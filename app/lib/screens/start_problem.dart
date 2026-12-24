import 'package:flutter/material.dart';

import '../app/start_up.dart';
import '../data/store.dart' show DatabaseKeyMissing;
import '../theme.dart';
import '../widgets/common.dart';

/// The records could not be opened. Never loses anything by itself: starting empty is offered only when the
/// records can't be read on this device any more, and keeps the old file.
class StartProblemScreen extends StatefulWidget {
  const StartProblemScreen({super.key, required this.problem, required this.onStarted, this.retry = startUp, this.empty = startEmpty});
  final Object problem;
  final ValueChanged<Started> onStarted;
  final Future<Started> Function() retry, empty;
  @override
  State<StartProblemScreen> createState() => _StartProblemScreenState();
}

class _StartProblemScreenState extends State<StartProblemScreen> {
  bool busy = false;

  Future<void> _run(Future<Started> Function() step) async {
    setState(() => busy = true);
    final s = await step();
    if (!mounted) return;
    setState(() => busy = false);
    widget.onStarted(s);
  }

  Future<void> _empty() async {
    final ok = await confirm(
      context,
      'Start again from a backup?',
      'CardioReg opens empty, and you can bring your records back from a backup file with its password. '
          'The records on this device can’t be opened now; their file is kept, not deleted.',
      'Start again',
    );
    if (ok && mounted) await _run(widget.empty);
  }

  @override
  Widget build(BuildContext context) {
    final keyGone = widget.problem is DatabaseKeyMissing;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Panel(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('CardioReg could not open its data', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  Text(
                      keyGone
                          ? 'Your records are still on this device, but Android no longer has the key that opens them. '
                              'Try again first. If that doesn’t help, start again and bring your records back from your backup.'
                          : 'Your records have not been changed. Try again. If this keeps happening, send this message to the developer:',
                      style: const TextStyle(fontSize: 15, height: 1.45, color: C.ink2)),
                  const SizedBox(height: 12),
                  SelectableText('${widget.problem}', style: const TextStyle(fontSize: 13, color: C.ink3)),
                  const SizedBox(height: 20),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    FilledButton(onPressed: busy ? null : () => _run(widget.retry), child: Text(busy ? 'Opening…' : 'Try again')),
                    if (keyGone)
                      OutlinedButton(onPressed: busy ? null : _empty, child: const Text('Start again from a backup')),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
