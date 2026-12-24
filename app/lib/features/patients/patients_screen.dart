import 'package:flutter/material.dart';

import '../../data/auto_backup.dart';
import '../../domain/domain.dart';
import '../../fields.dart';
import '../../screens/record.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show fmtDate, isPhone, toast;
import '../../widgets/floating_dock.dart' show FloatingDock;
import '../../widgets/kit.dart';
import '../backup/backup_model.dart' show backupAge;
import '../backup/backup_pages.dart';
import '../exports/exports_screen.dart';
import '../followups/followups_screen.dart';
import '../new_patient/new_patient_screen.dart';
import 'patients_model.dart';

/// The first tab: every patient this person may see, with search and filters. Everything scrolls together, so a phone
/// shows mostly patients; on a tablet the column names stay in sight.
class PatientsScreen extends StatefulWidget {
  const PatientsScreen({super.key, required this.person, required this.model, required this.onSettings, this.compact = false});
  final Person person;

  /// Belongs to the shell, which shows its count on the tab.
  final PatientsModel model;
  final VoidCallback onSettings;

  /// Phone: the tabs are shrunk while scrolling, and so is the button for a new patient.
  final bool compact;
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
      await openTurnOnBackup(context, widget.person);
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
      case HomeAction.restore:
        widget.onSettings();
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
    HomeAction.restore: (Icons.settings_backup_restore, 'Backup and restore'),
    HomeAction.showDue: (Icons.event_busy_outlined, 'Show follow-ups due'),
    HomeAction.showUnchecked: (Icons.fact_check_outlined, 'Show records needing checking'),
  };

  Future<void> _restore() async {
    if (await openRestore(context, widget.person)) await model.load();
  }

  @override
  Widget build(BuildContext context) => KitTheme(
        child: ListenableBuilder(
          listenable: model,
          builder: (context, _) {
            final phone = isPhone(context);
            return Stack(children: [
              LayoutBuilder(builder: (context, box) => _list(phone: phone, width: box.maxWidth)),
              if (phone && model.total > 0)
                Positioned(
                  right: 16,
                  // Above the open tabs; beside them when they are shrunk.
                  bottom: MediaQuery.paddingOf(context).bottom - (widget.compact ? FloatingDock.height : -10),
                  child: _AddButton(compact: widget.compact, onTap: _add),
                ),
            ]);
          },
        ),
      );

  Widget _list({required bool phone, required double width}) {
    final side = phone ? 16.0 : 28.0;
    final table = width - side * 2 >= 700;
    final shown = model.shown, actions = model.actions;
    Widget part(Widget sliver) => SliverPadding(padding: EdgeInsets.symmetric(horizontal: side), sliver: sliver);
    Widget one(Widget child) => part(SliverToBoxAdapter(child: child));

    final Widget patients;
    if (model.loading) {
      patients = const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.only(top: 80), child: Center(child: CircularProgressIndicator())));
    } else if (model.failed) {
      patients = SliverToBoxAdapter(
          child: _Notice(title: 'The patients could not be read', text: 'Nothing is lost. Try once more.', button: 'Try again', onTap: model.load));
    } else if (model.total == 0) {
      patients = SliverToBoxAdapter(child: _FirstPatient(onAdd: _add, onRestore: _restore));
    } else if (shown.isEmpty) {
      final q = model.query.trim();
      patients = SliverToBoxAdapter(
          child: _Notice(
              title: 'No patients match',
              text: q.isEmpty
                  ? 'Nobody in “${model.filter.title}” now.'
                  : model.filter == PatientFilter.all
                      ? 'Nothing for “$q”.'
                      : 'Nothing for “$q” in ${model.filter.title}.',
              button: 'Show all patients',
              onTap: () => _only(PatientFilter.all)));
    } else {
      patients = KitSliverGroup(
        joined: table && actions.isEmpty,
        count: shown.length,
        row: (context, i) => table && actions.isEmpty
            ? _TableRow(shown[i], wide: width > 960, onTap: () => _open(shown[i]))
            : _Card(shown[i], onTap: () => _open(shown[i])),
      );
    }
    final found = [
      if (shown.isNotEmpty) const SliverToBoxAdapter(child: KitHeading('Patients')),
      patients,
    ];
    final things = SliverList.list(children: [const KitHeading('Actions'), KitGroup(children: [for (final a in actions) _actionRow(a)])]);

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        one(_header(phone)),
        if (model.backupKnown && model.total > 0 && !model.backupLater)
          one(_BackupReminder(
              last: model.lastBackup,
              onLater: model.remindLater,
              onFix: () async {
                await openTurnOnBackup(context, widget.person);
                await model.load();
              })),
        if (model.total > 0) one(Padding(padding: const EdgeInsets.only(top: 14), child: _searchBox(phone))),
        if (actions.isEmpty) ...[
          if (model.total > 0)
            SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: _Filters(model: model, side: side))),
          if (table && shown.isNotEmpty) part(PinnedHeaderSliver(child: _Columns(wide: width > 960))),
          part(patients),
        ] else if (table)
          part(SliverCrossAxisGroup(slivers: [
            SliverCrossAxisExpanded(flex: 8, sliver: SliverMainAxisGroup(slivers: found)),
            const SliverConstrainedCrossAxis(maxExtent: 16, sliver: SliverToBoxAdapter(child: SizedBox(width: 16))),
            SliverCrossAxisExpanded(flex: 5, sliver: things),
          ]))
        else ...[
          part(things),
          for (final f in found) part(f),
        ],
        // The last row can be scrolled clear of the tabs and the button.
        SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom + (phone && model.total > 0 ? 64 : 0))),
      ],
    );
  }

  Widget _actionRow(HomeAction a) => KitRow(
        leading: Icon(_actions[a]!.$1, size: 24, color: C.ink3),
        title: _actions[a]!.$2,
        detail: switch (a) {
          HomeAction.backup => switch (AutoBackup.i.last ?? model.lastBackup) {
              null => 'Never saved yet',
              final t => 'Last saved ${backupAge(t)}',
            },
          HomeAction.restore => 'Settings',
          HomeAction.followups when model.dueSoon > 0 => '${model.dueSoon} due now or this week',
          _ => null,
        },
        trailing: rowArrow,
        onTap: () => _do(a),
      );

  Widget _header(bool phone) {
    final n = model.total, k = model.shown.length;
    final words = model.loading || model.failed
        ? ''
        : n == 0
            ? 'No patients yet'
            : model.narrowed
                ? '$k of $n ${n == 1 ? 'patient' : 'patients'}'
                : '$n ${n == 1 ? 'patient' : 'patients'}';
    final due = model.dueSoon;
    final followups = due == 0 ? 'Follow-ups' : 'Follow-ups, $due due now or this week';
    return Padding(
      padding: EdgeInsets.only(top: phone ? 12 : 24),
      child: Row(children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(
                  header: true,
                  child: const Text('Patients', style: TextStyle(fontSize: 29, fontWeight: FontWeight.w800, letterSpacing: -.8, height: 1.2, color: C.ink))),
              Text(words, style: const TextStyle(fontSize: 15, color: C.ink3, fontFeatures: tabular)),
            ]),
          ),
        ),
        if (n > 0) ...[
          if (phone) ...[
            _RoundButton(Icons.event_note_outlined, followups, dot: due > 0, onTap: () => _do(HomeAction.followups)),
            const SizedBox(width: 10),
            _RoundButton(Icons.ios_share, 'Export', onTap: () => _do(HomeAction.export)),
          ] else ...[
            Badge(
              isLabelVisible: due > 0,
              label: Text('$due'),
              backgroundColor: C.red,
              offset: const Offset(-6, 2),
              child: SoftButton(slim: true, side: 20, icon: Icons.event_note_outlined, label: 'Follow-ups', onPressed: () => _do(HomeAction.followups)),
            ),
            const SizedBox(width: 10),
            SoftButton(slim: true, side: 20, icon: Icons.ios_share, label: 'Export', onPressed: () => _do(HomeAction.export)),
            const SizedBox(width: 10),
            FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: _add,
                icon: const Icon(Icons.add, size: 22),
                label: const Text('New patient')),
          ],
        ],
      ]),
    );
  }

  Widget _searchBox(bool phone) {
    OutlineInputBorder line(Color c, double w) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide(color: c, width: w));
    return Material(
      color: C.surface,
      elevation: .6,
      shadowColor: const Color(0x33101828),
      shape: const StadiumBorder(),
      child: TextField(
        controller: _search,
        onChanged: model.search,
        style: const TextStyle(fontSize: 16, color: C.ink),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: phone ? 'Search patients or actions' : 'Search patients, notes, surgeon, or type an action like “export”',
          hintMaxLines: 1,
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
          border: line(Colors.transparent, 0),
          enabledBorder: line(Colors.transparent, 0),
          focusedBorder: line(C.blue, 2),
        ),
      ),
    );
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
            KitPill(f.title, on: model.filter == f, onTap: () => model.show(f)),
        ]),
      );
}

/// A quiet place to go, on a phone: an icon with a spoken name. [dot]: something waits there.
class _RoundButton extends StatelessWidget {
  const _RoundButton(this.icon, this.name, {this.dot = false, required this.onTap});
  final IconData icon;
  final String name;
  final bool dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
        onPressed: onTap,
        tooltip: name,
        style: IconButton.styleFrom(backgroundColor: C.tonal, foregroundColor: C.tonalInk, fixedSize: const Size.square(50)),
        icon: Badge(isLabelVisible: dot, smallSize: 9, backgroundColor: C.red, child: Icon(icon, size: 24)),
      );
}

/// The main action on a phone: with its name over the open tabs, only the sign beside the shrunk ones.
class _AddButton extends StatelessWidget {
  const _AddButton({required this.compact, required this.onTap});
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'New patient',
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: C.blue,
          elevation: 6,
          shadowColor: const Color(0x991D4ED8),
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.centerRight,
              child: Container(
                constraints: const BoxConstraints(minHeight: 56, minWidth: 56),
                padding: EdgeInsets.symmetric(horizontal: compact ? 16 : 22),
                child: Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
                  const Icon(Icons.add, size: 24, color: Colors.white),
                  if (!compact) const Text('New patient', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white)),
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
      CaseStatus.check => C.warn,
      CaseStatus.complete => C.greenInk,
      CaseStatus.followup => C.red,
      CaseStatus.draft => C.blue,
      CaseStatus.inProgress => C.ink3,
    });

const _nameStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink, height: 1.3);
String _name(CaseRecord r) => r.name.isEmpty ? 'No name yet' : r.name;

String _ageSex(CaseRecord r) => [r.data['age'], if (filled(r.data['sex'])) '${r.data['sex']}'[0]].where(filled).join(' ');

/// One patient in two lines: who and how it stands, then the number, the operation and its day.
class _Card extends StatelessWidget {
  const _Card(this.record, {required this.onTap});
  final CaseRecord record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final about = [if (r.mrn.isNotEmpty) r.mrn.toUpperCase().startsWith('MR') ? r.mrn : 'MR ${r.mrn}', _ageSex(r), r.procedure].where(filled).join(' · ');
    const small = TextStyle(fontSize: 14, color: C.ink3, height: 1.4, fontFeatures: tabular);
    final name = Text(_name(r), style: r.name.isEmpty ? _nameStyle.copyWith(color: C.ink4) : _nameStyle);
    final day = r.surgeryDate.isEmpty ? null : Text(fmtDate(r.surgeryDate), style: small);
    // With large text the status and the day go under the name.
    final narrow = MediaQuery.textScalerOf(context).scale(16) > 21;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, spacing: 3, children: [
              if (narrow) ...[name, _status(r), Text(about, style: small), if (day != null) day] else ...[
                Row(spacing: 12, children: [Expanded(child: name), _status(r)]),
                Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [Expanded(child: Text(about, style: small)), if (day != null) day]),
              ],
            ]),
          ),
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
        Expanded(flex: 5, child: name),
        const SizedBox(width: 12),
        SizedBox(width: 118, child: mrn),
        if (wide) SizedBox(width: 82, child: age),
        Expanded(flex: 6, child: procedure),
        const SizedBox(width: 12),
        SizedBox(width: 112, child: date),
        if (wide) SizedBox(width: 100, child: score),
        const SizedBox(width: 24),
        SizedBox(width: 138, child: status),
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
            age: t('Age, sex'),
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
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: _Line(
              wide: wide,
              mrn: t(record.mrn, color: C.ink4),
              name: Text(_name(record),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: record.name.isEmpty ? _nameStyle.copyWith(color: C.ink4) : _nameStyle),
              age: t(_ageSex(record)),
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
  const _Notice({required this.title, required this.text, required this.button, required this.onTap});
  final String title, text, button;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 72, horizontal: 16),
        child: Column(children: [
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 6),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: C.ink3, height: 1.45)),
          const SizedBox(height: 14),
          TextButton(onPressed: onTap, child: Text(button)),
        ]),
      );
}

/// A new device: nothing yet, and the two ways to begin.
class _FirstPatient extends StatelessWidget {
  const _FirstPatient({required this.onAdd, required this.onRestore});
  final VoidCallback onAdd, onRestore;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 72, horizontal: 16),
        child: Column(children: [
          const Text('Add your first patient', textAlign: TextAlign.center, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -.2, color: C.ink)),
          const SizedBox(height: 8),
          const Text('Type the details, or photograph the paper file.\nEverything saves by itself.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 15.5, color: C.ink3, height: 1.5)),
          const SizedBox(height: 24),
          FilledButton.icon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 44)),
              onPressed: onAdd,
              icon: const Icon(Icons.add, size: 22),
              label: const Text('New patient')),
          const SizedBox(height: 8),
          TextButton(onPressed: onRestore, child: const Text('Restore from a backup')),
        ]),
      );
}

/// Shown while nothing backs the records up, or when the automatic backup fails.
class _BackupReminder extends StatelessWidget {
  const _BackupReminder({required this.last, required this.onFix, required this.onLater});
  final DateTime? last;
  final VoidCallback onFix, onLater;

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
              beside: !isPhone(context),
              action: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                SoftButton(slim: true, side: 24, label: failed ? 'Fix backup' : 'Turn on', onPressed: onFix),
                TextButton(style: TextButton.styleFrom(foregroundColor: C.amberInk), onPressed: onLater, child: const Text('Later')),
              ]),
            ),
          );
        },
      );
}
