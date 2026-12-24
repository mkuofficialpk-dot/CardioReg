// Building blocks of every redesigned screen, in the look of the reader module (design version 4): one white surface
// per list, round buttons in three levels (filled = the main action, soft blue = the others, text = the rest), and a
// status that is always a dot and a word.

import 'package:flutter/material.dart';

import '../theme.dart';

class KitTheme extends StatelessWidget {
  const KitTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final app = Theme.of(context);
    final text = app.textTheme.labelLarge!.copyWith(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 0);
    return Theme(
      data: app.copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: C.blue,
            foregroundColor: Colors.white,
            disabledBackgroundColor: C.track,
            disabledForegroundColor: C.ink4,
            minimumSize: const Size(64, 52),
            shape: const StadiumBorder(),
            textStyle: text,
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: C.blue, minimumSize: const Size(64, 48), shape: const StadiumBorder(), textStyle: text),
        ),
        // The app's message bar has a fixed width; here it needs its own place.
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: C.nav,
          contentTextStyle: app.textTheme.bodyMedium!.copyWith(color: Colors.white, fontSize: 15),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: C.ink)),
      ),
      child: child,
    );
  }
}

/// The secondary button: same shape, soft blue.
class SoftButton extends StatelessWidget {
  const SoftButton({super.key, required this.label, required this.onPressed, this.icon, this.small = false});
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      backgroundColor: C.tonal,
      foregroundColor: C.tonalInk,
      minimumSize: Size(64, small ? 48 : 52),
      padding: small ? const EdgeInsets.symmetric(horizontal: 18) : null,
    );
    return icon == null
        ? FilledButton(style: style, onPressed: onPressed, child: Text(label))
        : FilledButton.icon(style: style, onPressed: onPressed, icon: Icon(icon, size: 20), label: Text(label));
  }
}

/// The title of a screen, or of one side of the tablet, with the way back.
class KitBar extends StatelessWidget {
  const KitBar({super.key, required this.title, this.subtitle, this.onBack, this.action});
  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(children: [
            if (onBack != null) IconButton(onPressed: onBack, icon: const Icon(Icons.arrow_back), tooltip: 'Back') else const SizedBox(width: 12),
            const SizedBox(width: 4),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(
                    header: true,
                    child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -.2, height: 1.2))),
                if (subtitle != null) Text(subtitle!, style: const TextStyle(fontSize: 13, color: C.ink4)),
              ]),
            ),
            if (action != null) action!,
          ]),
        ),
      );
}

/// One screen, or one side of the tablet: title, scrolling content, and the main action at the bottom.
class KitPane extends StatelessWidget {
  const KitPane({super.key, required this.title, this.subtitle, this.onBack, this.action, required this.children, this.footer = const [], this.wide = false});
  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final Widget? action;
  final List<Widget> children, footer;

  /// The right side of the tablet: content stays a readable width in the middle.
  final bool wide;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final side = wide ? ((box.maxWidth - 560) / 2).clamp(24.0, 400.0) : 16.0;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          KitBar(title: title, subtitle: subtitle, onBack: onBack, action: action),
          Expanded(child: ListView(padding: EdgeInsets.fromLTRB(side, 4, side, 24), children: children)),
          if (footer.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: footer),
            ),
        ]);
      });
}

class KitHeading extends StatelessWidget {
  const KitHeading(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Semantics(header: true, child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink3))),
      );
}

/// One white surface with rows.
class KitGroup extends StatelessWidget {
  const KitGroup({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Material(
        color: C.surface,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        elevation: .6,
        shadowColor: const Color(0x33101828),
        child: Column(children: [
          for (final (i, c) in children.indexed) ...[if (i > 0) const Divider(height: 1, thickness: 1, color: C.divider), c],
        ]),
      );
}

class KitRow extends StatelessWidget {
  const KitRow({super.key, this.leading, required this.title, this.detail, this.detailWidget, this.value, this.trailing, this.onTap, this.selected = false});
  final Widget? leading, detailWidget, trailing;
  final String title;
  final String? detail, value;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    // With large text a button or a value beside the words would squeeze them, so it goes below.
    final below = MediaQuery.textScalerOf(context).scale(16) > 21;
    final choice = value == null ? null : Text(value!, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.blue));
    final button = trailing is SoftButton ? trailing : null;
    return Semantics(
        button: onTap != null,
        selected: selected ? true : null,
        child: Ink(
          color: selected ? C.tonal : null,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 68),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
                child: Row(children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 14)],
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title,
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: selected ? C.tonalInk : C.ink)),
                      if (detail != null) Text(detail!, style: const TextStyle(fontSize: 13.5, color: C.ink4, height: 1.4)),
                      if (detailWidget != null) detailWidget!,
                      if (below && choice != null) choice,
                      if (below && button != null) Padding(padding: const EdgeInsets.only(top: 8), child: button),
                    ]),
                  ),
                  if (!below && choice != null) ...[const SizedBox(width: 12), choice],
                  if (trailing != null && !(below && button != null)) ...[const SizedBox(width: 8), trailing!],
                ]),
              ),
            ),
          ),
        ),
      );
  }
}

const rowArrow = Icon(Icons.chevron_right, size: 22, color: C.ink4);

/// Two or three choices side by side.
class KitSegments<T> extends StatelessWidget {
  const KitSegments({super.key, required this.label, required this.choices, required this.value, required this.onChanged});
  final String label;
  final Map<T, String> choices;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        container: true,
        explicitChildNodes: true,
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: C.track, borderRadius: BorderRadius.circular(12)),
          // As tall as the tallest: with large letters a label takes two lines.
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final MapEntry(key: v, value: text) in choices.entries)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: v == value,
                  child: Material(
                    color: v == value ? C.surface : Colors.transparent,
                    elevation: v == value ? 1 : 0,
                    shadowColor: const Color(0x55101828),
                    borderRadius: BorderRadius.circular(9),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: () => onChanged(v),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        child: Center(
                          child: Text(text,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 14.5, fontWeight: v == value ? FontWeight.w600 : FontWeight.w400, color: v == value ? C.ink : C.ink3)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
}

/// Plain information: an icon and a line, no box.
class KitNote extends StatelessWidget {
  const KitNote(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: C.ink4),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14, color: C.ink3, height: 1.5))),
        ]),
      );
}

/// Amber box: something to decide or to be careful about.
class KitCaution extends StatelessWidget {
  const KitCaution({super.key, required this.title, required this.text, this.action});
  final String title, text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: const Color(0xFFFFFAEB), border: Border.all(color: const Color(0xFFFEDF89)), borderRadius: BorderRadius.circular(14)),
        child: DefaultTextStyle.merge(
          style: const TextStyle(fontSize: 14.5, height: 1.5, color: Color(0xFF7A2E0E)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(text),
            if (action != null) Padding(padding: const EdgeInsets.only(top: 12), child: action),
          ]),
        ),
      );
}

class KitFieldError extends StatelessWidget {
  const KitFieldError(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.error_outline, size: 20, color: C.red),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 14, color: C.red, height: 1.45))),
          ]),
        ),
      );
}

/// A long list as one white surface, built only as far as it is scrolled.
class KitSliverGroup extends StatelessWidget {
  const KitSliverGroup({super.key, required this.count, required this.row});
  final int count;
  final IndexedWidgetBuilder row;

  @override
  Widget build(BuildContext context) => SliverList.builder(
        itemCount: count,
        itemBuilder: (context, i) {
          const r = Radius.circular(18);
          return Material(
            color: C.surface,
            borderRadius: BorderRadius.vertical(top: i == 0 ? r : Radius.zero, bottom: i == count - 1 ? r : Radius.zero),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [if (i > 0) const Divider(height: 1, thickness: 1, color: C.divider), row(context, i)]),
          );
        },
      );
}

/// A status: always a dot and words, never colour alone.
class KitStatus extends StatelessWidget {
  const KitStatus(this.text, {super.key, required this.color, this.more});
  final String text;
  final Color color;

  /// Said after the status, in quiet grey.
  final String? more;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
                width: 8, height: 8, margin: const EdgeInsets.only(right: 7), decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          ),
          TextSpan(text: text, style: TextStyle(fontWeight: FontWeight.w600, color: color)),
          if (more != null) TextSpan(text: ' · $more', style: const TextStyle(color: C.ink3)),
        ]),
        style: const TextStyle(fontSize: 13.5, height: 1.4),
      );
}
