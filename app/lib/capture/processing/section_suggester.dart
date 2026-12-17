// Suggests a section for a page from its printed words (on-tablet text recognition, free, offline).
// Pure Dart. It only suggests: nothing moves until the user taps Move, and handwritten pages get no suggestion.

import '../model/capture_section.dart';

class Suggestion {
  const Suggestion(this.section, {this.handwritten = false});

  /// Null when there is no clear answer.
  final CaptureSection? section;

  /// Too little printed text to judge (usually a handwritten page).
  final bool handwritten;
}

class SectionSuggester {
  const SectionSuggester();

  /// Fewer recognised letters than this and the page is treated as handwritten.
  static const minLetters = 60;

  /// Words and phrases printed on each kind of page (lower case). Phrases weigh more than single words.
  static const _cues = <CaptureSection, List<String>>{
    CaptureSection.icu: [
      'flow sheet', 'flowsheet', 'icu chart', 'cicu', 'intensive care', 'observation chart', 'vital signs', 'hourly',
      'intake', 'output chart', 'inotrope', 'ventilator', 'fio2', 'peep', 'gcs',
    ],
    CaptureSection.operation: [
      'operation note', 'operative note', 'operation notes', 'operative findings', 'procedure performed', 'surgeon',
      'anaesthetist', 'anesthetist', 'perfusion', 'perfusionist', 'cardiopulmonary bypass', 'bypass time',
      'cross clamp', 'cross-clamp', 'x-clamp', 'cardioplegia', 'heparin', 'protamine', 'lima', 'svg',
    ],
    CaptureSection.labs: [
      'laboratory', 'haematology', 'hematology', 'complete blood count', 'cbc', 'biochemistry', 'chemistry',
      'renal function', 'liver function', 'lipid profile', 'hba1c', 'reference range', 'normal range', 'specimen',
      'sample', 'pathology', 'test name', 'result', 'creatinine', 'haemoglobin', 'hemoglobin', 'platelet',
    ],
    CaptureSection.echoCath: [
      'echocardiography', 'echocardiogram', 'echo report', 'lvef', 'ejection fraction', 'lvidd', 'm-mode', 'doppler',
      'mitral', 'tricuspid', 'angiography', 'angiogram', 'catheterization', 'catheterisation', 'coronary', 'lad',
      'circumflex', 'left main',
    ],
    CaptureSection.discharge: [
      'discharge summary', 'discharge slip', 'date of discharge', 'discharged on', 'hospital course',
      'discharge medication', 'discharge medicines', 'condition at discharge', 'advice on discharge',
    ],
    CaptureSection.history: [
      'history', 'admission', 'presenting complaint', 'chief complaint', 'past medical', 'clinical notes',
      'examination', 'provisional diagnosis', 'risk factors', 'smoker',
    ],
    CaptureSection.followUp: [
      'follow up', 'follow-up', 'followup', 'clinic visit', 'opd', 'review visit', 'post-op visit', 'inr',
    ],
  };

  Suggestion suggest(String text) {
    final t = ' ${text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ')} ';
    final letters = RegExp('[a-z]').allMatches(t).length;
    if (letters < minLetters) return const Suggestion(null, handwritten: true);

    // The first lines (the heading) count double.
    final head = t.substring(0, t.length < 160 ? t.length : 160);
    final scores = <CaptureSection, double>{};
    for (final e in _cues.entries) {
      var score = 0.0;
      for (final cue in e.value) {
        if (!_has(t, cue)) continue;
        final weight = cue.contains(' ') ? 2.0 : 1.0;
        score += _has(head, cue) ? weight * 2 : weight;
      }
      if (score > 0) scores[e.key] = score;
    }
    if (scores.isEmpty) return const Suggestion(null);
    final ranked = scores.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final best = ranked.first;
    final second = ranked.length > 1 ? ranked[1].value : 0.0;
    // Clear winner only: enough evidence, and well ahead of the next section.
    if (best.value < 3 || best.value < second * 1.5) return const Suggestion(null);
    return Suggestion(best.key);
  }

  /// Whole-word (or whole-phrase) match.
  static bool _has(String text, String cue) =>
      RegExp('(^|[^a-z0-9])${RegExp.escape(cue)}([^a-z0-9]|\$)').hasMatch(text);
}
