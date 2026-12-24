import 'package:flutter/material.dart';

import '../domain/domain.dart';
import '../theme.dart';

/// Phones and narrow windows get the stacked layout.
bool isPhone(BuildContext context) => MediaQuery.sizeOf(context).width < 700;

/// Status chip used in lists.
class StatusChip extends StatelessWidget {
  const StatusChip(this.record, {super.key});
  final CaseRecord record;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (record.status) {
      CaseStatus.check => (C.amberChip, C.amberInk),
      CaseStatus.complete => (C.greenSoft, C.greenInk),
      CaseStatus.followup => (C.blueSoft, C.blueDark),
      _ => (C.muted, C.ink3),
    };
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(15)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (record.status == CaseStatus.check) ...[
          Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFD97706), shape: BoxShape.circle)),
          const SizedBox(width: 6),
        ],
        Text(record.statusLabel, style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

/// "11 Nov 2026" from "2026-11-11".
String fmtDate(Object? iso) {
  final d = DateTime.tryParse(iso?.toString() ?? '');
  if (d == null) return iso?.toString() ?? '';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day.toString().padLeft(2, '0')} ${m[d.month - 1]} ${d.year}';
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

void toast(BuildContext context, String msg, {String? action, VoidCallback? onAction}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(msg),
      action: action == null ? null : SnackBarAction(label: action, onPressed: onAction ?? () {}),
    ));
}

Future<bool> confirm(BuildContext context, String title, String body, String yes, {bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      content: SizedBox(width: 440, child: Text(body, style: const TextStyle(fontSize: 15, height: 1.45))),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: C.red) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(yes),
        ),
      ],
    ),
  );
  return r == true;
}

/// One choice in an [showOptionSheet].
class SheetOption<T> {
  final T value;
  final IconData icon;
  final String title;
  final String? note;
  final bool primary;
  const SheetOption(this.value, this.icon, this.title, {this.note, this.primary = false});
}

/// Bottom sheet with full-width choices: the modern pattern for "what next?" decisions
/// (big targets near the thumb, one clear primary action, never a stack of cramped dialog buttons).
Future<T?> showOptionSheet<T>(
  BuildContext context, {
  required String title,
  String? message,
  required List<SheetOption<T>> options,
  String cancel = 'Cancel',
  Widget? footer,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: C.surface,
    constraints: const BoxConstraints(maxWidth: 560),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(message, style: const TextStyle(fontSize: 15, color: C.ink2, height: 1.45)),
          ],
          const SizedBox(height: 20),
          for (final o in options) ...[
            Material(
              color: o.primary ? C.blue : C.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: o.primary ? BorderSide.none : const BorderSide(color: C.borderStrong),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.pop(c, o.value),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 68),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  child: Row(children: [
                    Icon(o.icon, color: o.primary ? Colors.white : C.blue, size: 26),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(o.title,
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w700, color: o.primary ? Colors.white : C.ink)),
                        if (o.note != null) ...[
                          const SizedBox(height: 2),
                          Text(o.note!,
                              style: TextStyle(fontSize: 13, color: o.primary ? const Color(0xFFDCE6FF) : C.ink3)),
                        ],
                      ]),
                    ),
                    Icon(Icons.chevron_right, color: o.primary ? Colors.white : C.ink4),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextButton(onPressed: () => Navigator.pop(c), child: Text(cancel)),
          if (footer != null) footer,
        ]),
      ),
    ),
  );
}
