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
  const SoftButton({super.key, required this.label, required this.onPressed, this.icon, this.small = false, this.slim = false, this.side, this.ink = C.tonalInk});
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool small, slim;

  /// Room left and right of the words, when not the usual.
  final double? side;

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
      padding: EdgeInsets.symmetric(horizontal: side ?? (small ? 18 : (slim ? 8 : 22))),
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
  const KitBar({super.key, required this.title, this.subtitle, this.onBack, this.action, this.cross = false});
  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final Widget? action;

  /// A cross in place of the arrow: leaving gives up what was started here.
  final bool cross;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(children: [
            if (onBack != null) IconButton(onPressed: onBack, icon: Icon(cross ? Icons.close : Icons.arrow_back), tooltip: cross ? 'Cancel' : 'Back') else const SizedBox(width: 12),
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

/// A page of its own: opened over the whole screen on a phone, or on the right side of the tablet. The arrow shows only
/// where there is a page to go back to.
class KitPage extends StatelessWidget {
  const KitPage({super.key, required this.title, this.subtitle, required this.children, this.actions = const [], this.hint});
  final String title;
  final String? subtitle, hint;

  /// [actions] stay in sight at the bottom, the main one first.
  final List<Widget> children, actions;

  @override
  Widget build(BuildContext context) => KitTheme(
        child: Scaffold(
          backgroundColor: C.bg,
          body: SafeArea(
            bottom: false,
            child: LayoutBuilder(builder: (context, box) {
              final side = ((box.maxWidth - 800) / 2).clamp(box.maxWidth < 600 ? 16.0 : 28.0, double.infinity);
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: side - 16),
                  child: KitBar(title: title, subtitle: subtitle, onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null),
                ),
                Expanded(
                  child: ListView(
                      padding: EdgeInsets.fromLTRB(side, 4, side, listEnd + (actions.isEmpty ? MediaQuery.paddingOf(context).bottom : 0)),
                      children: children),
                ),
                if (actions.isNotEmpty) BottomActions(centered: box.maxWidth > 900, hint: hint, children: actions),
              ]);
            }),
          ),
        ),
      );
}

/// The search box of a list: round and white, with a cross to clear it.
class KitSearch extends StatelessWidget {
  const KitSearch({super.key, required this.controller, required this.hint, required this.onChanged, this.autofocus = false});
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Material(
        color: C.surface,
        shape: const StadiumBorder(),
        elevation: .6,
        shadowColor: const Color(0x33101828),
        child: TextField(
          controller: controller,
          autofocus: autofocus,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          style: const TextStyle(fontSize: 16),
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.search, color: C.ink3)),
            suffixIcon: ListenableBuilder(
              listenable: controller,
              builder: (_, __) => controller.text.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      onPressed: () {
                        controller.clear();
                        onChanged('');
                      },
                      icon: const Icon(Icons.close),
                      tooltip: 'Clear search'),
            ),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 16),
          ),
        ),
      );
}

/// A line that is turned on or off. [onChanged] null: this person or this device can't change it.
class KitSwitchRow extends StatelessWidget {
  const KitSwitchRow({super.key, this.icon, required this.title, required this.detail, required this.on, required this.onChanged});
  final IconData? icon;
  final String title, detail;
  final bool on;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: KitRow(
          leading: icon == null ? null : Icon(icon, color: C.ink3),
          title: title,
          detail: detail,
          onTap: onChanged == null ? null : () => onChanged!(!on),
          trailing: Switch(value: on, onChanged: onChanged),
        ),
      );
}

/// A few numbers side by side on one white surface: name, number, unit. As many in a row as fit.
class KitStats extends StatelessWidget {
  const KitStats(this.items, {super.key, this.onTap});
  final List<(String, String, String)> items;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: C.surface,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        elevation: .6,
        shadowColor: const Color(0x33101828),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
            child: LayoutBuilder(builder: (context, box) {
              final least = (items.length > 4 ? 100 : 78) * MediaQuery.textScalerOf(context).scale(16) / 16;
              final fit = (box.maxWidth / least).floor().clamp(1, items.length);
              // Rows of the same length: 6, 3 and 3, or 2 and 2 and 2.
              final n = [for (var i = fit; i > 0; i--) if (items.length % i == 0) i].first;
              return Column(children: [
                for (var i = 0; i < items.length; i += n)
                  IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (final (j, (name, value, unit)) in items.sublist(i, i + n).indexed)
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: j == 0 ? null : const BoxDecoration(border: Border(left: BorderSide(color: C.track))),
                            child: MergeSemantics(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 3, children: [
                                FittedBox(fit: BoxFit.scaleDown, child: Text(name, maxLines: 1, style: const TextStyle(fontSize: 12.5, color: C.ink4))),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text.rich(
                                    TextSpan(text: value, children: [
                                      if (unit.isNotEmpty) TextSpan(text: unit == '%' ? '%' : ' $unit', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w400, color: C.ink4)),
                                    ]),
                                    maxLines: 1,
                                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink, fontFeatures: tabular),
                                  ),
                                ),
                              ]),
                            ),
                          ),
                        ),
                    ]),
                  ),
              ]);
            }),
          ),
        ),
      );
}

/// Asks once before a step. True when the person chose [yes].
Future<bool> kitConfirm(BuildContext context,
    {required String title, required String text, required String yes, String no = 'Cancel', bool danger = false}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (c) => KitTheme(
      child: AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        content: SizedBox(width: 400, child: Text(text, style: const TextStyle(fontSize: 15, height: 1.45, color: C.ink3))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(no)),
          FilledButton(
              style: danger ? FilledButton.styleFrom(backgroundColor: C.red) : null, onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ],
      ),
    ),
  );
  return answer == true;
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
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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

/// Amber box: something to decide or to be careful about. Red when going on could harm ([danger]).
class KitCaution extends StatelessWidget {
  const KitCaution({super.key, this.title, required this.text, this.action, this.danger = false, this.beside = false});
  final String? title;
  final String text;
  final Widget? action;
  final bool danger;

  /// The action stands to the right of the words, on a wide screen.
  final bool beside;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: danger ? C.redSoft : const Color(0xFFFFFAEB),
            border: Border.all(color: danger ? const Color(0xFFFDA29B) : const Color(0xFFFEDF89)),
            borderRadius: BorderRadius.circular(14)),
        child: DefaultTextStyle.merge(
          style: TextStyle(fontSize: 14.5, height: 1.5, color: danger ? const Color(0xFF7A271A) : const Color(0xFF7A2E0E)),
          child: Row(spacing: 14, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (title != null) Text(title!, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(text),
                if (action != null && !beside) Padding(padding: const EdgeInsets.only(top: 12), child: action),
              ]),
            ),
            if (action != null && beside) action!,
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
  const KitSliverGroup({super.key, required this.count, required this.row, this.joined = false});
  final int count;

  /// Continues a white heading above it, so the first row has no round corners.
  final bool joined;
  final IndexedWidgetBuilder row;

  @override
  Widget build(BuildContext context) => SliverList.builder(
        itemCount: count,
        itemBuilder: (context, i) {
          const r = Radius.circular(18);
          return Material(
            color: C.surface,
            borderRadius: BorderRadius.vertical(top: i == 0 && !joined ? r : Radius.zero, bottom: i == count - 1 ? r : Radius.zero),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [if (i > 0 || joined) const Divider(height: 1, thickness: 1, color: C.divider), row(context, i)]),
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
    this.hint,
    this.autofocus = false,
    this.hidden = false,
    this.onShow,
    this.unit,
    this.toCheck = false,
    this.quiet = false,
    this.named = true,
    this.action,
  });
  final String label;
  final TextEditingController controller;

  /// "mmHg", in quiet grey at the end of the box.
  final String? unit;

  /// Read by a machine and not confirmed yet: amber.
  final bool toCheck;

  /// Worked out by the app: grey, but it can be typed over.
  final bool quiet;

  /// False where the name is already drawn above the box.
  final bool named;
  final TextInputAction? action;

  /// A password or PIN: dots in place of the letters. With [onShow] an eye in the box shows and hides them.
  final bool hidden;
  final VoidCallback? onShow;

  /// "was 176"; red when [problem].
  final String? under;
  final bool problem;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final TextCapitalization capitals;
  final ValueChanged<String>? onChanged;
  final int minLines, maxLines;
  final String? hint;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder line(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c, width: w));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (named) ...[KitFieldName(label), const SizedBox(height: 6)],
      Semantics(
        label: label,
        child: TextField(
          controller: controller,
          autofocus: autofocus,
          textInputAction: action,
          keyboardType: keyboard,
          inputFormatters: formatters,
          textCapitalization: capitals,
          onChanged: onChanged,
          minLines: minLines,
          maxLines: maxLines,
          obscureText: hidden,
          autocorrect: !hidden && onShow == null,
          enableSuggestions: !hidden && onShow == null,
          style: const TextStyle(fontSize: 16.5, color: C.ink, fontFeatures: tabular),
          decoration: InputDecoration(
            hintText: hint,
            isDense: true,
            fillColor: toCheck ? const Color(0xFFFFFAEB) : (quiet ? C.muted : C.surface),
            suffixIconConstraints: onShow == null ? const BoxConstraints() : null,
            suffixIcon: onShow == null
                ? (unit == null
                    ? null
                    : Padding(padding: const EdgeInsets.only(right: 13), child: Text(unit!, style: const TextStyle(fontSize: 12.5, color: C.ink4))))
                : IconButton(
                    onPressed: onShow,
                    icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    tooltip: hidden ? 'Show password' : 'Hide password'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            enabledBorder: line(
                problem ? C.red : (toCheck ? C.amber : (quiet ? C.muted : C.borderStrong)), problem || toCheck ? 1.5 : 1),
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

/// The name above a box or a set of choices.
class KitFieldName extends StatelessWidget {
  const KitFieldName(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) =>
      ExcludeSemantics(child: Text(text, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.ink3)));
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
  const KitPill(this.text, {super.key, required this.on, required this.onTap, this.toCheck = false});
  final String text;
  final bool on;

  /// Chosen by a machine and not confirmed yet: amber.
  final bool toCheck;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: on,
        child: Material(
          color: !on ? C.surface : (toCheck ? const Color(0xFFFFFAEB) : C.ink),
          shape: StadiumBorder(
              side: !on ? const BorderSide(color: C.borderStrong) : (toCheck ? const BorderSide(color: C.amber, width: 1.5) : const BorderSide(color: C.ink))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 8),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(text,
                      style: TextStyle(fontSize: 14.5, fontWeight: on ? FontWeight.w600 : FontWeight.w400, color: !on ? C.ink2 : (toCheck ? C.amberInk : Colors.white))),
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

/// The bottom of a screen: the main action, others beside or under it, and a small [hint]. The list behind fades out
/// under it, so nothing is cut off by a line.
class BottomActions extends StatelessWidget {
  const BottomActions({super.key, required this.children, this.hint, this.color = C.bg, this.centered = false});
  final List<Widget> children;
  final String? hint;
  final Color color;

  /// In the middle also on a wide screen: a form of its own, not one side of the tablet.
  final bool centered;

  /// From this width the buttons move to the right, as on the tablet's section pane (design v4 tablet).
  static const wideFrom = 640.0;

  static const _fade = 24.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, cons) {
        final wide = cons.maxWidth >= wideFrom;
        final side = wide ? 32.0 : 16.0;
        return Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: 0,
            right: 0,
            top: -_fade,
            height: _fade + 1,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withAlpha(0), color])),
              ),
            ),
          ),
          Container(
            color: color,
            padding: EdgeInsets.fromLTRB(side, 4, side, 14),
            child: SafeArea(
              top: false,
              // heightFactor 1: as tall as the buttons, never the whole screen.
              child: Align(
                alignment: wide && !centered ? Alignment.centerRight : Alignment.center,
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 440 : 560),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [
                    ...children,
                    if (hint != null)
                      Text(hint!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13.5, color: C.ink4, height: 1.35)),
                  ]),
                ),
              ),
            ),
          ),
        ]);
      });
}

/// Room at the end of a list so its last row can be scrolled clear of the fade above [BottomActions].
const listEnd = 32.0;

/// A status: always a dot and a word, never colour alone.
class DotWord extends StatelessWidget {
  const DotWord(this.word, this.color, {super.key});
  final String word;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Flexible(
          child: Text(word,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
        ),
      ]);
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

/// One of a few ways to go on, as a card. The chosen one has a blue line and a tick.
class KitOption extends StatelessWidget {
  const KitOption({super.key, required this.icon, required this.title, required this.note, required this.on, required this.onTap});
  final IconData icon;
  final String title, note;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? const Color(0xFFEFF4FF) : C.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: on ? C.blue : C.border, width: on ? 2 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(color: const Color(0xFFEFF4FF), borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: C.blue),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
                    Text(title, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: C.ink)),
                    Text(note, style: const TextStyle(fontSize: 13.5, color: C.ink4, height: 1.4)),
                  ]),
                ),
                const SizedBox(width: 10),
                Icon(on ? Icons.check_circle_outline : null, color: C.blue, size: 26),
              ]),
            ),
          ),
        ),
      );
}

/// Content of a readable width, in the middle of a wide screen.
class KitBody extends StatelessWidget {
  const KitBody({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final side = ((box.maxWidth - 720) / 2).clamp(16.0, double.infinity);
        return ListView(padding: EdgeInsets.fromLTRB(side, 4, side, listEnd), children: children);
      });
}

/// One line of a menu; red for deleting.
PopupMenuItem<String> menuItem(String value, IconData icon, String text, {bool danger = false}) => PopupMenuItem(
      value: value,
      height: 52,
      child: Row(children: [
        Icon(icon, size: 22, color: danger ? C.red : C.ink3),
        const SizedBox(width: 14),
        Flexible(child: Text(text, style: danger ? const TextStyle(color: C.red) : null)),
      ]),
    );
