import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import 'unlock_model.dart';

/// One column in the middle of the screen. It scrolls when the text is large or the screen is low. [builder] gets the
/// size of the number keys that fits the height.
class PinPage extends StatelessWidget {
  const PinPage({super.key, required this.builder});
  final List<Widget> Function(double key) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: (box.maxHeight - 32).clamp(0, double.infinity)),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                    mainAxisSize: MainAxisSize.min, children: builder((box.maxHeight * .102).clamp(64.0, 84.0))),
              ),
            ),
          ),
        ),
      );
}

/// Six dots, one filled for each digit typed. Red after a wrong PIN.
class PinDots extends StatelessWidget {
  const PinDots({super.key, required this.count, this.wrong = false});
  final int count;
  final bool wrong;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$count of $pinLength digits entered',
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < pinLength; i++)
            Container(
              width: 16,
              height: 16,
              margin: const EdgeInsets.symmetric(horizontal: 8.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < count ? C.nav : null,
                border: i < count ? null : Border.all(color: wrong ? C.red : const Color(0xFF98A2B3), width: 2),
              ),
            ),
        ]),
      );
}

/// The line under the dots: what to do, or what went wrong.
class PinLine extends StatelessWidget {
  const PinLine(this.text, {super.key, this.error});
  final String text;
  final String? error;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: error != null,
        child: Text(error ?? text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15.5, height: 1.35, color: error == null ? C.ink3 : C.red, fontWeight: error == null ? null : FontWeight.w600)),
      );
}

/// White round keys; the ripple stays inside the circle. The fingerprint key is there only for those who turned it on.
class PinPad extends StatelessWidget {
  const PinPad({super.key, required this.onDigit, required this.onDelete, this.onFingerprint, this.enabled = true, this.size = 80});
  final ValueChanged<String> onDigit;
  final VoidCallback onDelete;
  final VoidCallback? onFingerprint;

  /// False during the pause after too many wrong PINs.
  final bool enabled;
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget key(String label, VoidCallback onTap, Widget child) => Semantics(
          label: label,
          button: true,
          enabled: enabled,
          excludeSemantics: true,
          onTap: enabled ? onTap : null,
          child: Material(
            color: C.surface,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            elevation: enabled ? 1 : 0,
            shadowColor: const Color(0x66101828),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: enabled
                  ? () {
                      HapticFeedback.selectionClick();
                      onTap();
                    }
                  : null,
              child: SizedBox.square(dimension: size, child: Center(child: child)),
            ),
          ),
        );
    Widget digit(String d) => key(
        d,
        () => onDigit(d),
        // The digit fills its key already, so it does not grow with Android's text size.
        Text(d, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: size * .36, fontWeight: FontWeight.w500, color: C.ink)));
    final rows = [
      for (final r in ['123', '456', '789']) [for (final d in r.split('')) digit(d)],
      [
        if (onFingerprint == null)
          SizedBox.square(dimension: size)
        else
          key('Use fingerprint', onFingerprint!, Icon(Icons.fingerprint, size: size * .38, color: C.ink)),
        digit('0'),
        key('Delete', onDelete, Icon(Icons.backspace_outlined, size: size * .34, color: C.ink)),
      ],
    ];
    return Opacity(
      opacity: enabled ? 1 : .45,
      child: Column(mainAxisSize: MainAxisSize.min, spacing: size * .18, children: [
        for (final r in rows) Row(mainAxisSize: MainAxisSize.min, spacing: size * .27, children: r),
      ]),
    );
  }
}

/// A new PIN, asked twice.
class ChoosePin extends StatelessWidget {
  const ChoosePin({super.key, required this.model, required this.onBack, required this.line, this.title = 'Choose a 6-digit PIN'});
  final SetUpModel model;
  final VoidCallback onBack;
  final String title, line;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) => Stack(children: [
          PinPage(builder: (key) => [
                const SizedBox(height: 32),
                Semantics(
                    header: true,
                    child: Text(model.again ? 'Enter the same PIN again' : title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 26, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -.6))),
                const SizedBox(height: 28),
                PinDots(count: model.pin.length, wrong: model.error != null),
                const SizedBox(height: 14),
                PinLine(line, error: model.error),
                const SizedBox(height: 26),
                PinPad(size: key, onDigit: model.type, onDelete: model.delete),
              ]),
          Positioned(left: 8, top: 8, child: IconButton(onPressed: onBack, icon: const Icon(Icons.arrow_back), tooltip: 'Back')),
        ]),
      );
}
