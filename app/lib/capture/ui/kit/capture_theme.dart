// The module's theme. It starts from the app's own theme and changes only what design v4 changes, and only inside
// the module (wrap module screens in CaptureTheme). The rest of CardioReg is never affected.

import 'package:flutter/material.dart';

import '../../../theme.dart';
import 'capture_tokens.dart';

class CaptureTheme extends StatelessWidget {
  const CaptureTheme({super.key, required this.child});
  final Widget child;

  static ThemeData of(ThemeData app) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(CaptureTokens.rCard));
    const minSize = Size(CaptureTokens.minTap, CaptureTokens.minTap);
    return app.copyWith(
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: C.blue,
          foregroundColor: Colors.white,
          minimumSize: const Size(64, 52),
          shape: shape,
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: C.ink,
          backgroundColor: C.surface,
          minimumSize: const Size(64, 52),
          side: const BorderSide(color: C.borderStrong),
          shape: shape,
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: C.blue, minimumSize: minSize),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: minSize)),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: C.surface,
        showDragHandle: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(CaptureTokens.rSheet))),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(data: of(Theme.of(context)), child: child);
}

/// The secondary "tonal" button used in v4 (Add pages, Change look).
class TonalButton extends StatelessWidget {
  const TonalButton({super.key, required this.label, required this.onPressed, this.icon});
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(backgroundColor: CaptureTokens.tonal, foregroundColor: CaptureTokens.tonalInk);
    final text = Text(label);
    return icon == null
        ? FilledButton(style: style, onPressed: onPressed, child: text)
        : FilledButton.icon(style: style, onPressed: onPressed, icon: Icon(icon, size: 20), label: text);
  }
}
