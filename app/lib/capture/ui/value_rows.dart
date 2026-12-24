// Rows of the checking screens: the value's name and where it was read at the left, the value and its status at the
// right. Red needs a look and its word says why; amber is read and still to check; green is confirmed.

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../widgets/kit.dart';
import '../reading/read_result.dart';
import 'kit/capture_tokens.dart';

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
