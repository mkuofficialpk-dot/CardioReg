import 'package:flutter/material.dart';

import '../theme.dart';

/// The CardioReg mark: a C drawn as a curved surgical needle, then one line of the register.
/// The same shape as branding/mark.svg and the Android app icon; change all of them together.
class CardioRegMark extends StatelessWidget {
  /// Navy and blue, for light backgrounds.
  const CardioRegMark({super.key, required this.size}) : needle = C.nav, line = C.blue;

  /// White and light blue, for navy or blue backgrounds.
  const CardioRegMark.onDark({super.key, required this.size}) : needle = Colors.white, line = const Color(0xFF9DBBFF);

  final double size;
  final Color needle, line;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'CardioReg',
        image: true,
        child: CustomPaint(size: Size.square(size), painter: _MarkPainter(needle, line)),
      );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.needle, this.line);
  final Color needle, line;

  // Drawn on a 100 x 100 grid.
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
  static const _line = Rect.fromLTRB(53, 72, 92, 90);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    canvas.drawPath(_needle, Paint()..color = needle);
    canvas.drawRect(_line, Paint()..color = line);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.needle != needle || old.line != line;
}
