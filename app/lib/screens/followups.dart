import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/reports.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'record.dart';

class _Item {
  final CaseRecord rec;
  final FollowupDue due;
  _Item(this.rec, this.due);
}

/// Who needs reviewing: overdue, this week, later. Tap a patient to open the Follow-up section of their record.
class FollowupsScreen extends StatefulWidget {
  const FollowupsScreen({super.key, required this.person});
  final Person person;
  @override
  State<FollowupsScreen> createState() => _FollowupsScreenState();
}

class _FollowupsScreenState extends State<FollowupsScreen> {
  List<_Item>? items;
  String tab = 'over';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final recs = (await Store.i.cases()).where(widget.person.canSee);
    final list = <_Item>[
      for (final r in recs)
        if (nextFollowup(r.data) case final d?) _Item(r, d),
    ]..sort((a, b) => a.due.due.compareTo(b.due.due));
    if (!mounted) return;
    setState(() {
      items = list;
      if (tab == 'over' && _bucket(list, 'over').isEmpty) tab = _bucket(list, 'week').isNotEmpty ? 'week' : 'later';
    });
  }

  static DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  static List<_Item> _bucket(List<_Item> all, String b) => all.where((i) {
        final days = i.due.due.difference(_today).inDays;
        return switch (b) { 'over' => days < 0, 'week' => days >= 0 && days <= 7, _ => days > 7 };
      }).toList();

  Future<void> _open(_Item i) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RecordScreen(record: i.rec, person: widget.person, startSection: 'fu')));
    _load();
  }

  String _when(DateTime due) {
    final days = due.difference(_today).inDays;
    if (days < 0) return 'Due ${niceDate(isoDate(due))} · ${-days} ${days == -1 ? 'day' : 'days'} late';
    if (days == 0) return 'Due today';
    if (days == 1) return 'Due tomorrow';
    return 'Due ${niceDate(isoDate(due))} · in $days days';
  }

  @override
  Widget build(BuildContext context) {
    final all = items;
    final phone = isPhone(context);
    final counts = all == null ? null : {for (final b in ['over', 'week', 'later']) b: _bucket(all, b).length};
    final shown = all == null ? const <_Item>[] : _bucket(all, tab);
    String opt(String b) => '${const {'over': 'Overdue', 'week': 'This week', 'later': 'Later'}[b]} · ${counts?[b] ?? 0}';
    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            height: 72,
            padding: const EdgeInsets.only(left: 8, right: 20),
            decoration: const BoxDecoration(color: C.surface, border: Border(bottom: BorderSide(color: C.border))),
            child: Row(children: [
              IconButton(
                  tooltip: 'Back',
                  style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back)),
              const SizedBox(width: 6),
              const Text('Follow-ups', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            ]),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(phone ? 16 : 28, 16, phone ? 16 : 28, 8),
            child: Segmented(
              options: [opt('over'), opt('week'), opt('later')],
              value: opt(tab),
              clearable: false,
              expand: true,
              onChanged: (v) => setState(() => tab = v!.startsWith('Overdue') ? 'over' : v.startsWith('This') ? 'week' : 'later'),
            ),
          ),
          Expanded(
            child: all == null
                ? const Center(child: CircularProgressIndicator())
                : shown.isEmpty
                    ? _empty()
                    : ListView.separated(
                        padding: EdgeInsets.fromLTRB(phone ? 16 : 28, 8, phone ? 16 : 28, 24),
                        itemCount: shown.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) => _card(shown[i]),
                      ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(phone ? 16 : 28, 0, phone ? 16 : 28, 14),
            child: const Text(
              'Schedule: 30 days, 6 months, 1 year, then yearly after surgery — for patients discharged alive. '
              'Enter the visit date in the Follow-up section and the next review appears automatically.',
              style: TextStyle(fontSize: 13, color: C.ink3, height: 1.4),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _card(_Item i) {
    final r = i.rec;
    final late = i.due.due.isBefore(_today);
    final phone = (r.data['phone'] ?? '').toString().trim();
    return Material(
      color: C.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: C.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _open(i),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.name.isEmpty ? 'No name' : r.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text([r.mrn, r.procedure, if (r.surgeryDate.isNotEmpty) 'operated ${niceDate(r.surgeryDate)}'].where((e) => e.isNotEmpty).join(' · '),
                    style: const TextStyle(fontSize: 14, color: C.ink3)),
                const SizedBox(height: 6),
                Text('${i.due.label} · ${_when(i.due.due)}',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: late ? C.red : C.ink2)),
              ]),
            ),
            if (phone.isNotEmpty)
              IconButton.outlined(
                tooltip: 'Call ${r.name.isEmpty ? 'patient' : r.name}',
                style: IconButton.styleFrom(minimumSize: const Size(52, 52), foregroundColor: C.greenInk),
                onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)),
                icon: const Icon(Icons.call_outlined),
              ),
            const Icon(Icons.chevron_right, color: C.ink4),
          ]),
        ),
      ),
    );
  }

  Widget _empty() {
    final msg = switch (tab) {
      'over' => 'No overdue follow-ups.',
      'week' => 'Nothing due this week.',
      _ => 'No later follow-ups yet. Patients appear here once they are discharged alive.',
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.event_available_outlined, size: 40, color: C.green),
          const SizedBox(height: 12),
          Text(msg, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, color: C.ink2)),
        ]),
      ),
    );
  }
}

/// How many follow-ups are overdue or due within a week (for the home screen).
int followupsDueSoon(List<CaseRecord> recs) {
  final n = DateTime.now();
  final limit = DateTime(n.year, n.month, n.day).add(const Duration(days: 7));
  return recs.where((r) {
    final d = nextFollowup(r.data);
    return d != null && !d.due.isAfter(limit);
  }).length;
}
