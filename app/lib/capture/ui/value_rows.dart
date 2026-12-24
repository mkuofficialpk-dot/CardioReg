// Rows of the checking screens: the value's name and where it was read at the left, the value and its status at the
// right. Red needs a look and its word says why; amber is read and still to check; green is confirmed.

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../widgets/kit.dart';
import '../reading/read_result.dart';
import 'kit/capture_tokens.dart';
import 'widgets.dart';

/// Why a value is red, in a word or two.
String redWord(List<String> reasons) {
  final r = reasons.join(' ').toLowerCase();
  if (r.contains('total') || r.contains('add up')) return 'Total differs';
  if (r.contains('differ') || r.contains('disagree')) return 'Pages differ';
  if (r.contains('unsure') || r.contains('not sure')) return 'Unsure';
  if (r.contains('range') || r.contains('usual')) return 'Out of range';
  return 'Check';
}

class ValueStatus extends StatelessWidget {
  const ValueStatus({super.key, required this.confirmed, this.red});

  /// The words from [redWord] when the value needs its own look.
  final String? red;
  final bool confirmed;

  ValueStatus.of(ValueEvidence e, {super.key, required this.confirmed}) : red = e.status == Evidence.red ? redWord(e.reasons) : null;

  @override
  Widget build(BuildContext context) => confirmed
      ? const DotWord('Confirmed', CaptureTokens.confirmed)
      : red != null
          ? DotWord(red!, CaptureTokens.problem)
          : const DotWord('To check', CaptureTokens.toCheck);
}

class ValueRow extends StatelessWidget {
  const ValueRow({super.key, required this.title, this.sub, this.value, this.status, this.quote, this.action, this.onTap});
  final String title;
  final String? sub, value;

  /// Longer text, copied as written, in a soft box under the title.
  final String? quote;
  final Widget? status;

  /// A button in place of the value ("Type it").
  final Widget? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final sourceLine = sub == null || sub!.isEmpty
        ? null
        : Text(sub!, style: const TextStyle(fontSize: 13.5, color: C.ink4, height: 1.4));
    final right = action ??
        Column(crossAxisAlignment: CrossAxisAlignment.end, spacing: 4, children: [
          if (value != null)
            Text(value!,
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink, height: 1.25, fontFeatures: tabular)),
          if (status != null) status!,
        ]);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 70),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12, onTap == null || quote != null ? 16 : 10, 12),
          child: LayoutBuilder(
            builder: (context, box) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.center, children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
                    Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink, height: 1.3)),
                    if (sourceLine != null && quote == null) sourceLine,
                  ]),
                ),
                const SizedBox(width: 12),
                ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth * .44), child: right),
                if (onTap != null && quote == null && action == null) ...[const SizedBox(width: 6), rowArrow],
              ]),
              if (quote != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(12)),
                  child: Text(quote!, style: const TextStyle(fontSize: 14.5, color: C.ink, height: 1.45)),
                ),
                if (sourceLine != null) ...[const SizedBox(height: 6), sourceLine],
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// "Look at these first (2)" and the like.
class ValueHeading extends StatelessWidget {
  const ValueHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
        child: Semantics(header: true, child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink3))),
      );
}

/// "Add a graft the reader missed": a text button, quieter than confirming.
class AddMissed extends StatelessWidget {
  const AddMissed(this.text, {super.key, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: TextButton.icon(
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
            onPressed: onTap,
            icon: const Icon(Icons.add, size: 22),
            label: Text(text),
          ),
        ),
      );
}
