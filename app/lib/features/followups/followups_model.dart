import 'package:flutter/foundation.dart';

import '../../domain/domain.dart';

/// One patient waiting for a review.
class FollowupItem {
  const FollowupItem(this.record, this.due, this.daysLeft);
  final CaseRecord record;
  final FollowupDue due;

  /// Negative when it is late.
  final int daysLeft;
}

/// What the Follow-ups screen shows and can do. It knows nothing about widgets, so it is tested without them.
class FollowupsModel extends ChangeNotifier {
  FollowupsModel(this._patients, this._person, {DateTime Function() now = DateTime.now}) : _now = now;
  final PatientRepository _patients;
  final Person _person;
  final DateTime Function() _now;

  Map<FollowupGroup, List<FollowupItem>>? _groups;
  bool loading = true, failed = false;
  FollowupGroup selected = FollowupGroup.overdue;
  bool _closed = false;

  /// Soonest first.
  List<FollowupItem> of(FollowupGroup g) => _groups?[g] ?? const [];

  Future<void> load() async {
    try {
      final records = await _patients.all(_person);
      final n = _now(), today = DateTime(n.year, n.month, n.day);
      final groups = {for (final g in FollowupGroup.values) g: <FollowupItem>[]};
      for (final r in records) {
        final due = nextFollowup(r.data);
        if (due != null) groups[followupGroup(due.due, today)]!.add(FollowupItem(r, due, due.due.difference(today).inDays));
      }
      for (final list in groups.values) {
        list.sort((a, b) => a.due.due.compareTo(b.due.due));
      }
      _groups = groups;
      failed = false;
      // Nobody is late: open on the first group with someone in it.
      if (selected == FollowupGroup.overdue && of(FollowupGroup.overdue).isEmpty) {
        selected = of(FollowupGroup.week).isNotEmpty ? FollowupGroup.week : FollowupGroup.later;
      }
    } catch (_) {
      failed = true;
    }
    loading = false;
    _tell();
  }

  void select(FollowupGroup g) {
    selected = g;
    _tell();
  }

  Future<void> undoDelete(CaseRecord record) async {
    await _patients.restore(record, _person);
    await load();
  }

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
