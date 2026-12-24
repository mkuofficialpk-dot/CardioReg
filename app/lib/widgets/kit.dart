// Building blocks of every redesigned screen, in the look of the reader module (design version 4): one white surface
// per list, round buttons in three levels (filled = the main action, soft blue = the others, text = the rest), and a
// status that is always a dot and a word.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

class KitTheme extends StatelessWidget {
  const KitTheme({super.key, required this.child});
  final Widget child;

  static ThemeData of(ThemeData app) {
    final text = app.textTheme.labelLarge!.copyWith(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 0);
    const round = StadiumBorder();
    return app.copyWith(
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: C.blue,
          foregroundColor: Colors.white,
          disabledBackgroundColor: C.track,
          disabledForegroundColor: C.ink4,
          minimumSize: const Size(64, 54),
          shape: round,
          textStyle: text,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: C.blue, minimumSize: const Size(64, 48), shape: round, textStyle: text.copyWith(fontSize: 15)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: C.ink,
          backgroundColor: C.surface,
          minimumSize: const Size(64, 52),
          side: const BorderSide(color: C.borderStrong),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: text.copyWith(fontWeight: FontWeight.w400),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: C.ink)),
      dialogTheme: DialogThemeData(
        backgroundColor: C.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titleTextStyle: app.textTheme.titleLarge!.copyWith(fontSize: 19, fontWeight: FontWeight.w700, color: C.ink),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: C.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: app.textTheme.bodyLarge!.copyWith(fontSize: 15.5, color: C.ink),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: C.surface,
        dragHandleColor: C.borderStrong,
        dragHandleSize: Size(42, 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.blue : C.borderStrong),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        // An icon with nothing in it keeps the knob the same size when it is off.
        thumbIcon: const WidgetStatePropertyAll(Icon(null)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: C.blue, linearTrackColor: C.track, circularTrackColor: Color(0xFFC7D7FE)),
      // The app's message bar has a fixed width; here it needs its own place.
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: C.nav,
        contentTextStyle: app.textTheme.bodyMedium!.copyWith(color: Colors.white, fontSize: 15),
        actionTextColor: const Color(0xFF93B4FF),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(data: of(Theme.of(context)), child: child);
}

/// Opens a bottom sheet in this look. Content that has its own fixed main action returns a [KitSheetBody] and passes
/// [plain] false.
Future<T?> kitSheet<T>(BuildContext context, {required WidgetBuilder builder, bool plain = true, double maxWidth = 640}) {
  final theme = KitTheme.of(Theme.of(context));
  return showModalBottomSheet<T>(
    context: context,
    // Over the whole screen, also when opened from one side of the tablet.
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    backgroundColor: C.surface,
    shape: theme.bottomSheetTheme.shape,
    constraints: BoxConstraints(maxWidth: maxWidth),
    builder: (_) => Theme(
      data: theme,
      child: Builder(builder: (c) => plain ? KitSheetBody(child: builder(c)) : builder(c)),
    ),
  );
}

/// What stands in a sheet: it scrolls when it is taller than the screen and keeps clear of the keyboard, and [footer]
/// (the main action) stays in sight below it.
class KitSheetBody extends StatelessWidget {
  const KitSheetBody({super.key, required this.child, this.footer});
  final Widget child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Flexible(child: SingleChildScrollView(padding: EdgeInsets.fromLTRB(20, 0, 20, footer == null ? 20 : 12), child: child)),
            if (footer != null) Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 14), child: footer),
          ]),
        ),
      );
}

class KitSheetTitle extends StatelessWidget {
  const KitSheetTitle(this.text, {super.key, this.more});
  final String text;
  final String? more;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Semantics(
          header: true,
          child: Text.rich(
            TextSpan(text: text, children: [
              if (more != null) TextSpan(text: '   $more', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: C.ink4)),
            ]),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.ink, height: 1.25),
          ),
        ),
      );
}

/// The secondary button: same shape, soft blue. [small] sits in a row, [slim] stands beside others at the bottom.
class SoftButton extends StatelessWidget {
  const SoftButton({super.key, required this.label, required this.onPressed, this.icon, this.small = false, this.slim = false, this.ink = C.tonalInk});
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool small, slim;

  /// Red for deleting.
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      backgroundColor: C.tonal,
      foregroundColor: ink,
      // Small ones look small but still take a 48 dp tap.
      minimumSize: Size(64, small ? 40 : (slim ? 48 : 54)),
      tapTargetSize: MaterialTapTargetSize.padded,
      padding: EdgeInsets.symmetric(horizontal: small ? 18 : (slim ? 8 : 22)),
      iconSize: 20,
      textStyle: small || slim ? Theme.of(context).filledButtonTheme.style?.textStyle?.resolve({})?.copyWith(fontSize: 15) : null,
    );
    return icon == null
        ? FilledButton(style: style, onPressed: onPressed, child: Text(label))
        : FilledButton.icon(
            style: style,
            onPressed: onPressed,
            icon: Icon(icon),
            label: slim ? FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)) : Text(label),
          );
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
  const KitSegments({super.key, required this.label, required this.choices, required this.value, required this.onChanged, this.dark = false});
  final String label;
  final Map<T, String> choices;
  final T value;
  final ValueChanged<T> onChanged;

  /// On the dark page viewer.
  final bool dark;

  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        container: true,
        explicitChildNodes: true,
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: dark ? const Color(0x14FFFFFF) : C.track, borderRadius: BorderRadius.circular(14)),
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
                    borderRadius: BorderRadius.circular(11),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(11),
                      onTap: () => onChanged(v),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(text,
                                style: TextStyle(
                                    fontSize: 14.5, fontWeight: v == value ? FontWeight.w600 : FontWeight.w400, color: v == value ? C.ink : (dark ? C.navInk : C.ink3))),
                          ),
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

/// Boxes to fill side by side, as many in a row as fit.
class KitFieldGrid extends StatelessWidget {
  const KitFieldGrid({super.key, required this.children, this.minWidth = 96});
  final List<Widget> children;
  final double minWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const gap = 10.0;
        final least = minWidth * MediaQuery.textScalerOf(context).scale(16) / 16;
        final n = ((box.maxWidth + gap) / (least + gap)).floor().clamp(1, 4);
        final w = (box.maxWidth - gap * (n - 1)) / n;
        return Wrap(spacing: gap, runSpacing: 14, children: [for (final c in children) SizedBox(width: w, child: c)]);
      });
}

/// A box to type in, with its name above it and a small line under it.
class KitField extends StatelessWidget {
  const KitField({
    super.key,
    required this.label,
    required this.controller,
    this.under,
    this.problem = false,
    this.keyboard,
    this.formatters,
    this.capitals = TextCapitalization.none,
    this.onChanged,
    this.minLines = 1,
    this.maxLines = 1,
  });
  final String label;
  final TextEditingController controller;

  /// "was 176"; red when [problem].
  final String? under;
  final bool problem;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final TextCapitalization capitals;
  final ValueChanged<String>? onChanged;
  final int minLines, maxLines;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder line(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c, width: w));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ExcludeSemantics(child: Text(label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.ink3))),
      const SizedBox(height: 6),
      Semantics(
        label: label,
        child: TextField(
          controller: controller,
          keyboardType: keyboard,
          inputFormatters: formatters,
          textCapitalization: capitals,
          onChanged: onChanged,
          minLines: minLines,
          maxLines: maxLines,
          style: const TextStyle(fontSize: 16.5, color: C.ink, fontFeatures: tabular),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            enabledBorder: line(problem ? C.red : C.borderStrong, problem ? 1.5 : 1),
            focusedBorder: line(C.blue, 2),
          ),
        ),
      ),
      if (under != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(3, 4, 0, 0),
          child: Text(under!, style: TextStyle(fontSize: 12.5, color: problem ? C.red : C.ink4)),
        ),
    ]);
  }
}

/// Round choices; the chosen one is dark.
class KitChoices<T> extends StatelessWidget {
  const KitChoices({super.key, required this.choices, required this.value, required this.onChanged});
  final Map<T, String> choices;
  final T? value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 8, runSpacing: 8, children: [for (final e in choices.entries) KitPill(e.value, on: e.key == value, onTap: () => onChanged(e.key))]);
}

class KitPill extends StatelessWidget {
  const KitPill(this.text, {super.key, required this.on, required this.onTap});
  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? C.ink : C.surface,
          shape: StadiumBorder(side: BorderSide(color: on ? C.ink : C.borderStrong)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 8),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(text,
                      style: TextStyle(fontSize: 14.5, fontWeight: on ? FontWeight.w600 : FontWeight.w400, color: on ? Colors.white : C.ink2)),
                ),
              ),
            ),
          ),
        ),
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
