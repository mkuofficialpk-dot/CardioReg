import 'package:flutter/material.dart';

import '../theme.dart';
import 'logo_word.dart';

/// Colours of the logo on one kind of background.
class LogoColors {
  const LogoColors._(this.needle, this.line);
  final Color needle, line;

  /// Navy and blue, for white and light backgrounds.
  static const light = LogoColors._(C.nav, C.blue);

  /// White and a brighter blue (4.4 : 1 on navy), for the navy side menu.
  static const dark = LogoColors._(Colors.white, Color(0xFF4B7BFF));
}

/// The CardioReg mark: a C drawn as a curved surgical needle, then one line of the register.
/// The same shape as branding/mark.svg and the Android app icon; change all of them together.
class CardioRegMark extends StatelessWidget {
  const CardioRegMark({super.key, required this.size, this.colors = LogoColors.light});

  final double size;
  final LogoColors colors;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'CardioReg',
        image: true,
        child: CustomPaint(size: Size.square(size), painter: _MarkPainter(colors)),
      );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.colors);
  final LogoColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    CardioRegLogo.paintMark(canvas, colors);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.colors != colors;
}

/// The full logo, mark then name, [width] wide.
class CardioRegWordmark extends StatelessWidget {
  const CardioRegWordmark({super.key, required this.width});
  final double width;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'CardioReg',
        image: true,
        child: CustomPaint(
          size: Size(width, width * CardioRegLogo.height / (CardioRegLogo.right - CardioRegLogo.left)),
          painter: const _WordmarkPainter(),
        ),
      );
}

class _WordmarkPainter extends CustomPainter {
  const _WordmarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.height / CardioRegLogo.height);
    canvas.translate(-CardioRegLogo.left, -CardioRegLogo.top);
    CardioRegLogo.paintMark(canvas, LogoColors.light);
    CardioRegLogo.paintWord(canvas, LogoColors.light);
  }

  @override
  bool shouldRepaint(_WordmarkPainter old) => false;
}

/// Shapes of the full logo, mark then word, on one grid: the mark is 100 x 100 and the word follows it.
abstract final class CardioRegLogo {
  static final _needle = Path()
    ..moveTo(78.52, 25.37)
    ..cubicTo(70.21, 14.74, 56.24, 8.81, 42.82, 10.22)
    ..cubicTo(29.40, 11.63, 16.97, 20.33, 11.05, 32.47)
    ..cubicTo(5.13, 44.60, 5.93, 59.75, 13.08, 71.20)
    ..cubicTo(20.23, 82.64, 33.50, 90.00, 47.00, 90.00)
    ..lineTo(47.00, 72.00)
    ..cubicTo(39.58, 73.33, 30.73, 70.51, 24.95, 63.78)
    ..cubicTo(19.17, 57.04, 16.80, 46.53, 20.04, 36.85)
    ..cubicTo(23.28, 27.17, 32.18, 18.71, 43.45, 16.19)
    ..cubicTo(54.72, 13.66, 68.00, 17.32, 76.94, 26.60)
    ..close();

  /// Edges of the drawn shapes: the needle's left side and top, the mark's height, the end of the line and of the word.
  static const left = 7.0, top = 10.0, height = 80.0, lineEnd = 92.0;
  static final double right = cardioRegWord.getBounds().right;

  static void paintMark(Canvas canvas, LogoColors colors) {
    canvas.drawPath(_needle, Paint()..color = colors.needle);
    canvas.drawRect(const Rect.fromLTRB(53, 72, lineEnd, 90), Paint()..color = colors.line);
  }

  /// Draws the word. With [shown] below 1 it is still sliding out from behind the blue line.
  static void paintWord(Canvas canvas, LogoColors colors, {double shown = 1}) {
    if (shown <= 0) return;
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(lineEnd + 4, -20, right + 10, 120));
    canvas.translate((shown - 1) * (right - lineEnd), 0);
    canvas.drawPath(cardioRegWord, Paint()..color = colors.needle);
    canvas.restore();
  }
}
