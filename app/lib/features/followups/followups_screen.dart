import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/services.dart';
import '../../data/reports.dart' show niceDate;
import '../../domain/domain.dart';
import '../record/record_screen.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show isoDate, toast;
import '../../widgets/kit.dart';
import 'followups_model.dart';

const _names = {FollowupGroup.overdue: 'Overdue', FollowupGroup.week: 'This week', FollowupGroup.later: 'Later'};

/// From this width the three groups stand side by side.
const _sideBySide = 1000.0;

/// Who needs reviewing. Tap a patient to open the Follow-up section of their record.
class FollowupsScreen extends StatefulWidget {
  const FollowupsScreen({super.key, required this.person});
  final Person person;
  @override
  State<FollowupsScreen> createState() => _FollowupsScreenState();
}

class _FollowupsScreenState extends State<FollowupsScreen> with UsesServices {
  late final model = FollowupsModel(app.patients, widget.person);

  @override
  void initState() {
    super.initState();
    model.load();
  }

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> _open(FollowupItem i) async {
    final deleted = await Navigator.of(context).push<CaseRecord>(
        MaterialPageRoute(builder: (_) => RecordScreen(record: i.record, person: widget.person, startSection: 'fu')));
    await model.load();
    if (deleted != null && mounted) toast(context, 'Record deleted', action: 'Undo', onAction: () => model.undoDelete(deleted));
  }

  @override
  Widget build(BuildContext context) => KitTheme(
        child: Scaffold(
          backgroundColor: C.bg,
          body: SafeArea(
            bottom: false,
            child: ListenableBuilder(
              listenable: model,
              builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                KitBar(title: 'Follow-ups', onBack: () => Navigator.pop(context)),
                Expanded(child: _body(context)),
              ]),
            ),
          ),
        ),
      );

  Widget _body(BuildContext context) {
    if (model.loading) return const Center(child: CircularProgressIndicator());
    if (model.failed) return _Failed(onRetry: model.load);
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth >= _sideBySide) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
            for (final g in FollowupGroup.values)
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  KitHeading('${_names[g]} · ${model.of(g).length}'),
                  Expanded(child: _GroupList(group: g, items: model.of(g), onOpen: _open, note: g == FollowupGroup.later)),
                ]),
              ),
          ]),
        );
      }
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: KitSegments(
                label: 'Which follow-ups',
                choices: {for (final g in FollowupGroup.values) g: '${_names[g]} · ${model.of(g).length}'},
                value: model.selected,
                onChanged: model.select,
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _GroupList(key: ValueKey(model.selected), group: model.selected, items: model.of(model.selected), onOpen: _open, note: true),
              ),
            ),
          ]),
        ),
      );
    });
  }
}

class _GroupList extends StatelessWidget {
  const _GroupList({super.key, required this.group, required this.items, required this.onOpen, required this.note});
  final FollowupGroup group;
  final List<FollowupItem> items;
  final ValueChanged<FollowupItem> onOpen;
  final bool note;

  @override
  Widget build(BuildContext context) => CustomScrollView(slivers: [
        if (items.isEmpty)
          SliverToBoxAdapter(child: _Empty(group))
        else
          KitSliverGroup(count: items.length, row: (context, i) => _Row(items[i], onTap: () => onOpen(items[i]))),
        if (note)
          const SliverToBoxAdapter(
            child: KitNote(
                Icons.event_repeat_outlined,
                'Reviews are due 30 days, 6 months and 1 year after surgery, then every year, for patients discharged alive. '
                'Enter the visit date in the Follow-up section and the next review appears here by itself.'),
          ),
        SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
      ]);
}

class _Row extends StatelessWidget {
  const _Row(this.item, {required this.onTap});
  final FollowupItem item;
  final VoidCallback onTap;

  /// A date is not split between two lines.
  static String _together(String s) => s.replaceAll(' ', '\u00A0');

  /// The year only when the days don't make it plain.
  String _dueDate() {
    final date = niceDate(isoDate(item.due.due));
    return _together(item.daysLeft.abs() < 300 ? date.substring(0, date.length - 5) : date);
  }

  @override
  Widget build(BuildContext context) {
    final r = item.record, d = item.daysLeft;
    final (timing, color) = switch (d) {
      < 0 => ('${-d} ${d == -1 ? 'day' : 'days'} late', C.red),
      0 => ('Due today', C.warn),
      1 => ('Due tomorrow', C.warn),
      <= 7 => ('Due in $d days', C.warn),
      _ => ('Due in $d days', C.ink3),
    };
    final phone = (r.data['phone'] ?? '').toString().trim();
    return KitRow(
      title: r.name.isEmpty ? 'No name' : r.name,
      detail: [r.mrn, r.procedure, if (r.surgeryDate.isNotEmpty) _together('operated ${niceDate(r.surgeryDate)}')].where((e) => e.isNotEmpty).join(' · '),
      detailWidget: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: KitStatus(timing, color: color, more: '${item.due.label}, ${_dueDate()}'),
      ),
      trailing: phone.isEmpty
          ? rowArrow
          : IconButton(
              tooltip: 'Call ${r.name.isEmpty ? 'patient' : r.name}',
              style: IconButton.styleFrom(backgroundColor: C.tonal, foregroundColor: C.tonalInk, minimumSize: const Size(48, 48)),
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)),
              icon: const Icon(Icons.call_outlined, size: 22),
            ),
      onTap: onTap,
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.group);
  final FollowupGroup group;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
        child: Column(children: [
          const Icon(Icons.event_available_outlined, size: 36, color: C.ink4),
          const SizedBox(height: 10),
          Text(
            switch (group) {
              FollowupGroup.overdue => 'No overdue follow-ups.',
              FollowupGroup.week => 'Nothing due this week.',
              FollowupGroup.later => 'No later follow-ups yet. Patients appear here once they are discharged alive.',
            },
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, color: C.ink3, height: 1.45),
          ),
        ]),
      );
}

class _Failed extends StatelessWidget {
  const _Failed({required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('The follow-ups could not be read. Your records have not been changed.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.ink2, height: 1.45)),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
          ]),
        ),
      );
}
