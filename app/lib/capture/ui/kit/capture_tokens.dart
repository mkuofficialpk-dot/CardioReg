// Design tokens for the capture module, from design version 4.
//
// Base colours come from the app's theme (theme.dart), so the module always matches CardioReg. Everything the
// module adds on top (section colours, the tonal button, spacing) is defined once here: changing the module's
// look means changing this file, not the screens.

import 'package:flutter/material.dart';

import '../../../theme.dart';
import '../../model/capture_section.dart';

class CaptureTokens {
  const CaptureTokens._();

  /// Corner radii: page pictures, boxes and look row.
  static const rPage = 10.0, rBox = 14.0;

  /// Width below which the phone layout is used (same rule as the app's isPhone()).
  static const phoneMaxWidth = 700.0;

  /// Status colours, named by meaning.
  static const toCheck = Color(0xFFB54708), confirmed = Color(0xFF067647), problem = C.red;

  /// Amber notice: something to decide.
  static const noticeFill = Color(0xFFFFFAEB), noticeBorder = Color(0xFFFEDF89), noticeInk = Color(0xFF7A2E0E);

  /// The outline of a page with a problem.
  static const warnOutline = Color(0xFFF79009);

  /// The full-screen page viewer: its ground and its tool bar.
  static const viewer = Color(0xFF1B2232), viewerBar = Color(0xFF121826);

  /// On the navy ICU row.
  static const darkInk = Color(0xFFB9C6DD), darkBar = Color(0xFF93B4FF);
}

/// Colour of each section: the thin tab at the left of its row, like the divider tabs of the paper file.
Color sectionColor(CaptureSection s) => switch (s) {
      CaptureSection.icu => const Color(0xFF0F1B2D),
      CaptureSection.operation => const Color(0xFF6941C6),
      CaptureSection.labs => const Color(0xFF0E7490),
      CaptureSection.echoCath => const Color(0xFFC11574),
      CaptureSection.discharge => const Color(0xFF475467),
      CaptureSection.history => const Color(0xFF4E5BA6),
      CaptureSection.followUp => const Color(0xFF0BA5EC),
      CaptureSection.notSure => const Color(0xFF98A2B3),
    };
