import 'case_record.dart';

DateTime? _date(Object? v) => DateTime.tryParse(v?.toString() ?? '');

class FollowupDue {
  final DateTime due;
  final String label;
  const FollowupDue(this.due, this.label);
}

/// Next review for a patient discharged alive: 30 days, 6 months, 1 year, then yearly (up to 10 years).
/// A visit up to 15 days before a review date counts for it. Returns null when no follow-up applies.
FollowupDue? nextFollowup(Map<String, Object?> d) {
  if (d['discharge_status'] != 'Alive') return null;
  if (d['late_death'] == 'Yes' || d['mortality_30d'] == 'Yes') return null;
  final surgery = _date(d['surgery_date']);
  if (surgery == null) return null;
  final last = _date(d['last_followup']);
  final steps = <(int, String)>[
    (30, '30-day review'),
    (182, '6-month review'),
    (365, '1-year review'),
    for (var y = 2; y <= 10; y++) (365 * y, 'Year $y review'),
  ];
  for (final (days, label) in steps) {
    final due = surgery.add(Duration(days: days));
    if (last == null || last.isBefore(due.subtract(const Duration(days: 15)))) return FollowupDue(due, label);
  }
  return null;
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

enum FollowupGroup { overdue, week, later }

/// [today] is midnight of the current day. "This week" is today and the next 7 days.
FollowupGroup followupGroup(DateTime due, DateTime today) => switch (due.difference(today).inDays) {
      < 0 => FollowupGroup.overdue,
      <= 7 => FollowupGroup.week,
      _ => FollowupGroup.later,
    };
