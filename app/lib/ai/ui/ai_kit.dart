// Building blocks of the AI screens, in the look of the reader module (design version 4): one white surface per
// list, round buttons in three levels, and a status that is always a dot and a word.

import 'package:flutter/material.dart';

import '../../capture/ui/kit/capture_tokens.dart';
import '../../theme.dart';
import '../model/ai_model.dart';
import '../model/ai_provider.dart';
import '../model/saved_ai.dart';

const _good = Color(0xFF067647);

class AiTheme extends StatelessWidget {
  const AiTheme({super.key, required this.child});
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
      backgroundColor: CaptureTokens.tonal,
      foregroundColor: CaptureTokens.tonalInk,
      minimumSize: Size(64, small ? 48 : 52),
      padding: small ? const EdgeInsets.symmetric(horizontal: 18) : null,
    );
    return icon == null
        ? FilledButton(style: style, onPressed: onPressed, child: Text(label))
        : FilledButton.icon(style: style, onPressed: onPressed, icon: Icon(icon, size: 20), label: Text(label));
  }
}

/// One screen, or one side of the tablet: title, scrolling content, and the main action at the bottom.
class AiPane extends StatelessWidget {
  const AiPane({super.key, required this.title, this.subtitle, this.onBack, this.action, required this.children, this.footer = const [], this.wide = false});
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
          Padding(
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
          ),
          Expanded(child: ListView(padding: EdgeInsets.fromLTRB(side, 4, side, 24), children: children)),
          if (footer.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: footer),
            ),
        ]);
      });
}

class AiHeading extends StatelessWidget {
  const AiHeading(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Semantics(header: true, child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink3))),
      );
}

/// One white surface with rows.
class AiGroup extends StatelessWidget {
  const AiGroup({super.key, required this.children});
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

class AiRow extends StatelessWidget {
  const AiRow({super.key, this.leading, required this.title, this.detail, this.detailWidget, this.value, this.trailing, this.onTap, this.selected = false});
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
          color: selected ? CaptureTokens.tonal : null,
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
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: selected ? CaptureTokens.tonalInk : C.ink)),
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

/// A choice in a list where one is taken.
class AiOption extends StatelessWidget {
  const AiOption({super.key, required this.title, required this.detail, required this.selected, required this.onTap, this.isNew = false});
  final String title, detail;
  final bool selected, isNew;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Semantics(
          inMutuallyExclusiveGroup: true,
          checked: selected,
          child: Material(
            color: selected ? C.blueSoft : C.surface,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16), side: BorderSide(color: selected ? C.blue : C.border, width: selected ? 2 : 1)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text.rich(
                          TextSpan(text: title, children: [
                            if (isNew) const TextSpan(text: '  New', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _good)),
                          ]),
                          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                        ),
                        Text(detail, style: const TextStyle(fontSize: 13.5, color: C.ink4, height: 1.4)),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: selected ? C.blue : C.ink4),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Two or three choices side by side.
class AiSegments<T> extends StatelessWidget {
  const AiSegments({super.key, required this.label, required this.choices, required this.value, required this.onChanged});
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
          child: Row(children: [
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
                      child: SizedBox(
                        height: 48,
                        child: Center(
                          child: Text(text,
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
      );
}

/// Plain information: an icon and a line, no box.
class AiNote extends StatelessWidget {
  const AiNote(this.icon, this.text, {super.key});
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
class AiCaution extends StatelessWidget {
  const AiCaution({super.key, required this.title, required this.text, this.action});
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

class AiFieldError extends StatelessWidget {
  const AiFieldError(this.text, {super.key});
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

class AiStatusLabel extends StatelessWidget {
  const AiStatusLabel(this.status, {super.key});
  final AiStatus status;
  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      AiStatus.working => _good,
      AiStatus.limit => C.warn,
      AiStatus.noCredit || AiStatus.badKey => C.red,
      AiStatus.untested => C.ink4,
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 6),
      Text(status.label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: color)),
    ]);
  }
}

/// The company's own mark in one colour, or the first letter of its name.
class AiLogo extends StatelessWidget {
  const AiLogo(this.provider, {super.key, this.size = 24});
  final AiProvider provider;
  final double size;
  static const _drawn = {
    'gemini', 'groq', 'openrouter', 'mistral', 'claude', 'openai', 'grok', 'deepseek', 'qwen', 'kimi', 'zai', 'minimax', 'nvidia', //
  };

  @override
  Widget build(BuildContext context) {
    final id = provider.origin == AiOrigin.builtIn ? provider.id : provider.logo;
    if (_drawn.contains(id)) {
      return ExcludeSemantics(child: Image.asset('assets/ai/logos/$id.png', width: size, height: size, color: C.ink));
    }
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: size / 2,
        backgroundColor: C.ink2,
        child: Text(provider.name.isEmpty ? '?' : provider.name.characters.first.toUpperCase(),
            style: TextStyle(fontSize: size * .5, fontWeight: FontWeight.w700, color: Colors.white)),
      ),
    );
  }
}

/// Logo, name and one line, at the top of an AI's own screens.
class AiTop extends StatelessWidget {
  const AiTop(this.provider, {super.key, required this.title, required this.detail});
  final AiProvider provider;
  final Widget title;
  final String detail;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
        child: Row(children: [
          AiLogo(provider, size: 34),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, Text(detail, style: const TextStyle(fontSize: 14, color: C.ink4))]),
          ),
        ]),
      );
}

const planChoices = {ModelPlan.free: 'Free', ModelPlan.paid: 'Paid', ModelPlan.both: 'Both'};
