import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Design tokens from the approved CardioReg design.
class C {
  static const bg = Color(0xFFF7F8FA);
  static const surface = Color(0xFFFFFFFF);
  static const border = Color(0xFFE2E6EB);
  static const borderStrong = Color(0xFFD0D5DD);
  static const divider = Color(0xFFEEF1F4);
  static const ink = Color(0xFF101828);
  static const ink2 = Color(0xFF344054);
  static const ink3 = Color(0xFF475467);
  static const ink4 = Color(0xFF5B6578);
  static const muted = Color(0xFFF2F4F7);
  static const track = Color(0xFFEAECF0);
  static const nav = Color(0xFF0F1B2D);
  static const navActive = Color(0xFF1E2E48);
  static const navInk = Color(0xFFC7D2E3);
  static const blue = Color(0xFF1D4ED8);
  static const blueDark = Color(0xFF1E40AF);
  static const blueSoft = Color(0xFFEEF3FF);
  static const tonal = Color(0xFFE3EAFD);
  static const tonalInk = Color(0xFF1E3A8A);
  static const amber = Color(0xFFF59E0B);
  static const amberInk = Color(0xFF92400E);
  static const amberSoft = Color(0xFFFFFBEB);
  static const amberChip = Color(0xFFFEF3C7);
  /// Count badges that ask for attention (white text, 5.4 : 1).
  static const warn = Color(0xFFB54708);
  static const green = Color(0xFF16A34A);
  static const greenInk = Color(0xFF166534);
  static const greenSoft = Color(0xFFDCFCE7);
  static const red = Color(0xFFB42318);
  static const redSoft = Color(0xFFFEF3F2);
  static const autoBg = Color(0xFFE0E7FF);
  static const autoInk = Color(0xFF3730A3);
}

const tabular = [FontFeature.tabularFigures()];

ThemeData buildTheme() {
  final base = ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: C.blue, primary: C.blue));
  final r12 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    textTheme: base.textTheme.apply(bodyColor: C.ink, displayColor: C.ink),
    dividerColor: C.divider,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.blue,
        foregroundColor: Colors.white,
        disabledBackgroundColor: const Color(0xFFE4E7EC),
        disabledForegroundColor: C.ink3,
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        shape: r12,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.ink,
        backgroundColor: C.surface,
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        side: const BorderSide(color: C.borderStrong),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        shape: r12,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: C.blue,
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.borderStrong)),
      enabledBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.borderStrong)),
      focusedBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.blue, width: 2)),
      hintStyle: const TextStyle(color: C.ink4),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: C.nav,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 15),
      actionTextColor: const Color(0xFF93B4FF),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      width: 560,
    ),
    bottomSheetTheme: const BottomSheetThemeData(dragHandleColor: C.borderStrong, dragHandleSize: Size(42, 5)),
    dialogTheme: DialogThemeData(
      backgroundColor: C.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}

/// The logo's typeface, used where the logo is: the sign-in screen and the side menu.
const brandFont = 'Archivo';

/// The app's theme with every text and button in [brandFont].
ThemeData brandTheme(ThemeData t) {
  ButtonStyle? font(ButtonStyle? s) =>
      s?.copyWith(textStyle: WidgetStatePropertyAll(s.textStyle?.resolve({})?.copyWith(fontFamily: brandFont)));
  return t.copyWith(
    textTheme: t.textTheme.apply(fontFamily: brandFont, letterSpacingFactor: 0),
    filledButtonTheme: FilledButtonThemeData(style: font(t.filledButtonTheme.style)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: font(t.outlinedButtonTheme.style)),
    textButtonTheme: TextButtonThemeData(style: font(t.textButtonTheme.style)),
  );
}

/// Android's status and navigation bars on the white opening and sign-in screens.
const whiteSystemBars = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: Colors.white,
  systemNavigationBarIconBrightness: Brightness.dark,
);

/// The bars on every other screen: Flutter's own defaults, put back after sign-in.
const defaultSystemBars = SystemUiOverlayStyle(
  statusBarColor: Color(0x40000000),
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: Colors.black,
  systemNavigationBarIconBrightness: Brightness.light,
);
