import 'package:flutter/material.dart';

import '../domain/domain.dart';
import '../theme.dart';
import 'logo.dart';

/// Phones and narrow windows get the stacked layout.
bool isPhone(BuildContext context) => MediaQuery.sizeOf(context).width < 700;

/// Left navigation rail shared by the main screens.
class NavRail extends StatelessWidget {
  const NavRail({super.key, required this.index, required this.onSelect});
  final int index;
  final ValueChanged<int> onSelect;

  static const items = [
    (Icons.people_alt_outlined, 'Patients'),
    (Icons.manage_search, 'Explore'),
    (Icons.calculate_outlined, 'Scores'),
    (Icons.settings_outlined, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 96,
      color: C.nav,
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(children: [
        const Padding(
          padding: EdgeInsets.only(top: 4, bottom: 28),
          child: CardioRegMark(size: 48, colors: LogoColors.dark),
        ),
        for (var i = 0; i < items.length; i++) ...[
          if (i == items.length - 1) const Spacer(),
          _NavItem(icon: items[i].$1, label: items[i].$2, active: i == index, onTap: () => onSelect(i)),
          const SizedBox(height: 6),
        ],
      ]),
    );
  }
}

/// One section in the side menu. The open one is white with the logo's blue line under it.
class _NavItem extends StatelessWidget {
  const _NavItem({required this.icon, required this.label, required this.active, required this.onTap});
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? Colors.white : C.navInk;
    final move = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220);
    return Semantics(
      selected: active,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: SizedBox(
            width: 80,
            height: 72,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 6),
              Text(label,
                  style: TextStyle(
                      fontFamily: brandFont,
                      color: color,
                      fontSize: 13,
                      height: 1.2,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500)),
              const SizedBox(height: 6),
              AnimatedContainer(
                duration: move,
                curve: Curves.easeOutCubic,
                width: active ? 24 : 0,
                height: 4,
                color: LogoColors.dark.line,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// iOS-style segmented control with 48 dp segments. Tapping the selected value again clears it when [clearable].
class Segmented extends StatelessWidget {
  const Segmented({super.key, required this.options, required this.value, required this.onChanged, this.clearable = true, this.expand = false});
  final List<String> options;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool clearable, expand;

  @override
  Widget build(BuildContext context) {
    final children = [
      for (final o in options)
        _seg(o, o == value, () => onChanged(o == value && clearable ? null : o)),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: C.track, borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, children: [
        for (final c in children) expand ? Expanded(child: c) : c,
      ]),
    );
  }

  Widget _seg(String label, bool on, VoidCallback tap) => Semantics(
        selected: on,
        button: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Material(
            color: on ? C.surface : Colors.transparent,
            elevation: on ? 1 : 0,
            shadowColor: const Color(0x33101828),
            borderRadius: BorderRadius.circular(9),
            child: InkWell(
              borderRadius: BorderRadius.circular(9),
              onTap: tap,
              child: Container(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 56),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 15, color: on ? C.ink : C.ink3, fontWeight: on ? FontWeight.w600 : FontWeight.w500)),
              ),
            ),
          ),
        ),
      );
}

/// Pill-shaped choice button.
class Pill extends StatelessWidget {
  const Pill({super.key, required this.label, required this.selected, required this.onTap, this.trailing, this.dark = false});
  final String label;
  final bool selected, dark;
  final VoidCallback onTap;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final bg = selected ? (dark ? C.ink : C.blueSoft) : C.surface;
    final fg = selected ? (dark ? Colors.white : C.blueDark) : C.ink2;
    final bd = selected ? (dark ? C.ink : C.blue) : C.borderStrong;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: bg,
        shape: StadiumBorder(side: BorderSide(color: bd)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(label, style: TextStyle(fontSize: 15, color: fg, fontWeight: selected ? FontWeight.w600 : FontWeight.w500)),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                Text(trailing!, style: TextStyle(fontSize: 13, color: selected ? fg : C.ink4, fontFeatures: tabular)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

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

class Badge2 extends StatelessWidget {
  const Badge2(this.text, {super.key, this.bg = C.autoBg, this.fg = C.autoInk});
  final String text;
  final Color bg, fg;
  @override
  Widget build(BuildContext context) => Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
        child: Text(text, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .3)),
      );
}

/// White rounded panel.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(18)});
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
            color: C.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.border)),
        child: child,
      );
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
