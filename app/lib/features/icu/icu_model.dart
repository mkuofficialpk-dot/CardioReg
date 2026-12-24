import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../calc/scores.dart' show toNum;
import '../../data/icu.dart';
import '../../data/unit_strengths.dart';

enum IcuTab {
  hours('Hours', 'readings'),
  chart('Chart', null),
  events('Events', 'events'),
  labs('Labs', 'labs'),
  fluids('Fluids', 'fluids');

  const IcuTab(this.title, this.list);
  final String title;

  /// Where its rows are kept.
  final String? list;
}

/// The ICU stay inside a record. It reads the record's data and hands every change to [_write], so saving, undo and
/// the audit log are the record's own.
class IcuModel extends ChangeNotifier {
  IcuModel({required Map<String, Object?> Function() data, required void Function(IcuRow icu) write})
      : _data = data,
        _write = write;
  final Map<String, Object?> Function() _data;
  final void Function(IcuRow icu) _write;

  IcuTab _tab = IcuTab.hours;
  IcuTab get tab => _tab;
  void show(IcuTab t) {
    _tab = t;
    notifyListeners();
  }

  // ------------------------------------------------------------------ reading

  Map<String, Object?> get data => _data();
  IcuRow? get icu => icuOf(data);
  bool get started => icu != null;
  IcuSummary get summary => summarise(data);
  DateTime? get arrival => parseT(icu?['arrival']);
  DateTime? get discharge => parseT(icu?['discharge']);

  /// Read from the sheet, and nobody has said yet that it is right.
  bool get arrivalToCheck => arrival != null && icu?['arrival_ok'] == false;

  double? get kg => icuWeight(data);
  Object? get ownWeight => icu?['weight'];

  static List<IcuRow> _rowsOf(IcuRow? icu, String list) =>
      [for (final e in (icu?[list] as List?) ?? const []) if (e is Map) e.cast<String, Object?>()];

  List<IcuRow> get hours => sortedByTime(_rowsOf(icu, 'readings'));
  List<IcuRow> get events => sortedByTime(_rowsOf(icu, 'events'));
  List<IcuRow> get labs => sortedByTime(_rowsOf(icu, 'labs'));

  /// By day, then by shift.
  List<IcuRow> get fluids {
    String place(IcuRow r) => '${r['date']}${icuShifts.indexOf('${r['shift']}')}';
    return _rowsOf(icu, 'fluids')..sort((a, b) => place(a).compareTo(place(b)));
  }

  int toCheck(IcuTab t) => t.list == null ? 0 : _rowsOf(icu, t.list!).where((r) => r['ok'] == false).length;

  /// "+3 h", counted from the arrival.
  double? hoursAfterArrival(DateTime t) => arrival == null ? null : t.difference(arrival!).inMinutes / 60;

  /// Can be extubated: on the ventilator now, or nothing is known yet.
  bool get maybeVentilated => summary.ventOngoing ?? events.isEmpty;

  /// What the next hour starts with: one hour on, the same support and the same infusions.
  IcuRow get nextHour {
    final last = hours.isEmpty ? null : hours.last;
    final from = last == null ? arrival : parseT(last['t']);
    return {
      't': fmtT(from?.add(const Duration(hours: 1)) ?? DateTime.now()),
      'support': last == null ? 'Ventilator' : last['support'],
      'drugs': <String, Object?>{...((last?['drugs'] as Map?) ?? const {}).cast<String, Object?>()},
    };
  }

  // ------------------------------------------------------------------ changing

  void _change(void Function(IcuRow icu) change) {
    final next = (jsonDecode(jsonEncode(icu ?? const {})) as Map).cast<String, Object?>();
    change(next);
    _write(next);
    notifyListeners();
  }

  /// A new stay takes the unit's usual drug strengths and keeps them.
  Future<void> start() async {
    if (started) return;
    final strengths = await unitStrengths();
    if (started) return;
    _write({'strengths': strengths, 'readings': <Object?>[], 'events': <Object?>[], 'labs': <Object?>[], 'fluids': <Object?>[]});
    notifyListeners();
  }

  void setArrival(DateTime t) => _change((x) => x
    ..['arrival'] = fmtT(t)
    ..remove('arrival_ok'));
  void confirmArrival() => _change((x) => x.remove('arrival_ok'));

  /// Null: still in the ICU.
  void setDischarge(DateTime? t) => _change((x) => t == null ? x.remove('discharge') : x['discharge'] = fmtT(t));

  /// Null: back to the weight before the operation.
  void setWeight(num? kg) => _change((x) => kg == null ? x.remove('weight') : x['weight'] = kg);

  void setStrength(String drug, double strength) =>
      _change((x) => x['strengths'] = {...((x['strengths'] as Map?) ?? const {}).cast<String, Object?>(), drug: strength});

  /// Puts [after] in the place of [before] (null: a new row). [after] as the sheets return it: {'_delete': true} takes
  /// the row out.
  void put(IcuTab tab, IcuRow? before, IcuRow after) => _change((x) {
        final list = _rowsOf(x, tab.list!);
        if (before != null) {
          final old = jsonEncode(before);
          final at = list.indexWhere((r) => jsonEncode(r) == old);
          if (at >= 0) list.removeAt(at);
        }
        if (after['_delete'] != true) list.add(after);
        x[tab.list!] = tab == IcuTab.fluids ? list : sortedByTime(list);
      });

  void extubatedNow() => put(IcuTab.events, null, {'t': fmtT(DateTime.now()), 'type': 'extubated', 'ok': true});

  void confirmAll(IcuTab tab) => _change((x) => x[tab.list!] = [for (final r in _rowsOf(x, tab.list!)) {...r, 'ok': true}]);

  // ------------------------------------------------------------------ the chart

  /// Day 1 is the first 24 hours after the arrival.
  int get days {
    final last = hours.isEmpty ? null : parseT(hours.last['t']);
    return last == null ? 0 : (last.difference(chartStart).inMinutes ~/ (24 * 60)).clamp(0, 60) + 1;
  }

  DateTime get chartStart {
    final first = parseT(hours.first['t'])!;
    return arrival != null && arrival!.isBefore(first) ? arrival! : first;
  }

  /// The hours of [day] (from 0), each with what the chart draws.
  List<IcuPoint> points(int day) {
    final from = chartStart, weight = kg, sheet = icu!;
    return [
      for (final r in hours)
        if (parseT(r['t'])!.difference(from).inMinutes / 60 - day * 24 case final h when h >= 0 && h <= 24)
          IcuPoint(
            hour: h,
            time: parseT(r['t'])!,
            hr: toNum(r['hr']),
            map: mapOf(r)?.toDouble(),
            spo2: toNum(r['spo2']),
            urine: weight == null || toNum(r['urine']) == null ? null : toNum(r['urine'])! / weight,
            drain: toNum(r['drain']),
            vis: visOf(sheet, r, weight),
          ),
    ];
  }

  /// Hour of [day] and name of each event that the chart marks.
  List<(double, String)> marks(int day) => [
        for (final e in events)
          if (parseT(e['t'])!.difference(chartStart).inMinutes / 60 - day * 24 case final h when h >= 0 && h <= 24)
            (h, _short[e['type']] ?? 'Event'),
      ];

  static const _short = {
    'intubated': 'Intubated', 'extubated': 'Extubated', 'reintubated': 'Re-intubated', 'blood': 'Blood', 'theatre': 'Theatre', 'arrhythmia': 'Arrhythmia',
  };
}

class IcuPoint {
  const IcuPoint({required this.hour, required this.time, this.hr, this.map, this.spo2, this.urine, this.drain, this.vis});
  final double hour;
  final DateTime time;

  /// [urine] in mL/kg/h.
  final double? hr, map, spo2, urine, drain, vis;
}
