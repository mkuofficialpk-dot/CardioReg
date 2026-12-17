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

  // Added by the module (design v4).
  static const tonal = Color(0xFFE3EAFD);
  static const tonalInk = Color(0xFF1E3A8A);

  // Spacing scale (dp).
  static const s4 = 4.0, s8 = 8.0, s12 = 12.0, s16 = 16.0, s20 = 20.0, s24 = 24.0;

  // Corner radii: chips, cards and fields, sheets.
  static const rChip = 8.0, rCard = 12.0, rSheet = 20.0;

  /// Tap targets are never smaller than this (Material and WCAG guidance).
  static const minTap = 48.0;

  /// Width below which the phone layout is used (same rule as the app's isPhone()).
  static const phoneMaxWidth = 700.0;

  // Status colours, named by meaning.
  static const toCheckFill = C.amberSoft, toCheckBorder = C.amber, toCheckInk = C.amberInk;
  static const problemFill = C.redSoft, problemInk = C.red;
  static const confirmedFill = C.greenSoft, confirmedInk = C.greenInk;

  /// Strong warm action on amber notices ("Retake page 3").
  static const warnAction = Color(0xFFB54708);
}

/// Colour and icon for each section (the coloured tag on thumbnails and section rows).
class SectionStyle {
  const SectionStyle(this.color, this.icon);
  final Color color;
  final IconData icon;

  static const _styles = <CaptureSection, SectionStyle>{
    CaptureSection.icu: SectionStyle(Color(0xFF0F1B2D), Icons.monitor_heart_outlined),
    CaptureSection.operation: SectionStyle(Color(0xFF6941C6), Icons.medical_services_outlined),
    CaptureSection.labs: SectionStyle(Color(0xFF0E7490), Icons.science_outlined),
    CaptureSection.echoCath: SectionStyle(Color(0xFFC11574), Icons.favorite_border),
    CaptureSection.discharge: SectionStyle(Color(0xFF475467), Icons.assignment_outlined),
    CaptureSection.history: SectionStyle(Color(0xFF4E5BA6), Icons.history_edu_outlined),
    CaptureSection.followUp: SectionStyle(Color(0xFF0BA5EC), Icons.event_repeat_outlined),
    CaptureSection.notSure: SectionStyle(Color(0xFF98A2B3), Icons.help_outline),
  };

  static SectionStyle of(CaptureSection s) => _styles[s]!;
}
