import 'package:flutter/material.dart';

import '../../fields.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import 'record_model.dart';
import 'section_layout.dart';

const _colours = <String, Color>{
  'demo': Color(0xFF475467),
  'risk': Color(0xFF4E5BA6),
  'scores': Color(0xFF1D4ED8),
  'echo': Color(0xFFC11574),
  'op': Color(0xFF6941C6),
  'cabg': Color(0xFF6941C6),
  'valve': Color(0xFF0E7490),
  'cpb': Color(0xFF6941C6),
  'blood': Color(0xFFB42318),
  'icu': Color(0xFF0F1B2D),
  'postop': Color(0xFF0E7490),
  'ac': Color(0xFF1D4ED8),
  'fu': Color(0xFF0BA5EC),
};

/// "20 of 28", "Complete", "Not started".
String progressWords(SectionDef s, SectionProgress p) => switch (p) {
      _ when !p.started => 'Not started',
      _ when s.id == 'icu' => 'Started',
      _ when p.filled == p.total => 'Complete',
      _ => '${p.filled} of ${p.total}',
    };

/// How far a section is, as a ring; a green tick when nothing is left to do.
class ProgressRing extends StatelessWidget {
  const ProgressRing(this.progress, {super.key});
  final SectionProgress progress;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: progress.complete
            ? const Icon(Icons.check_circle, color: C.green, size: 26)
            : SizedBox.square(
                dimension: 26,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: CircularProgressIndicator(value: progress.part, strokeWidth: 3.5, color: C.blue, backgroundColor: const Color(0xFFDDE2EA)),
                ),
              ),
      );
}

/// Every section of the record on one white surface.
class SectionList extends StatelessWidget {
  const SectionList({super.key, required this.model, required this.onOpen, this.open, this.slim = false});
  final RecordModel model;
  final ValueChanged<SectionDef> onOpen;

  /// The one shown beside the list, on a tablet.
  final String? open;

  /// On the left side of the tablet "to check" stands under the title.
  final bool slim;

  @override
  Widget build(BuildContext context) => KitGroup(children: [
        for (final s in model.sections) _row(context, s, model.progress(s)),
      ]);

  Widget _row(BuildContext context, SectionDef s, SectionProgress p) {
    final on = s.id == open;
    final under = slim || MediaQuery.textScalerOf(context).scale(16) > 21;
    final check = '${p.toCheck} to check';
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: on ? true : null,
        child: Ink(
          color: on ? C.tonal : null,
          child: InkWell(
            onTap: () => onOpen(s),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: IntrinsicHeight(
                child: Row(children: [
                  Container(
                      width: 4,
                      margin: const EdgeInsets.fromLTRB(12, 13, 14, 13),
                      decoration: BoxDecoration(color: _colours[s.id] ?? C.ink4, borderRadius: BorderRadius.circular(2))),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
                        Text(s.title, style: TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w600, color: on ? C.tonalInk : C.ink)),
                        Text.rich(
                          TextSpan(text: progressWords(s, p), children: [
                            if (under && p.toCheck > 0) TextSpan(text: ' · $check', style: const TextStyle(color: C.warn, fontWeight: FontWeight.w600)),
                          ]),
                          style: const TextStyle(fontSize: 13.5, color: C.ink4),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (p.toCheck > 0 && !under) DotWord(check, C.warn) else ProgressRing(p),
                  SizedBox(width: slim ? 14 : 8),
                  if (!slim) const Padding(padding: EdgeInsets.only(right: 10), child: rowArrow),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The card on top of a section on a phone; a tap shows the list of sections.
class SectionSwitcher extends StatelessWidget {
  const SectionSwitcher({super.key, required this.model, required this.section, required this.onOpen});
  final RecordModel model;
  final SectionDef section;
  final ValueChanged<SectionDef> onOpen;

  @override
  Widget build(BuildContext context) {
    final p = model.progress(section);
    return KitGroup(children: [
      KitRow(
        leading: ProgressRing(p),
        title: section.title,
        detail: [progressWords(section, p), if (p.toCheck > 0) '${p.toCheck} to check'].join(' · '),
        trailing: const Icon(Icons.keyboard_arrow_down, color: C.ink3),
        onTap: () async {
          final s = await kitSheet<SectionDef>(context,
              builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const KitSheetTitle('Sections'),
                    SectionList(model: model, open: section.id, onOpen: (s) => Navigator.pop(c, s)),
                  ]));
          if (s != null) onOpen(s);
        },
      ),
    ]);
  }
}

String _score(Object? v) => filled(v) ? '$v' : '–';

/// The scores that are asked for most, side by side.
class ScoreStats extends StatelessWidget {
  const ScoreStats({super.key, required this.model, required this.onTap});
  final RecordModel model;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = model.data;
    return Semantics(
      button: true,
      hint: 'Shows every score',
      child: KitStats([
        ('EuroSCORE II', _score(d['euroscore2']), filled(d['euroscore2']) ? '%' : ''),
        ('SYNTAX', _score(d['syntax_score']), ''),
        ('BMI', _score(d['bmi']), ''),
        ('CrCl', _score(d['crcl']), ''),
      ], onTap: onTap),
    );
  }
}

/// Every score, what it is worked out from, and what is still missing for it. Returns the section to open, or 'syntax'.
Future<String?> showScores(BuildContext context, RecordModel model) => kitSheet<String>(context, builder: (c) {
      final d = model.data, record = model.record, missing = model.missingForEuroScore;
      final lesions = (d['syntax'] as List?)?.length ?? 0;
      String need(List<String> keys) {
        final gaps = [for (final k in keys) if (!filled(d[k])) nameAndUnit(Fields.byKey[k]!).$1.toLowerCase()];
        return gaps.isEmpty ? '' : 'Needs ${gaps.join(', ')}';
      }

      Widget row(String title, Object? value, String unit, String words, {String? goes}) => KitRow(
            title: title,
            detail: words.isEmpty ? null : words,
            onTap: goes == null ? null : () => Navigator.pop(c, goes),
            trailing: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
              Text(filled(value) ? '$value$unit' : '–',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: filled(value) ? C.blue : C.ink4, fontFeatures: tabular)),
              if (goes != null) rowArrow,
            ]),
          );
      final body = need(const ['height_cm', 'weight_kg']);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const KitSheetTitle('Scores'),
        row('EuroSCORE II', d['euroscore2'], '%',
            missing.isEmpty ? 'Chance of dying in hospital' : need(missing),
            goes: missing.isEmpty ? null : Fields.byKey[missing.first]!.section),
        const Divider(height: 1, color: C.divider),
        row('SYNTAX score', d['syntax_score'], '',
            [if (lesions > 0) lesions == 1 ? '1 lesion' : '$lesions lesions', if (filled(d['syntax_category'])) '${d['syntax_category']}', if (lesions == 0) 'Open the calculator'].join(' · '),
            goes: 'syntax'),
        const Divider(height: 1, color: C.divider),
        row('BMI', d['bmi'], '', body.isEmpty ? '${d['weight_kg']} kg, ${d['height_cm']} cm' : body, goes: body.isEmpty ? null : 'risk'),
        const Divider(height: 1, color: C.divider),
        row('Body surface area', d['bsa'], ' m²', body.isEmpty ? 'Mosteller' : body, goes: body.isEmpty ? null : 'risk'),
        const Divider(height: 1, color: C.divider),
        row('Creatinine clearance', d['crcl'], ' mL/min', filled(d['crcl']) ? 'Cockcroft-Gault' : need(const ['age', 'sex', 'weight_kg', 'creatinine'])),
        if (filled(d['ttr'])) ...[const Divider(height: 1, color: C.divider), row('Time in INR range', d['ttr'], '%', 'Rosendaal', goes: 'ac')],
        KitNote(Icons.person_outline, 'Created by ${record.createdBy ?? 'nobody known'}. Last change by ${record.updatedBy ?? 'nobody known'}.'),
      ]);
    });
