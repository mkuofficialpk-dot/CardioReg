// Turning models into database rows and back. Pure, so it is tested without a database.
//
// Dates are stored as UTC ISO-8601 text, like the rest of CardioReg. JSON columns hold small maps only.

import 'dart:convert';

import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../model/capture_session.dart';
import '../model/case_facts.dart';
import '../model/look.dart';
import '../model/page_cover.dart';
import '../model/quality.dart';
import '../model/read_job.dart';
import '../model/section_read.dart';
import '../model/writing.dart';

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
        'dates': jsonEncode(s.dates.toJson()),
      };

  static CaptureSession sessionFrom(Map<String, Object?> r) => CaptureSession(
        id: r['id'] as String,
        caseId: r['case_id'] as String,
        createdAt: _parse(r['created_at']),
        updatedAt: _parse(r['updated_at']),
        state: SessionState.fromId(r['state'] as String?),
        remindedAt: r['reminded_at'] == null ? null : _parse(r['reminded_at']),
        defaultLooks: CaptureSession.defaultLooksFromJson(_json(r['looks'])),
        dates: CaseDates.fromJson(_json(r['dates'])),
      );

  static Map<String, Object?> sectionRead(SectionRead r) => {
        'session_id': r.sessionId,
        'section': r.section.id,
        'state': r.state.id,
        'updated_at': _date(r.updatedAt),
        'failure': r.failure?.id,
        'failure_text': r.failureText,
        'result': r.result == null ? null : jsonEncode(r.result),
        'edits': jsonEncode(r.edits),
        'confirmed': jsonEncode(r.confirmed.toList()..sort()),
        'page_ids': jsonEncode(r.readPageIds),
      };

  static SectionRead sectionReadFrom(Map<String, Object?> r) {
    final result = r['result'];
    return SectionRead(
      sessionId: r['session_id'] as String,
      section: CaptureSection.fromId(r['section'] as String?),
      state: ReadState.fromId(r['state'] as String?),
      updatedAt: _parse(r['updated_at']),
      failure: r['failure'] == null ? null : ReadFailure.fromId(r['failure'] as String?),
      failureText: r['failure_text'] as String?,
      result: result == null ? null : _json(result),
      edits: _json(r['edits']),
      confirmed: _strings(r['confirmed']).toSet(),
      readPageIds: _strings(r['page_ids']),
    );
  }

  static List<String> _strings(Object? v) {
    if (v is! String || v.isEmpty) return const [];
    try {
      final j = jsonDecode(v);
      return j is List ? [for (final e in j) e.toString()] : const [];
    } on FormatException {
      return const [];
    }
  }

  static Map<String, Object?> job(ReadJob j) => {
        'page_id': j.pageId,
        'session_id': j.sessionId,
        'section': j.section.id,
        'position': j.position,
        'queued_at': _date(j.queuedAt),
        'state': j.state.id,
        'route': j.route,
        'tier': j.tier?.id,
        'second_try': j.secondTry ? 1 : 0,
        'answer': j.answer == null ? null : jsonEncode(j.answer!.result),
        'doubts': jsonEncode(j.answer?.doubts ?? const <String>[]),
        'failure': j.failure?.id,
        'failure_text': j.failureText,
      };

  static ReadJob jobFrom(Map<String, Object?> r) => ReadJob(
        pageId: r['page_id'] as String,
        sessionId: r['session_id'] as String,
        section: CaptureSection.fromId(r['section'] as String?),
        position: (r['position'] as num?)?.toInt() ?? 0,
        queuedAt: _parse(r['queued_at']),
        state: JobState.fromId(r['state'] as String?),
        route: r['route'] as String?,
        tier: ReadTier.fromId(r['tier'] as String?),
        secondTry: r['second_try'] == 1,
        answer: r['answer'] == null ? null : PageAnswer(_json(r['answer']), doubts: _strings(r['doubts'])),
        failure: r['failure'] == null ? null : ReadFailure.fromId(r['failure'] as String?),
        failureText: r['failure_text'] as String?,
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
        'printed_letters': p.printedLetters,
        'writing': p.writingChoice?.id,
        'cover': p.cover == null ? null : jsonEncode(p.cover!.toJson()),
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
      printedLetters: (r['printed_letters'] as num?)?.toInt(),
      writingChoice: Writing.fromId(r['writing'] as String?),
      cover: PageCover.fromJson(_json(r['cover'])),
      createdAt: _parse(r['created_at']),
    );
  }
}
