import 'package:flutter/material.dart';

import '../../app/start_up.dart';
import '../../data/store.dart' show DatabaseKeyMissing;
import '../../theme.dart';
import '../../widgets/kit.dart';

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
    final ok = await kitConfirm(
      context,
      title: 'Start again from a backup?',
      text: 'CardioReg opens empty, and you can bring your records back from a backup file with its password. '
          'The records on this device can’t be opened now; their file is kept, not deleted.',
      yes: 'Start again',
    );
    if (ok && mounted) await _run(widget.empty);
  }

  @override
  Widget build(BuildContext context) {
    final keyGone = widget.problem is DatabaseKeyMissing;
    return KitTheme(
      child: Scaffold(
        backgroundColor: C.bg,
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
                      const Icon(Icons.error_outline, size: 56, color: C.red),
                      Semantics(
                        header: true,
                        child: const Text('CardioReg could not open its records',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.4, height: 1.25)),
                      ),
                      Text(
                          keyGone
                              ? 'Your records are still on this device, but Android no longer has the key that opens them. '
                                  'Nothing was changed or deleted.'
                              : 'Your records have not been changed. Try again. If this keeps happening, send this message to the developer:',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 15.5, height: 1.5, color: C.ink3)),
                      SelectableText('${widget.problem}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: C.ink4)),
                    ]),
                  ),
                ),
              ),
            ),
            BottomActions(centered: true, children: [
              FilledButton(onPressed: busy ? null : () => _run(widget.retry), child: Text(busy ? 'Opening…' : 'Try again')),
              if (keyGone) SoftButton(label: 'Start again from a backup', icon: Icons.settings_backup_restore, onPressed: busy ? null : _empty),
            ]),
          ]),
        ),
      ),
    );
  }
}
