import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ai/ui/ai_kit.dart' show AiOption;
import '../../data/analysis.dart';
import '../../data/filters.dart';
import '../../data/share_files.dart';
import '../../domain/domain.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show toast;
import '../../widgets/kit.dart';
import '../exports/exports_screen.dart';
import 'charts.dart';
import 'explore_model.dart';
import 'search_picker.dart';

/// Tables and charts of the group. The numbers are the same on the screen and in every shared file.
class AnalysisView extends StatelessWidget {
  const AnalysisView({super.key, required this.model, required this.person, required this.onBack});
  final ExploreModel model;
  final Person person;
  final VoidCallback onBack;

  Future<void> _variables(BuildContext context) async {
    final keys = await pickFromList<String>(context,
        title: 'Choose variables',
        hint: 'Search any field',
        sections: fieldSections(filterableKeys().where((k) => kindOf(k) == Kind.number || kindOf(k) == Kind.choice), kinds: false),
        chosen: model.variables,
        usual: defaultVariables);
    if (keys != null) model.setVariables(keys);
  }

  Future<void> _split(BuildContext context, {required bool outcome}) async {
    final keys = await pickFromList<String?>(context, title: 'Split the group by', hint: 'For example pump, diabetes, age', sections: {
      if (outcome) 'Together': [(value: null, label: 'Do not split', detail: 'The whole group')],
      if (!outcome && model.groups.isNotEmpty)
        'Saved groups': [for (final g in model.groups) (value: 'cohort:${g.id}', label: g.name, detail: 'Against everyone else')],
      ...fieldSections(splitKeys(), kinds: false),
    });
    if (keys == null) return;
    outcome ? model.setOutcomeSplit(keys.single) : model.setSplit(keys.single!);
  }

  Future<void> _share(BuildContext context) async {
    final how = await kitSheet<String>(context, builder: (c) {
      Widget row(String value, IconData icon, String title, String detail) =>
          KitRow(leading: Icon(icon, color: C.ink3), title: title, detail: detail, trailing: rowArrow, onTap: () => Navigator.pop(c, value));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const KitSheetTitle('Share'),
        row('pdf', Icons.picture_as_pdf_outlined, 'PDF report', 'This table, ready to print'),
        row('csv', Icons.table_view_outlined, 'CSV', 'This table, for Excel or SPSS'),
        row('copy', Icons.copy, 'Copy the table', 'Paste it into Excel or a chat'),
        row('patients', Icons.ios_share, 'Export the patients', 'A list of this group, as Excel, CSV or PDF'),
      ]);
    });
    if (how == null || !context.mounted) return;
    final a = model.analysis;
    if (a == null) return;
    try {
      switch (how) {
        case 'pdf':
          await shareBytes(await model.pdf(), model.fileName('pdf'), a.table.title);
          await model.shared('PDF');
        case 'csv':
          await shareBytes(model.csv(), model.fileName('csv'), a.table.title);
          await model.shared('CSV');
        case 'copy':
          await Clipboard.setData(ClipboardData(text: toTsv(a)));
          if (context.mounted) toast(context, 'Copied. Paste it into Excel or a chat.');
        case 'patients':
          await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
              builder: (_) => ExportsScreen(person: person, records: model.matches, groupLabel: model.query.describe())));
      }
    } catch (e) {
      debugPrint('Explore share: ${e.runtimeType}');
      if (context.mounted) toast(context, 'The file could not be made. Try again.');
    }
  }

  Future<void> _ask(BuildContext context) async {
    final question = await kitSheet<int>(context, plain: false, builder: (_) => _AskClaude(model));
    if (question == null) return;
    await Clipboard.setData(ClipboardData(text: model.textForClaude(question)));
    await model.sentToClaude(question);
    if (context.mounted) toast(context, 'Copied. Paste it into a new chat in Claude and send.');
    try {
      await launchUrl(Uri.parse('https://claude.ai/new'), mode: LaunchMode.externalApplication);
    } on PlatformException catch (_) {
      // No browser: the text is copied, and the message above says what to do.
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) => LayoutBuilder(builder: (context, box) {
          final side = box.maxWidth < 600 ? 16.0 : 28.0;
          final a = model.analysis, n = model.matches.length;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side - 16),
              child: KitBar(
                title: 'Analyse',
                subtitle: '${model.groupName} · $n ${n == 1 ? 'patient' : 'patients'}',
                onBack: onBack,
                action: a == null ? null : IconButton(onPressed: () => _share(context), icon: const Icon(Icons.ios_share), tooltip: 'Share'),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(side, 4, side, 10),
              child: Row(spacing: 8, children: [
                for (final m in AnalysisMode.values) KitPill(m.title, on: model.mode == m, onTap: () => model.setMode(m)),
              ]),
            ),
            Expanded(
              child: a == null
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Text('Nobody is in this group. Change the filters.',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 15.5, color: C.ink3)),
                      ),
                    )
                  : ListView(
                      key: ValueKey(model.mode),
                      padding: EdgeInsets.fromLTRB(side, 4, side, listEnd),
                      children: _content(context, a),
                    ),
            ),
            if (a != null)
              BottomActions(children: [SoftButton(label: 'Ask Claude about this group', onPressed: () => _ask(context))]),
          ]);
        }),
      );

  List<Widget> _content(BuildContext context, Analysis a) {
    const gap = SizedBox(height: 14);
    final variables = Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
          onPressed: () => _variables(context), icon: const Icon(Icons.tune), label: Text('Choose variables, ${model.variables.length} shown')),
    );
    Widget splitRow({required bool outcome}) => KitGroup(children: [
          KitRow(
              title: 'Split by',
              detail: model.splitName(outcome ? model.outcomeSplit : model.split),
              value: 'Change',
              onTap: () => _split(context, outcome: outcome)),
        ]);
    final words = [
      if (a.findings.isNotEmpty) ...[
        const KitHeading('In words'),
        KitGroup(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
              for (final f in a.findings) Text(f, style: const TextStyle(fontSize: 15, color: C.ink2, height: 1.5)),
            ]),
          ),
        ]),
      ],
    ];
    final notes = [for (final n in a.notes) KitNote(Icons.info_outline, n)];

    return switch (model.mode) {
      AnalysisMode.describe => [_DescribeTable(DescribeLine.of(a.table), patients: model.matches.length), ...notes, const SizedBox(height: 6), variables],
      AnalysisMode.compare => [
          splitRow(outcome: false),
          gap,
          if (a.table.rows.isNotEmpty) ResultTable(a.table),
          ...words,
          ...notes,
          const SizedBox(height: 6),
          variables,
        ],
      AnalysisMode.outcomes => [
          splitRow(outcome: true),
          gap,
          if (model.outcomeSplit != null)
            ResultTable(a.table)
          else if (a.rates.isNotEmpty)
            ChartCard(title: 'Complications', note: 'Dot: how often. Line: the likely range (95%).', child: RatesChart(a.rates)),
          if (a.table.rows.isEmpty) const KitNote(Icons.info_outline, 'No outcome is recorded for this group yet.'),
          ...notes,
        ],
      AnalysisMode.trends => [
          if (a.table.rows.isEmpty)
            const KitNote(Icons.info_outline, 'No operation date is recorded for this group yet.')
          else ...[
            ChartCard(title: 'Operations per year', child: BarsChart.years([for (final r in a.table.rows) ('${r[0]}', r[1] as int)])),
            gap,
            ResultTable(a.table),
            ...notes,
          ],
        ],
      AnalysisMode.risk => [
          ChartCard(
              title: 'Deaths, expected and seen',
              note: 'Before leaving hospital, by EuroSCORE II',
              legend: BarsChart.riskLegend,
              child: BarsChart.risk(a.bands)),
          ...words,
          gap,
          ResultTable(a.table),
          ...notes,
        ],
    };
  }
}

/// Table 1: one line for each variable.
class _DescribeTable extends StatelessWidget {
  const _DescribeTable(this.lines, {required this.patients});
  final List<DescribeLine> lines;
  final int patients;

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink3);
    const small = TextStyle(fontSize: 13, color: C.ink4, height: 1.4, fontFeatures: tabular);
    const value = TextStyle(fontSize: 15, height: 1.35, fontFeatures: tabular);
    Widget row(Widget a, Widget? b) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [Expanded(child: a), if (b != null) b]),
        );
    return KitGroup(children: [
      row(Text('$patients ${patients == 1 ? 'patient' : 'patients'}', style: head), const Text('Result', style: head)),
      for (final l in lines)
        MergeSemantics(
          child: Column(children: [
            row(
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, height: 1.35)),
                if (l.missing > 0) Text('${l.missing} missing', style: small),
              ]),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (final (i, v) in l.values.indexed) Text(v, style: i == 0 ? value : small),
              ]),
            ),
            for (final (name, count) in l.answers)
              Padding(
                padding: const EdgeInsets.fromLTRB(30, 0, 16, 8),
                child: Row(spacing: 12, children: [
                  Expanded(child: Text(name, style: const TextStyle(fontSize: 14.5, color: C.ink3))),
                  Text(count, style: value.copyWith(fontSize: 14.5)),
                ]),
              ),
          ]),
        ),
    ]);
  }
}

class _AskClaude extends StatefulWidget {
  const _AskClaude(this.model);
  final ExploreModel model;
  @override
  State<_AskClaude> createState() => _AskClaudeState();
}

class _AskClaudeState extends State<_AskClaude> {
  int question = 0;

  @override
  Widget build(BuildContext context) {
    final n = widget.model.matches.length;
    return KitSheetBody(
      footer: FilledButton.icon(onPressed: () => Navigator.pop(context, question), icon: const Icon(Icons.copy), label: const Text('Copy for Claude')),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const KitSheetTitle('Ask Claude about this group'),
        Text(
            '$n ${n == 1 ? 'patient' : 'patients'}, ${widget.model.variables.length} variables and the outcomes. Names, MR numbers, phones and guardians are '
            'removed; patients become case codes.',
            style: const TextStyle(fontSize: 14.5, color: C.ink3, height: 1.45)),
        const SizedBox(height: 6),
        for (final (i, q) in ExploreModel.questions.indexed)
          AiOption(title: q.title, detail: q.note, selected: question == i, onTap: () => setState(() => question = i)),
      ]),
    );
  }
}
