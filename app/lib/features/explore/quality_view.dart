import 'package:flutter/material.dart';

import '../../domain/domain.dart';
import '../../fields.dart';
import '../record/record_screen.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import 'explore_model.dart';

/// Things to fix in the records of the group, and how full they are.
class QualityView extends StatelessWidget {
  const QualityView({super.key, required this.model, required this.person, required this.onBack});
  final ExploreModel model;
  final Person person;
  final VoidCallback onBack;

  static const _about = {
    'odd': 'Values outside the usual range, or that contradict each other. They stay as they are until you change them.',
    'missing': 'What research needs for every operation: the EuroSCORE II answers, LVEF, creatinine and the outcome.',
    'unchecked': 'Values from a scan or an import that nobody has confirmed yet.',
  };

  Future<void> _fix(BuildContext context, CaseRecord r, String key) async {
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
        builder: (_) => RecordScreen(record: r, person: person, startSection: Fields.byKey[key]?.section ?? (key == '_icu' ? 'icu' : null))));
    await model.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) => LayoutBuilder(builder: (context, box) {
          final side = box.maxWidth < 600 ? 16.0 : 28.0;
          final full = model.completeness, shown = model.issuesShown, n = model.matches.length;
          Widget one(Widget w) => SliverPadding(padding: EdgeInsets.symmetric(horizontal: side), sliver: SliverToBoxAdapter(child: w));
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side - 16),
              child: KitBar(title: 'Data quality', subtitle: '${model.groupName} · $n ${n == 1 ? 'patient' : 'patients'}', onBack: onBack),
            ),
            Expanded(
              child: CustomScrollView(slivers: [
                one(Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 14),
                  child: KitSegments<String>(
                    label: 'Kind of problem',
                    choices: {for (final k in ExploreModel.issueKinds.entries) k.key: '${k.value} ${model.issueCount(k.key)}'},
                    value: model.issueKind,
                    onChanged: model.showIssues,
                  ),
                )),
                if (full.all != null)
                  one(Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: KitGroup(children: [
                      KitRow(
                        leading: SizedBox.square(
                          dimension: 26,
                          child: CircularProgressIndicator(value: full.all! / 100, strokeWidth: 4, backgroundColor: C.track, color: C.blue),
                        ),
                        title: 'The records are ${full.all}% filled in',
                        detail: 'See it for each section',
                        trailing: rowArrow,
                        onTap: () => kitSheet<void>(context, builder: (_) => _Sections(full.sections)),
                      ),
                    ]),
                  )),
                if (shown.isEmpty)
                  one(const Padding(
                    padding: EdgeInsets.symmetric(vertical: 56),
                    child: Column(spacing: 10, children: [
                      Icon(Icons.check_circle_outline, size: 40, color: C.greenInk),
                      Text('Nothing to fix here', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    ]),
                  ))
                else
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    sliver: KitSliverGroup(
                      count: shown.length,
                      row: (context, i) {
                        final (r, issue) = shown[i];
                        return KitRow(
                          title: r.name.isEmpty ? (r.mrn.isEmpty ? 'No name' : 'MR ${r.mrn}') : r.name,
                          detail: issue.message,
                          value: 'Fix',
                          onTap: () => _fix(context, r, issue.key),
                        );
                      },
                    ),
                  ),
                one(KitNote(Icons.info_outline, _about[model.issueKind]!)),
                SliverToBoxAdapter(child: SizedBox(height: listEnd + MediaQuery.paddingOf(context).bottom)),
              ]),
            ),
          ]);
        }),
      );
}

class _Sections extends StatelessWidget {
  const _Sections(this.sections);
  final List<(String, int)> sections;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const KitSheetTitle('How full each section is'),
        const Text('Only sections that belong to a patient’s operation count.', style: TextStyle(fontSize: 14, color: C.ink3)),
        const SizedBox(height: 16),
        for (final (name, percent) in sections)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: MergeSemantics(
              child: Column(spacing: 6, children: [
                Row(spacing: 12, children: [
                  Expanded(child: Text(name, style: const TextStyle(fontSize: 15, color: C.ink2))),
                  Text('$percent%', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, fontFeatures: tabular)),
                ]),
                ExcludeSemantics(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(value: percent / 100, minHeight: 6, backgroundColor: C.track, color: C.blue),
                  ),
                ),
              ]),
            ),
          ),
      ]);
}
