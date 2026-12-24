import 'package:flutter/material.dart';

import '../data/auto_backup.dart';
import '../domain/domain.dart';
import '../data/prefs.dart';
import '../app/services.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'backup.dart';
import '../features/exports/exports_screen.dart';
import '../features/followups/followups_screen.dart';
import '../features/new_patient/new_patient_screen.dart';
import 'record.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.person});
  final Person person;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with UsesServices {
  List<CaseRecord>? all;
  DateTime? lastBackup;
  bool backupChecked = false;
  String q = '';
  String filter = 'all';
  final search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await app.patients.all(widget.person);
    final lb = await Prefs.lastBackup().catchError((_) => null); // the list matters more than the reminder
    if (mounted) {
      setState(() {
        all = c;
        lastBackup = lb;
        backupChecked = true;
      });
    }
  }

  Future<void> _open(CaseRecord c) async {
    final deleted = await Navigator.of(context)
        .push<CaseRecord>(MaterialPageRoute(builder: (_) => RecordScreen(record: c, person: widget.person)));
    await _load();
    if (deleted != null && mounted) {
      toast(context, 'Record deleted', action: 'Undo', onAction: () async {
        await app.patients.restore(deleted, widget.person);
        _load();
      });
    }
  }

  Future<void> _new() async {
    final c = await Navigator.of(context)
        .push<CaseRecord>(MaterialPageRoute(builder: (_) => NewPatientScreen(person: widget.person)));
    await _load();
    if (c != null && mounted) _open(c);
  }

  /// "Search anything": typing an action word shows it as a shortcut above the patients.
  List<Widget> _actionMatches(String query) {
    final w = query.toLowerCase().trim();
    final actions = <(List<String>, IconData, String, VoidCallback)>[
      (['new', 'add', 'patient', 'register'], Icons.add, 'New patient', _new),
      (['follow', 'review', 'due', 'visit'], Icons.event_note_outlined, 'Follow-ups', () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => FollowupsScreen(person: widget.person)));
        _load();
      }),
      (['export', 'excel', 'csv', 'pdf', 'log', 'evidence', 'dataset'], Icons.ios_share, 'Export data',
          () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExportsScreen(person: widget.person)))),
      (['backup', 'back up', 'drive', 'save'], Icons.cloud_upload_outlined, 'Back up now', () async {
        if (!AutoBackup.i.on) {
          await Backup.setupAuto(context, widget.person);
        } else {
          final ok = await AutoBackup.i.run(force: true);
          if (mounted) toast(context, ok ? 'Backed up.' : (AutoBackup.i.error ?? 'Backup failed.'));
        }
        _load();
      }),
      (['overdue', 'late'], Icons.warning_amber_rounded, 'Show follow-ups due', () => setState(() {
            filter = 'fu';
            q = '';
            search.clear();
          })),
      (['check', 'unchecked', 'confirm', 'amber'], Icons.fact_check_outlined, 'Show records needing checking', () => setState(() {
            filter = 'check';
            q = '';
            search.clear();
          })),
    ];
    final hits = actions.where((a) => a.$1.any((k) => k.startsWith(w) || w.startsWith(k))).toList();
    if (hits.isEmpty) return const [];
    return [
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final a in hits)
          ActionChip(
            avatar: Icon(a.$2, size: 20, color: C.blue),
            label: Text(a.$3, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            backgroundColor: C.blueSoft,
            shape: const StadiumBorder(side: BorderSide(color: C.blue)),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            onPressed: a.$4,
          ),
      ]),
    ];
  }

  bool _match(CaseRecord c, String f) {
    switch (f) {
      case 'check':
        return c.status == CaseStatus.check;
      case 'draft':
        return c.status == CaseStatus.draft;
      case 'fu':
        return c.status == CaseStatus.followup;
      case 'month':
        final d = DateTime.tryParse(c.surgeryDate);
        final n = DateTime.now();
        return d != null && d.year == n.year && d.month == n.month;
      case 'cabg':
        return c.procedure.contains('CABG');
      case 'valve':
        return c.procedure.contains('Valve');
      default:
        return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = all;
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    bool hit(CaseRecord c) {
      if (words.isEmpty) return true;
      final hay = [
        c.name, c.mrn, c.procedure, c.data['procedure_details'], c.data['surgeon'], c.data['assistant'], c.data['city'],
        c.data['guardian'], c.data['phone'], c.data['cath_findings'], c.data['valve_lesion'], c.data['intraop_events'],
        c.data['cause_of_death'], c.surgeryDate,
      ]
          .map((e) => (e ?? '').toString().toLowerCase())
          .join(' ');
      return words.every(hay.contains);
    }

    final shown = list?.where((c) => _match(c, filter) && hit(c)).toList() ?? [];
    final filters = [
      ('all', 'All patients'),
      ('check', 'Needs checking'),
      ('draft', 'Drafts'),
      ('month', 'This month'),
      ('cabg', 'CABG'),
      ('valve', 'Valve'),
      ('fu', 'Follow-up due'),
    ];

    final phone = isPhone(context);
    final searchBox = TextField(
      controller: search,
      onChanged: (v) => setState(() => q = v),
      style: const TextStyle(fontSize: 16),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: phone ? 'Search patients or actions' : 'Search patients, notes, surgeon — or type an action like “export”',
        prefixIcon: const Icon(Icons.search, color: C.ink4),
        suffixIcon: q.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                      q = '';
                      search.clear();
                    })),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder:
            OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: C.borderStrong)),
      ),
    );
    final newBtn = SizedBox(
      height: 56,
      width: phone ? double.infinity : null,
      child: FilledButton.icon(onPressed: _new, icon: const Icon(Icons.add), label: const Text('New patient')),
    );
    return Padding(
      padding: phone ? const EdgeInsets.fromLTRB(16, 16, 16, 12) : const EdgeInsets.fromLTRB(32, 28, 32, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Patients', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
              SizedBox(height: 4),
              Text('Stored encrypted on this device', style: TextStyle(fontSize: 15, color: C.ink3)),
            ]),
          ),
          if (list != null && !phone)
            Text('${list.length} ${list.length == 1 ? 'patient' : 'patients'}',
                style: const TextStyle(fontSize: 15, color: C.ink3, fontFeatures: tabular)),
        ]),
        if (list != null && list.isNotEmpty) ...[
          const SizedBox(height: 14),
          _QuickActions(
            dueSoon: followupsDueSoon(list),
            onFollowups: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => FollowupsScreen(person: widget.person)));
              _load();
            },
            onExport: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExportsScreen(person: widget.person))),
          ),
        ],
        SizedBox(height: phone ? 14 : 20),
        if (phone) ...[searchBox, const SizedBox(height: 10), newBtn]
        else Row(children: [Expanded(child: searchBox), const SizedBox(width: 12), newBtn]),
        if (q.trim().length >= 2) ..._actionMatches(q),
        if (backupChecked && (list?.isNotEmpty ?? false))
          ListenableBuilder(
            listenable: AutoBackup.i,
            builder: (context, _) {
              final a = AutoBackup.i;
              final stale = lastBackup == null || DateTime.now().difference(lastBackup!).inHours >= 24;
              if (a.on && a.error == null) return const SizedBox.shrink();
              if (!a.on && !stale && a.error == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 14),
                child: _BackupBanner(
                  failed: a.on,
                  last: a.last ?? lastBackup,
                  onFix: () async {
                    await Backup.setupAuto(context, widget.person);
                    _load();
                  },
                ),
              );
            },
          ),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final f in filters) ...[
              Pill(
                label: f.$2,
                dark: true,
                selected: filter == f.$1,
                trailing: f.$1 == 'all' || list == null ? null : '${list.where((c) => _match(c, f.$1)).length}',
                onTap: () => setState(() => filter = f.$1),
              ),
              const SizedBox(width: 8),
            ],
          ]),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
                color: C.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.border)),
            clipBehavior: Clip.antiAlias,
            child: list == null
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                    ? _Empty(onNew: _new)
                    : shown.isEmpty
                        ? Center(
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              const Text('No patients match', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 6),
                              const Text('Try another word or filter.', style: TextStyle(color: C.ink3, fontSize: 15)),
                              const SizedBox(height: 14),
                              OutlinedButton(
                                  onPressed: () => setState(() {
                                        q = '';
                                        search.clear();
                                        filter = 'all';
                                      }),
                                  child: const Text('Show all patients')),
                            ]),
                          )
                        : LayoutBuilder(builder: (context, box) {
                            if (box.maxWidth < 760) {
                              return ListView.separated(
                                itemCount: shown.length,
                                separatorBuilder: (_, __) => const Divider(height: 1),
                                itemBuilder: (_, i) => _Card(record: shown[i], onTap: () => _open(shown[i])),
                              );
                            }
                            final wide = box.maxWidth > 980;
                            return Column(children: [
                              _HeaderRow(wide: wide),
                              Expanded(
                                child: ListView.builder(
                                  itemCount: shown.length,
                                  itemBuilder: (_, i) => _Row(record: shown[i], wide: wide, onTap: () => _open(shown[i])),
                                ),
                              ),
                            ]);
                          }),
          ),
        ),
      ]),
    );
  }
}

const _headStyle = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink3);

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.wide});
  final bool wide;
  @override
  Widget build(BuildContext context) => Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: const BoxDecoration(color: Color(0xFFF9FAFB), border: Border(bottom: BorderSide(color: C.border))),
        child: Row(children: [
          const SizedBox(width: 116, child: Text('MR No.', style: _headStyle)),
          const Expanded(flex: 3, child: Text('Patient', style: _headStyle)),
          if (wide) const SizedBox(width: 84, child: Text('Age / Sex', style: _headStyle)),
          const Expanded(flex: 4, child: Text('Procedure', style: _headStyle)),
          const SizedBox(width: 120, child: Text('Surgery date', style: _headStyle)),
          if (wide) const SizedBox(width: 104, child: Text('EuroSCORE II', style: _headStyle, textAlign: TextAlign.right)),
          const SizedBox(width: 24),
          const SizedBox(width: 168, child: Text('Status', style: _headStyle)),
        ]),
      );
}

class _Row extends StatelessWidget {
  const _Row({required this.record, required this.wide, required this.onTap});
  final CaseRecord record;
  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = record.data;
    const s = TextStyle(fontSize: 15, color: C.ink2);
    final proc = [record.procedure, d['procedure_details']].where((e) => e != null && e.toString().isNotEmpty).join(' · ');
    final es = d['euroscore2'];
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.divider))),
        child: Row(children: [
          SizedBox(
              width: 116,
              child: Text(record.mrn.isEmpty ? '—' : record.mrn,
                  style: const TextStyle(fontSize: 14, color: C.ink3, fontFeatures: tabular), overflow: TextOverflow.ellipsis)),
          Expanded(
              flex: 3,
              child: Text(record.name.isEmpty ? 'No name yet' : record.name,
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600, color: record.name.isEmpty ? C.ink4 : C.ink),
                  overflow: TextOverflow.ellipsis)),
          if (wide)
            SizedBox(
                width: 84,
                child: Text(
                    [d['age'], (d['sex'] ?? '').toString().isEmpty ? null : d['sex'].toString()[0]]
                        .where((e) => e != null && e.toString().isNotEmpty)
                        .join(' '),
                    style: s)),
          Expanded(flex: 4, child: Text(proc.isEmpty ? '—' : proc, style: s, overflow: TextOverflow.ellipsis, maxLines: 1)),
          SizedBox(
              width: 120,
              child: Text(record.surgeryDate.isEmpty ? '—' : fmtDate(record.surgeryDate),
                  style: s.copyWith(fontFeatures: tabular))),
          if (wide)
            SizedBox(
                width: 104,
                child: Text(es == null ? '—' : '$es%',
                    textAlign: TextAlign.right, style: const TextStyle(fontSize: 15, fontFeatures: tabular))),
          const SizedBox(width: 24),
          SizedBox(width: 168, child: Align(alignment: Alignment.centerLeft, child: StatusChip(record))),
        ]),
      ),
    );
  }
}

/// One patient as a compact card (phones, narrow windows).
class _Card extends StatelessWidget {
  const _Card({required this.record, required this.onTap});
  final CaseRecord record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = record.data;
    final line1 = [record.mrn, [d['age'], d['sex']].where((e) => e != null && e.toString().isNotEmpty).join(' ')]
        .where((e) => e.isNotEmpty)
        .join(' · ');
    final line2 = [record.procedure, if (record.surgeryDate.isNotEmpty) fmtDate(record.surgeryDate)]
        .where((e) => e.isNotEmpty)
        .join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(record.name.isEmpty ? 'No name yet' : record.name,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: record.name.isEmpty ? C.ink4 : C.ink),
                  overflow: TextOverflow.ellipsis),
            ),
            if (d['euroscore2'] != null)
              Text('ES II ${d['euroscore2']}%', style: const TextStyle(fontSize: 13, color: C.ink3, fontFeatures: tabular)),
          ]),
          if (line1.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(line1, style: const TextStyle(fontSize: 14, color: C.ink3, fontFeatures: tabular)),
          ],
          if (line2.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(line2, style: const TextStyle(fontSize: 14, color: C.ink2), overflow: TextOverflow.ellipsis),
          ],
          const SizedBox(height: 8),
          StatusChip(record),
        ]),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onNew});
  final VoidCallback onNew;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(color: C.blueSoft, shape: BoxShape.circle),
              child: const Icon(Icons.person_add_alt_1_outlined, color: C.blue, size: 34),
            ),
            const SizedBox(height: 16),
            const Text('No patients yet', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            const Text('Add your first patient. Everything saves automatically as you type.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.ink3)),
            const SizedBox(height: 18),
            FilledButton.icon(onPressed: onNew, icon: const Icon(Icons.add), label: const Text('New patient')),
          ]),
        ),
      );
}

class _BackupBanner extends StatelessWidget {
  const _BackupBanner({required this.failed, required this.last, required this.onFix});
  final bool failed;
  final DateTime? last;
  final VoidCallback onFix;
  @override
  Widget build(BuildContext context) {
    final text = Text(
      failed
          ? 'Automatic backup could not save. New records are not protected until this is fixed.'
          : last == null
              ? 'Records are not backed up. Turn on automatic backup — it takes one minute, once.'
              : 'Last backup ${backupAge(last!)}. Turn on automatic backup so this happens by itself.',
      style: const TextStyle(fontSize: 14, color: Color(0xFF78350F), height: 1.35),
    );
    final btn = FilledButton(
      style: FilledButton.styleFrom(backgroundColor: C.amberInk),
      onPressed: onFix,
      child: Text(failed ? 'Fix backup' : 'Turn on'),
    );
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
        decoration: BoxDecoration(
            color: C.amberSoft, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFFCD34D))),
        child: isPhone(context)
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [text, const SizedBox(height: 10), btn])
            : Row(children: [
                const Icon(Icons.cloud_off_outlined, color: Color(0xFFB45309)),
                const SizedBox(width: 12),
                Expanded(child: text),
                const SizedBox(width: 12),
                btn,
              ]),
      ),
    );
  }
}

/// Two everyday shortcuts under the title: follow-ups (with a due count) and exports.
class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.dueSoon, required this.onFollowups, required this.onExport});
  final int dueSoon;
  final VoidCallback onFollowups, onExport;

  @override
  Widget build(BuildContext context) {
    Widget chip(IconData icon, String label, VoidCallback onTap, {int? badge}) => Material(
          color: C.surface,
          shape: StadiumBorder(side: BorderSide(color: badge != null && badge > 0 ? C.blue : C.borderStrong)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 20, color: C.blue),
                const SizedBox(width: 8),
                Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
                if (badge != null && badge > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: C.blue, borderRadius: BorderRadius.circular(10)),
                    child: Text('$badge', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                ],
              ]),
            ),
          ),
        );
    return Wrap(spacing: 10, runSpacing: 10, children: [
      chip(Icons.event_note_outlined, 'Follow-ups', onFollowups, badge: dueSoon),
      chip(Icons.ios_share, 'Export', onExport),
    ]);
  }
}
