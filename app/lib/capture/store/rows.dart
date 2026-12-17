// Turning models into database rows and back. Pure, so it is tested without a database.
//
// Dates are stored as UTC ISO-8601 text, like the rest of CardioReg. JSON columns hold small maps only.

import 'dart:convert';

import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../model/capture_session.dart';
import '../model/look.dart';
import '../model/quality.dart';

class Rows {
  const Rows._();

  static String _date(DateTime d) => d.toUtc().toIso8601String();
  static DateTime _parse(Object? v) => DateTime.tryParse(v?.toString() ?? '')?.toUtc() ?? DateTime.now().toUtc();

  static Map<String, Object?> decodeMap(Object? v) => _json(v);
  static String encodeMap(Map<String, Object?> m) => jsonEncode(m);

  static Map<String, Object?> _json(Object? v) {
    if (v is! String || v.isEmpty) return const {};
    try {
      final j = jsonDecode(v);
      return j is Map ? j.cast<String, Object?>() : const {};
    } on FormatException {
      return const {};
    }
  }

  static Map<String, Object?> session(CaptureSession s) => {
        'id': s.id,
        'case_id': s.caseId,
        'created_at': _date(s.createdAt),
        'updated_at': _date(s.updatedAt),
        'state': s.state.id,
        'reminded_at': s.remindedAt == null ? null : _date(s.remindedAt!),
        'looks': jsonEncode(s.defaultLooksToJson()),
      };

  static CaptureSession sessionFrom(Map<String, Object?> r) => CaptureSession(
        id: r['id'] as String,
        caseId: r['case_id'] as String,
        createdAt: _parse(r['created_at']),
        updatedAt: _parse(r['updated_at']),
        state: SessionState.fromId(r['state'] as String?),
        remindedAt: r['reminded_at'] == null ? null : _parse(r['reminded_at']),
        defaultLooks: CaptureSession.defaultLooksFromJson(_json(r['looks'])),
      );

  static Map<String, Object?> page(CapturePage p) => {
        'id': p.id,
        'session_id': p.sessionId,
        'section': p.section.id,
        'position': p.position,
        'source': p.source.id,
        'look': p.look.id,
        'quality': jsonEncode(p.quality.toJson()),
        'state': p.state.id,
        'hash': p.hash,
        'source_name': p.sourceName,
        'look_set': p.lookSet ? 1 : 0,
        'turns': p.quarterTurns,
        'created_at': _date(p.createdAt),
      };

  static CapturePage pageFrom(Map<String, Object?> r) {
    final q = _json(r['quality']);
    return CapturePage(
      id: r['id'] as String,
      sessionId: r['session_id'] as String,
      section: CaptureSection.fromId(r['section'] as String?),
      position: (r['position'] as num?)?.toInt() ?? 0,
      source: PageSource.fromId(r['source'] as String?),
      look: Look.fromId(r['look'] as String?),
      quality: q.isEmpty ? QualityReport.pending : QualityReport.fromJson(q),
      state: PageState.fromId(r['state'] as String?),
      hash: r['hash'] as String?,
      sourceName: r['source_name'] as String?,
      lookSet: r['look_set'] == 1,
      quarterTurns: (r['turns'] as num?)?.toInt() ?? 0,
      createdAt: _parse(r['created_at']),
    );
  }
}
