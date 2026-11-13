import 'package:flutter/material.dart';

const teal = Color(0xFF0F6E66);
const heart = Color(0xFFC0263F);
const aiPurple = Color(0xFF6D4BD8);
const aiFill = Color(0xFFF0EBFF);
const warnFill = Color(0xFFFFF4E0);
const warnInk = Color(0xFFB45309);

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: teal, primary: teal, secondary: heart);
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: const Color(0xFFF3F5F7),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      isDense: true,
      filled: true,
      fillColor: Colors.white,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

void showMessage(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(text),
    backgroundColor: error ? heart : null,
    behavior: SnackBarBehavior.floating,
  ));
}

String niceDate(dynamic iso) {
  if (iso == null) return '';
  final d = DateTime.tryParse(iso.toString());
  if (d == null) return iso.toString();
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}
