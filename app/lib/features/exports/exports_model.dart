import 'package:flutter/foundation.dart';

import '../../data/analysis.dart';
import '../../data/export_files.dart';
import '../../data/icu.dart' show icuOf;
import '../../data/icu_export.dart';
import '../../data/reports.dart';
import '../../domain/domain.dart';

/// What goes into the file.
enum ExportKind {
  log('Case log', 'case-log'),
  full('Full dataset', 'dataset'),
  columns('Chosen columns', 'group'),
  icu('ICU research data', 'icu');

  const ExportKind(this.title, this.file);

  /// In the audit log and in the file's name.
  final String title, file;
}

enum ExportFormat {
  excel('Excel', 'xlsx'),
  pdf('PDF', 'pdf'),
  csv('CSV', 'csv');

  const ExportFormat(this.title, this.ending);
  final String title, ending;
}

/// Hands a finished file on; false when the person turned back.
typedef Deliver = Future<bool> Function(Uint8List bytes, String fileName);

/// Making a file of the operations this person may see.
class ExportsModel extends ChangeNotifier {
  /// [group]: a filtered group from Explore, in place of everything.
  ExportsModel(this._patients, this._audit, this._person, {List<CaseRecord>? group, required Future<String> Function() unitName, DateTime Function() now = DateTime.now})
      : _unitName = unitName,
        _now = now,
        fixed = group != null,
        _all = group;

  final PatientRepository _patients;
  final AuditLog _audit;
  final Person _person;
  final Future<String> Function() _unitName;
  final DateTime Function() _now;

  /// The operations are given; dates and "only my cases" don't apply.
  final bool fixed;

  List<CaseRecord>? _all;
  bool failed = false, busy = false;
  ExportKind kind = ExportKind.log;
  ExportFormat format = ExportFormat.excel;

  /// Names and MR numbers are left out; patients appear as case codes.
  bool hideNames = false;
  bool onlyMine = false;
  DateTime? from, to;
  List<String> columns = [...defaultVariables];
  bool _closed = false;

  bool get loading => _all == null && !failed;

  Future<void> load() async {
    if (fixed) return;
    failed = false;
    _tell();
    try {
      _all = await _patients.all(_person);
    } catch (_) {
      failed = true;
    }
    _tell();
  }

  /// The operations that go into the file, oldest first.
  List<CaseRecord> get chosen => [
        for (final r in _all ?? const <CaseRecord>[])
          if (fixed || _wanted(r)) r,
      ]..sort((a, b) => a.surgeryDate.compareTo(b.surgeryDate));

  bool _wanted(CaseRecord r) {
    if (onlyMine && r.data['surgeon'] != _person.name && r.createdBy != _person.name) return false;
    final d = DateTime.tryParse(r.surgeryDate);
    return (from == null || (d != null && !d.isBefore(from!))) && (to == null || (d != null && !d.isAfter(to!)));
  }

  int get withIcu => chosen.where((r) => icuOf(r.data) != null).length;

  /// PDF is for the case log, which is printed; the others are data files.
  List<ExportFormat> get formats => [for (final f in ExportFormat.values) if (f != ExportFormat.pdf || kind == ExportKind.log) f];

  int? get columnCount => switch (kind) {
        ExportKind.log => hideNames ? 16 : 17,
        ExportKind.columns => columns.where((k) => !(hideNames && identifyingKeys.contains(k))).length + (hideNames ? 1 : 2),
        _ => null,
      };

  String get period {
    if (fixed) return 'Filtered group';
    if (from == null && to == null) return 'All dates';
    return '${from == null ? 'Start' : _day(from!)} – ${to == null ? 'today' : _day(to!)}';
  }

  /// Everything except the case log leaves the hospital more easily, so names start hidden there.
  void choose(ExportKind k) {
    if (k != kind) hideNames = k != ExportKind.log;
    kind = k;
    if (!formats.contains(format)) format = ExportFormat.excel;
    _tell();
  }

  void setFormat(ExportFormat f) => _set(() => format = f);
  void setHideNames(bool v) => _set(() => hideNames = v);
  void setOnlyMine(bool v) => _set(() => onlyMine = v);
  void setColumns(List<String> keys) => _set(() => columns = keys);
  void setFrom(DateTime? d) => _set(() => from = d);
  void setTo(DateTime? d) => _set(() => to = d);

  void _set(void Function() change) {
    change();
    _tell();
  }

  String get fileName => 'CardioReg-${kind.file}-${_iso(_now())}${hideNames ? '-anonymous' : ''}.${format.ending}';

  Future<Uint8List> build() async {
    final records = chosen, csv = format == ExportFormat.csv;
    // Codes come from the whole list, so a patient has the same code in every export.
    final codes = caseCodes(_all ?? records);
    switch (kind) {
      case ExportKind.log:
        final log = caseLog(records, hideNames: hideNames, codes: codes);
        if (format == ExportFormat.pdf) return caseLogPdf(log, unit: await _unitName(), by: _person.name, period: period);
        return csv ? csvFile(log) : excelFile([log]);
      case ExportKind.columns:
        final table = customTable(records, columns, hideNames: hideNames, codes: codes);
        return csv ? csvFile(table) : excelFile([table]);
      case ExportKind.icu:
        final times = icuTimePointsTable(records, hideNames: hideNames, codes: codes);
        return csv
            ? csvFile(times)
            : excelFile([
                times,
                icuReadingsTable(records, hideNames: hideNames, codes: codes),
                icuEventsTable(records, hideNames: hideNames, codes: codes),
                icuLabsTable(records, hideNames: hideNames, codes: codes),
              ]);
      case ExportKind.full:
        final (data, dictionary) = fullDataset(records, hideNames: hideNames, codes: codes);
        return csv ? csvFile(data) : excelFile([data, dictionary]);
    }
  }

  /// Makes the file and hands it to [deliver]. The name of the file when it was delivered; null when the person turned
  /// back. Throws when the file could not be made.
  Future<String?> export(Deliver deliver) async {
    if (busy || chosen.isEmpty) return null;
    busy = true;
    _tell();
    try {
      final name = fileName;
      if (!await deliver(await build(), name)) return null;
      await _audit.add(_person, 'export',
          detail: '${kind.title} · ${format.title} · ${chosen.length} records · $period${hideNames ? ' · names hidden' : ''}');
      return name;
    } finally {
      busy = false;
      _tell();
    }
  }

  static String _iso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  static String _day(DateTime d) => niceDate(_iso(d));

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
