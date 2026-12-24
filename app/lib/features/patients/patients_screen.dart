import 'package:flutter/material.dart';

import '../../data/auto_backup.dart';
import '../../domain/domain.dart';
import '../../fields.dart';
import '../../screens/backup.dart';
import '../../screens/record.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show fmtDate, isPhone, toast;
import '../../widgets/kit.dart';
import '../exports/exports_screen.dart';
import '../followups/followups_screen.dart';
import '../new_patient/new_patient_screen.dart';
import 'patients_model.dart';

/// The first tab: every patient this person may see, with search and filters. Everything scrolls together, so a phone
/// shows mostly patients; on a tablet the column names stay in sight.
class PatientsScreen extends StatefulWidget {
  const PatientsScreen({super.key, required this.person, required this.model});
  final Person person;

  /// Belongs to the shell, which shows its count on the tab.
  final PatientsModel model;
  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen> {
  late final _search = TextEditingController(text: model.query);
  PatientsModel get model => widget.model;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<T?> _push<T>(Widget screen) async {
    final answer = await Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => screen));
    await model.load();
    return answer;
  }

  Future<void> _open(CaseRecord r) async {
    final deleted = await _push<CaseRecord>(RecordScreen(record: r, person: widget.person));
    if (deleted != null && mounted) toast(context, 'Record deleted', action: 'Undo', onAction: () => model.undoDelete(deleted));
  }

  Future<void> _add() async {
    final made = await _push<CaseRecord>(NewPatientScreen(person: widget.person));
    if (made != null && mounted) await _open(made);
  }

  Future<void> _backUp() async {
    if (!AutoBackup.i.on) {
      await Backup.setupAuto(context, widget.person);
    } else {
      final ok = await AutoBackup.i.run(force: true);
      if (mounted) toast(context, ok ? 'Backed up.' : (AutoBackup.i.error ?? 'Backup failed.'));
    }
    await model.load();
  }

  void _only(PatientFilter f) {
    _search.clear();
    model.showOnly(f);
  }

  Future<void> _do(HomeAction a) async {
    switch (a) {
      case HomeAction.add:
        await _add();
      case HomeAction.followups:
        await _push<void>(FollowupsScreen(person: widget.person));
      case HomeAction.export:
        await _push<void>(ExportsScreen(person: widget.person));
      case HomeAction.backup:
        await _backUp();
      case HomeAction.showDue:
        _only(PatientFilter.followup);
      case HomeAction.showUnchecked:
        _only(PatientFilter.check);
    }
  }

  static const _actions = {
    HomeAction.add: (Icons.add, 'New patient'),
    HomeAction.followups: (Icons.event_note_outlined, 'Follow-ups'),
    HomeAction.export: (Icons.ios_share, 'Export data'),
    HomeAction.backup: (Icons.cloud_upload_outlined, 'Back up now'),
    HomeAction.showDue: (Icons.event_busy_outlined, 'Show follow-ups due'),
    HomeAction.showUnchecked: (Icons.fact_check_outlined, 'Show records needing checking'),
  };

  @override
  Widget build(BuildContext context) => KitTheme(
        child: ListenableBuilder(
          listenable: model,
          builder: (context, _) => LayoutBuilder(builder: (context, box) {
            final side = isPhone(context) ? 16.0 : 32.0;
            final table = box.maxWidth - side * 2 >= 760;
            final shown = model.shown;
            Widget part(Widget sliver) => SliverPadding(padding: EdgeInsets.symmetric(horizontal: side), sliver: sliver);
            return CustomScrollView(slivers: [
              part(SliverList.list(children: _top(phone: isPhone(context)))),
              SliverToBoxAdapter(child: _Filters(model: model, side: side)),
              const SliverToBoxAdapter(child: SizedBox(height: 14)),
              if (model.loading)
                const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
              else if (model.failed)
                part(SliverToBoxAdapter(child: _Notice(title: 'The patients could not be read', text: 'Nothing is lost. Try once more.', button: 'Try again', onTap: model.load)))
              else if (model.total == 0)
                part(SliverToBoxAdapter(
                    child: _Notice(
                        icon: Icons.person_add_alt_1_outlined,
                        title: 'No patients yet',
                        text: 'Add your first patient. Everything saves by itself as you type.',
                        button: 'New patient',
                        onTap: _add)))
              else if (shown.isEmpty)
                part(SliverToBoxAdapter(
                    child: _Notice(
                        title: 'No patients match', text: 'Try another word or filter.', button: 'Show all patients', onTap: () => _only(PatientFilter.all))))
              else ...[
                if (table) part(PinnedHeaderSliver(child: _Columns(wide: box.maxWidth > 1000))),
                part(KitSliverGroup(
                  joined: table,
                  count: shown.length,
                  row: (context, i) => table
                      ? _TableRow(shown[i], wide: box.maxWidth > 1000, onTap: () => _open(shown[i]))
                      : _Card(shown[i], onTap: () => _open(shown[i])),
                )),
              ],
              SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
            ]);
          }),
        ),
      );

  List<Widget> _top({required bool phone}) {
    final search = TextField(
      controller: _search,
      onChanged: model.search,
      style: const TextStyle(fontSize: 16, color: C.ink),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: phone ? 'Search patients or actions' : 'Search patients, notes, surgeon, or type an action like “export”',
        prefixIcon: const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.search, color: C.ink4)),
        suffixIcon: model.query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close),
                onPressed: () {
                  _search.clear();
                  model.search('');
                }),
        border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(28))),
        enabledBorder: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(28)), borderSide: BorderSide(color: C.borderStrong)),
        focusedBorder: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(28)), borderSide: BorderSide(color: C.blue, width: 2)),
      ),
    );
    final add = FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add, size: 22), label: const Text('New patient'));
    return [
      SizedBox(height: phone ? 16 : 28),
      Semantics(
          header: true,
          child: const Text('Patients', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -.3, height: 1.2, color: C.ink))),
      const SizedBox(height: 2),
      Text(
          model.total == 0
              ? 'Stored encrypted on this device'
              : '${model.total} ${model.total == 1 ? 'patient' : 'patients'}, stored encrypted on this device',
          style: const TextStyle(fontSize: 14.5, color: C.ink4, fontFeatures: tabular)),
      if (model.total > 0) ...[
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, children: [
          _Shortcut(Icons.event_note_outlined, 'Follow-ups', count: model.dueSoon, onTap: () => _do(HomeAction.followups)),
          _Shortcut(Icons.ios_share, 'Export', onTap: () => _do(HomeAction.export)),
        ]),
      ],
      const SizedBox(height: 14),
      if (phone) ...[search, const SizedBox(height: 10), add] else Row(spacing: 12, children: [Expanded(child: search), add]),
      if (model.actions.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            for (final a in model.actions) SoftButton(small: true, icon: _actions[a]!.$1, label: _actions[a]!.$2, onPressed: () => _do(a)),
          ]),
        ),
      if (model.backupKnown && model.total > 0) _BackupReminder(last: model.lastBackup, onFix: () async {
        await Backup.setupAuto(context, widget.person);
        await model.load();
      }),
      const SizedBox(height: 16),
    ];
  }
}

/// One line of filters that runs off the edge of the screen, so it is seen that there are more.
class _Filters extends StatelessWidget {
  const _Filters({required this.model, required this.side});
  final PatientsModel model;
  final double side;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: side),
        child: Row(spacing: 8, children: [
          for (final f in PatientFilter.values)
            KitPill(f.title, count: f == PatientFilter.all || model.loading ? null : model.count(f), on: model.filter == f, onTap: () => model.show(f)),
        ]),
      );
}

/// An everyday place to go, with how much waits there.
class _Shortcut extends StatelessWidget {
  const _Shortcut(this.icon, this.label, {this.count = 0, required this.onTap});
  final IconData icon;
  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Material(
          color: C.surface,
          shape: StadiumBorder(side: BorderSide(color: count > 0 ? C.blue : C.borderStrong)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 21, color: C.blue),
                  const SizedBox(width: 9),
                  Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
                  if (count > 0) ...[
                    const SizedBox(width: 9),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: const ShapeDecoration(color: C.blue, shape: StadiumBorder()),
                      child: Text('$count', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      );
}

Widget _status(CaseRecord r) => DotWord(
    r.statusLabel,
    switch (r.status) {
      CaseStatus.check => C.amberInk,
      CaseStatus.complete => C.greenInk,
      CaseStatus.followup => C.blueDark,
      _ => C.ink3,
    });

const _nameStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink, height: 1.3);
String _name(CaseRecord r) => r.name.isEmpty ? 'No name yet' : r.name;

/// One patient on a phone.
class _Card extends StatelessWidget {
  const _Card(this.record, {required this.onTap});
  final CaseRecord record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = record.data;
    final who = [record.mrn, [d['age'], d['sex']].where(filled).join(' ')].where(filled).join(' · ');
    final what = [record.procedure, if (record.surgeryDate.isNotEmpty) fmtDate(record.surgeryDate)].where(filled).join(' · ');
    const small = TextStyle(fontSize: 14, color: C.ink4, height: 1.4, fontFeatures: tabular);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 13, 10, 13),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_name(record), style: record.name.isEmpty ? _nameStyle.copyWith(color: C.ink4) : _nameStyle),
                if (who.isNotEmpty) Text(who, style: small),
                if (what.isNotEmpty) Text(what, style: small.copyWith(color: C.ink2)),
                const SizedBox(height: 6),
                Wrap(spacing: 14, runSpacing: 2, children: [
                  _status(record),
                  if (d['euroscore2'] != null) Text('EuroSCORE II ${d['euroscore2']}%', style: small.copyWith(fontSize: 13)),
                ]),
              ]),
            ),
            const SizedBox(width: 6),
            rowArrow,
          ]),
        ),
      ),
    );
  }
}

/// The widths shared by the column names and the rows of the tablet's table.
class _Line extends StatelessWidget {
  const _Line({required this.wide, required this.mrn, required this.name, required this.age, required this.procedure, required this.date, required this.score, required this.status});
  final bool wide;
  final Widget mrn, name, age, procedure, date, score, status;

  @override
  Widget build(BuildContext context) => Row(children: [
        SizedBox(width: 112, child: mrn),
        Expanded(flex: 3, child: name),
        if (wide) SizedBox(width: 84, child: age),
        Expanded(flex: 4, child: procedure),
        const SizedBox(width: 12),
        SizedBox(width: 112, child: date),
        if (wide) SizedBox(width: 100, child: score),
        const SizedBox(width: 24),
        SizedBox(width: 160, child: status),
      ]);
}

class _Columns extends StatelessWidget {
  const _Columns({required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context) {
    Widget t(String s, [TextAlign a = TextAlign.left]) =>
        Text(s, textAlign: a, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink3));
    // The ground behind the round corners hides the rows that pass under it.
    return ColoredBox(
      color: C.bg,
      child: Container(
        constraints: const BoxConstraints(minHeight: 46),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        decoration: const BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
        child: _Line(
            wide: wide,
            mrn: t('MR No.'),
            name: t('Patient'),
            age: t('Age / Sex'),
            procedure: t('Procedure'),
            date: t('Surgery date'),
            score: t('EuroSCORE II', TextAlign.right),
            status: t('Status')),
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow(this.record, {required this.wide, required this.onTap});
  final CaseRecord record;
  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = record.data;
    Widget t(String s, {Color color = C.ink2, TextAlign align = TextAlign.left}) => Text(s.isEmpty ? '—' : s,
        textAlign: align, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: color, fontFeatures: tabular));
    final sex = '${d['sex'] ?? ''}';
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 62),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: _Line(
              wide: wide,
              mrn: t(record.mrn, color: C.ink4),
              name: Text(_name(record),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: record.name.isEmpty ? _nameStyle.copyWith(color: C.ink4) : _nameStyle),
              age: t([d['age'], if (sex.isNotEmpty) sex[0]].where(filled).join(' ')),
              procedure: t([record.procedure, d['procedure_details']].where(filled).join(' · ')),
              date: t(record.surgeryDate.isEmpty ? '' : fmtDate(record.surgeryDate)),
              score: t(d['euroscore2'] == null ? '' : '${d['euroscore2']}%', color: C.ink, align: TextAlign.right),
              status: _status(record),
            ),
          ),
        ),
      ),
    );
  }
}

/// In place of the list: what is so, and the one thing to do.
class _Notice extends StatelessWidget {
  const _Notice({this.icon, required this.title, required this.text, required this.button, required this.onTap});
  final IconData? icon;
  final String title, text, button;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Column(children: [
          if (icon != null)
            Container(
              width: 72,
              height: 72,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: const BoxDecoration(color: C.tonal, shape: BoxShape.circle),
              child: Icon(icon, color: C.blue, size: 34),
            ),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 6),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: C.ink3, height: 1.45)),
          const SizedBox(height: 18),
          SoftButton(label: button, onPressed: onTap),
        ]),
      );
}

/// Shown while nothing backs the records up, or when the automatic backup fails.
class _BackupReminder extends StatelessWidget {
  const _BackupReminder({required this.last, required this.onFix});
  final DateTime? last;
  final VoidCallback onFix;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AutoBackup.i,
        builder: (context, _) {
          final auto = AutoBackup.i, failed = auto.on && auto.error != null;
          final old = last == null || DateTime.now().difference(last!).inHours >= 24;
          if (!failed && (auto.on || (!old && auto.error == null))) return const SizedBox.shrink();
          final when = auto.last ?? last;
          return Semantics(
            liveRegion: true,
            child: KitCaution(
              title: failed ? 'Automatic backup could not save' : (when == null ? 'Records are not backed up' : 'Last backup ${backupAge(when)}'),
              text: failed
                  ? 'New records are not protected until this is fixed.'
                  : 'Turn on automatic backup, so this happens by itself. It takes one minute, once.',
              action: SoftButton(small: true, label: failed ? 'Fix backup' : 'Turn on', onPressed: onFix),
            ),
          );
        },
      );
}
