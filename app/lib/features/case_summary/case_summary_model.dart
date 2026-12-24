import 'package:flutter/foundation.dart';

import '../../data/export_files.dart';
import '../../data/prefs.dart';
import '../../domain/domain.dart';

/// The PDF of one patient: what stands in it, and the audit line when it leaves the app.
class CaseSummaryModel extends ChangeNotifier {
  CaseSummaryModel(this.record, this._person, this._audit) {
    Prefs.get('unit_name').then((u) => _set(() => _unit = u ?? ''));
  }

  final CaseRecord record;
  final Person _person;
  final AuditLog _audit;
  String _unit = '';
  bool _hide = false, _onlyChecked = false, _busy = false, _closed = false;
  Future<Uint8List>? _pdf;

  bool get hideNames => _hide;
  bool get onlyChecked => _onlyChecked;

  /// Printing or sharing is going on.
  bool get busy => _busy;
  int get unchecked => record.unverified.length;

  /// Changes whenever the pages do.
  String get version => '$_hide$_onlyChecked$_unit';

  String get fileName {
    final id = record.id.length > 8 ? record.id.substring(0, 8) : record.id;
    return 'CardioReg-summary-${_hide ? 'anonymous' : (record.mrn.isEmpty ? id : record.mrn.replaceAll(RegExp(r'[^\w.-]'), '-'))}.pdf';
  }

  Future<Uint8List> pdf() => _pdf ??= caseSummaryPdf(record, unit: _unit, by: _person.name, hideNames: _hide, onlyConfirmed: _onlyChecked);

  void setHideNames(bool v) => _set(() => _hide = v);
  void setOnlyChecked(bool v) => _set(() => _onlyChecked = v);

  void _set(VoidCallback change) {
    if (_closed) return;
    change();
    _pdf = null;
    notifyListeners();
  }

  /// Hands the PDF to [send], which says whether it really went out. Returns that, or null when it failed.
  Future<bool?> send(String how, Future<bool> Function(Uint8List bytes, String name) send) async {
    if (_busy) return false;
    _busy = true;
    notifyListeners();
    final hidden = _hide;
    try {
      final done = await send(await pdf(), fileName);
      if (done) await _audit.add(_person, 'case summary $how', caseId: record.id, detail: hidden ? 'names hidden' : record.mrn);
      return done;
    } catch (e) {
      debugPrint('Case summary: ${e.runtimeType}');
      return null;
    } finally {
      _busy = false;
      if (!_closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
