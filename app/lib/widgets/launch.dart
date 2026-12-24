import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'logo.dart';

/// The opening animation, shown once each time the app starts.
///
/// Android's own splash screen draws the needle first and ends with the mark in the middle of a white screen (see
/// android_overrides/res/). This starts from that same picture: the mark moves aside, the name slides out from behind
/// the blue line, and the app fades in. [child] is built only after that, so the sign-in screen does not ask for a
/// fingerprint behind the animation.
class LaunchGate extends StatefulWidget {
  const LaunchGate({super.key, required this.child});
  final Widget child;

  static const duration = Duration(milliseconds: 1300);
  static const fade = Duration(milliseconds: 400);

  @override
  State<LaunchGate> createState() => _LaunchGateState();
}

class _LaunchGateState extends State<LaunchGate> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this, duration: LaunchGate.duration)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) setState(() => _done = true);
    });
  late final _move = CurvedAnimation(parent: _time, curve: const Interval(.08, .58, curve: Curves.easeInOutCubic));
  bool _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_time.isAnimating || _done) return;
    // "Remove animations" is on in Android: open the app at once.
    if (MediaQuery.disableAnimationsOf(context)) {
      _done = true;
    } else {
      _time.forward();
    }
  }

  @override
  void dispose() {
    _move.dispose();
    _time.dispose();
    super.dispose();
  }

  /// Height of the navigation bar when Android keeps the app above it. Android centres its splash screen on the whole
  /// display, so without this the mark would jump up a little when the app takes over.
  static double _belowApp(BuildContext context) {
    final view = View.of(context);
    final gap = (view.display.size.height - view.physicalSize.height) / view.devicePixelRatio;
    return gap > 0 && gap <= 96 ? gap : 0; // larger: split screen, not a navigation bar
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: LaunchGate.fade,
        // The logo is gone before the page appears, so that the two never lie over each other.
        switchInCurve: const Interval(.4, 1, curve: Curves.easeOut),
        switchOutCurve: const Interval(.6, 1, curve: Curves.easeIn),
        layoutBuilder: (current, previous) => ColoredBox(
          color: Colors.white,
          child: Stack(fit: StackFit.expand, children: [...previous, if (current != null) current]),
        ),
        child: _done
            ? KeyedSubtree(key: const ValueKey('app'), child: widget.child)
            : Semantics(
                key: const ValueKey('launch'),
                label: 'CardioReg',
                image: true,
                child: AnnotatedRegion<SystemUiOverlayStyle>(
                  value: whiteSystemBars,
                  child: ColoredBox(
                    color: Colors.white,
                    child: CustomPaint(size: Size.infinite, painter: _LaunchPainter(_move, _belowApp(context))),
                  ),
                ),
              ),
      );
}

class _LaunchPainter extends CustomPainter {
  _LaunchPainter(this.move, this.belowApp) : super(repaint: move);
  final Animation<double> move;
  final double belowApp;

  /// Size of the mark on Android's splash screen, per grid unit (150 dp for the 100 grid). Keep in step with
  /// drawable/splash_mark.xml.
  static const _splashScale = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    const left = CardioRegLogo.left;
    final right = CardioRegLogo.right, t = move.value;
    final logoScale = (size.width * .72).clamp(0, 460) / (right - left);
    final scale = lerpDouble(_splashScale, logoScale, t)!;
    // Middle of what is drawn: the mark alone at first, the whole logo at the end.
    final middle = lerpDouble((left + CardioRegLogo.lineEnd) / 2, (left + right) / 2, t)!;
    canvas.translate(size.width / 2, (size.height + belowApp) / 2);
    canvas.scale(scale);
    canvas.translate(-middle, -50);
    CardioRegLogo.paintWord(canvas, LogoColors.light, shown: t);
    CardioRegLogo.paintMark(canvas, LogoColors.light);
  }

  @override
  bool shouldRepaint(_LaunchPainter old) => old.move != move || old.belowApp != belowApp;
}
