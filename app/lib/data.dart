import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'fields.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();

SupabaseClient get db => Supabase.instance.client;

/// Everything about one surgery that the form edits: the patient, the operation, its follow-up, grafts and INR readings.
class CaseData {
  final String patientId;
  final String opId;
  String? followupId;
  final Map<String, dynamic> patient;
  final Map<String, dynamic> op;
  final Map<String, dynamic> fu;
  final Map<String, String> people; // surgeon / assistant / entered_by -> name
  final List<Map<String, dynamic>> grafts;
  final List<Map<String, dynamic>> inr;
  final Set<String> removedGrafts = {};
  final Set<String> removedInr = {};
  final Set<String> ai; // AI-filled fields not yet checked by a person
  final Set<String> uncertain;
  bool isNewPatient;
  bool isNewOperation;
  int version = 0; // bumped when values change from outside the form (photo reading)

  CaseData({
    required this.patientId,
    required this.opId,
    this.followupId,
    required this.patient,
    required this.op,
    required this.fu,
    required this.people,
    required this.grafts,
    required this.inr,
    required this.ai,
    Set<String>? uncertain,
    this.isNewPatient = false,
    this.isNewOperation = false,
  }) : uncertain = uncertain ?? {};

  factory CaseData.blank({Map<String, dynamic>? existingPatient, String? myName}) {
    final p = existingPatient != null ? Map<String, dynamic>.from(existingPatient) : <String, dynamic>{'id': newId()};
    return CaseData(
      patientId: p['id'] as String,
      opId: newId(),
      patient: p,
      op: {},
      fu: {},
      people: {if (myName != null && myName.isNotEmpty) ...{'surgeon': myName, 'entered_by': myName}},
      grafts: [],
      inr: [],
      ai: {},
      isNewPatient: existingPatient == null,
      isNewOperation: true,
    );
  }

  Map<String, dynamic> _map(String k) {
    switch (Fields.table(k)) {
      case 'patients':
        return patient;
      case 'followups':
        return fu;
      default:
        return op;
    }
  }

  dynamic get(String k) {
    if (Fields.peopleKeys.contains(k)) return people[k];
    if (k == 'graft_list') return grafts;
    if (k == 'inr_log') return inr;
    return _map(k)[k];
  }

  void set(String k, dynamic v) {
    final empty = v == null || (v is String && v.trim().isEmpty);
    if (Fields.peopleKeys.contains(k)) {
      if (empty) {
        people.remove(k);
      } else {
        people[k] = v.toString().trim();
      }
      return;
    }
    final m = _map(k);
    if (empty) {
      m.remove(k);
    } else {
      m[k] = v;
    }
  }

  bool isFilled(String k) {
    final v = get(k);
    if (v == null) return false;
    if (v is String) return v.trim().isNotEmpty;
    if (v is List) return v.isNotEmpty;
    return true;
  }

  int get completeness {
    final inputs = Fields.byKey.values.where((f) => f.type != 'c');
    final n = inputs.where((f) => isFilled(f.k)).length;
    return (n * 100 / inputs.length).round();
  }

  String get title => (patient['name'] as String?)?.trim().isNotEmpty == true ? patient['name'] as String : 'New patient';
}

class SaveException implements Exception {
  final String message;
  SaveException(this.message);
  @override
  String toString() => message;
}

class Repo {
  // ---------------- surgeons ----------------
  static Future<List<Map<String, dynamic>>> surgeons() async {
    final rows = await db.from('surgeons').select('id,name,role_title').filter('deleted_at', 'is', 'null').order('name');
    return List<Map<String, dynamic>>.from(rows);
  }

  static Future<String> surgeonIdFor(String name, List<Map<String, dynamic>> cache) async {
    final n = name.trim();
    for (final s in cache) {
      if ((s['name'] as String).toLowerCase() == n.toLowerCase()) return s['id'] as String;
    }
    final row = await db.from('surgeons').insert({'id': newId(), 'name': n}).select('id,name,role_title').single();
    cache.add(row);
    return row['id'] as String;
  }

  static Future<void> addSurgeon(String name, String? role) async {
    await db.from('surgeons').insert({'id': newId(), 'name': name.trim(), 'role_title': role});
  }

  static Future<void> removeSurgeon(String id) async {
    await db.from('surgeons').update({'deleted_at': DateTime.now().toUtc().toIso8601String()}).eq('id', id);
  }

  // ---------------- profile & stats ----------------
  static Future<Map<String, dynamic>?> myProfile() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return null;
    final rows = await db.from('profiles').select('id,full_name,role').eq('id', uid).limit(1);
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
  }

  static Future<Map<String, dynamic>> stats() async {
    final r = await db.rpc('registry_stats');
    return r == null ? {} : Map<String, dynamic>.from(r as Map);
  }

  // ---------------- patients ----------------
  static Future<List<Map<String, dynamic>>> listPatients(String q) async {
    var query = db
        .from('patients')
        .select('id,mrn,name,sex,city,updated_at,ai_unverified,'
            'operations(id,surgery_date,procedure_category,euroscore2,syntax_score,discharge_status,mortality_30d,ai_unverified,deleted_at)')
        .filter('deleted_at', 'is', 'null');
    final s = q.replaceAll(RegExp(r'[,()%*]'), ' ').trim();
    if (s.isNotEmpty) {
      query = query.or('mrn.ilike.%$s%,name.ilike.%$s%,phone.ilike.%$s%,city.ilike.%$s%');
    }
    final rows = await query.order('updated_at', ascending: false).limit(300);
    return List<Map<String, dynamic>>.from(rows);
  }

  static Future<Map<String, dynamic>?> patientByMrn(String mrn) async {
    final clean = mrn.trim();
    if (clean.isEmpty) return null;
    final rows = await db.from('patients').select().ilike('mrn', clean).filter('deleted_at', 'is', 'null').limit(1);
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
  }

  static Future<Map<String, dynamic>> patient(String id) async {
    return Map<String, dynamic>.from(await db.from('patients').select().eq('id', id).single());
  }

  static Future<List<Map<String, dynamic>>> operationsOf(String patientId) async {
    final rows = await db
        .from('operations')
        .select('id,surgery_date,admission_date,procedure_category,urgency,euroscore2,syntax_score,discharge_status,ai_unverified')
        .eq('patient_id', patientId)
        .filter('deleted_at', 'is', 'null')
        .order('surgery_date', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  // ---------------- one case ----------------
  static Future<CaseData> loadCase(String opId) async {
    final op = Map<String, dynamic>.from(await db.from('operations').select().eq('id', opId).single());
    final p = await patient(op['patient_id'] as String);
    final fuRows = await db.from('followups').select().eq('operation_id', opId).filter('deleted_at', 'is', 'null').limit(1);
    final g = await db.from('grafts').select().eq('operation_id', opId).filter('deleted_at', 'is', 'null').order('position');
    final inr = await db.from('inr_readings').select().eq('operation_id', opId).filter('deleted_at', 'is', 'null').order('date');
    final people = <String, String>{};
    final ids = Fields.peopleColumn.values.map((c) => op[c]).whereType<String>().toSet().toList();
    if (ids.isNotEmpty) {
      final rows = await db.from('surgeons').select('id,name').inFilter('id', ids);
      final names = {for (final r in rows) r['id'] as String: r['name'] as String};
      Fields.peopleColumn.forEach((k, col) {
        final id = op[col];
        if (id is String && names.containsKey(id)) people[k] = names[id]!;
      });
    }
    final fu = fuRows.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(fuRows.first);
    final ai = <String>{...((op['ai_unverified'] as List?)?.cast<String>() ?? []), ...((p['ai_unverified'] as List?)?.cast<String>() ?? [])};
    return CaseData(
      patientId: p['id'] as String,
      opId: opId,
      followupId: fu['id'] as String?,
      patient: p,
      op: op,
      fu: fu,
      people: people,
      grafts: List<Map<String, dynamic>>.from(g.map((e) => Map<String, dynamic>.from(e))),
      inr: List<Map<String, dynamic>>.from(inr.map((e) => Map<String, dynamic>.from(e))),
      ai: ai,
    );
  }

  static dynamic _clean(FieldDef f, dynamic v) {
    if (v == null) return null;
    if (v is String && v.trim().isEmpty) return null;
    if (f.type == 'n') return v is num ? v : num.tryParse(v.toString());
    return v;
  }

  /// Saves the whole case. Calculated scores come back from the database afterwards.
  static Future<CaseData> saveCase(CaseData c) async {
    final mrn = (c.patient['mrn'] as String?)?.trim() ?? '';
    if (mrn.isEmpty) throw SaveException('Please enter the MR / Hospital No. before saving.');
    if (c.isNewPatient) {
      final other = await patientByMrn(mrn);
      if (other != null && other['id'] != c.patientId) {
        throw SaveException('MR No. $mrn already belongs to ${other['name'] ?? 'another patient'}. Open that patient and add the surgery there.');
      }
    }
    final cache = await surgeons();
    try {
      final pRow = <String, dynamic>{'id': c.patientId};
      for (final k in Fields.patientKeys) {
        pRow[k] = _clean(Fields.byKey[k]!, c.patient[k]);
      }
      pRow['ai_unverified'] = c.ai.where(Fields.patientKeys.contains).toList();
      await db.from('patients').upsert(pRow);

      final oRow = <String, dynamic>{'id': c.opId, 'patient_id': c.patientId};
      for (final f in Fields.operationInputs) {
        oRow[f.k] = _clean(f, c.op[f.k]);
      }
      for (final e in Fields.peopleColumn.entries) {
        final name = c.people[e.key];
        oRow[e.value] = (name == null || name.trim().isEmpty) ? null : await surgeonIdFor(name, cache);
      }
      for (final k in ['syntax_dominance', 'syntax_diffuse']) {
        if (c.op.containsKey(k)) oRow[k] = c.op[k];
      }
      oRow['ai_unverified'] = c.ai.where((k) => !Fields.patientKeys.contains(k)).toList();
      await db.from('operations').upsert(oRow);

      final fuHasData = Fields.followupKeys.any((k) => c.isFilled(k));
      if (fuHasData || c.followupId != null) {
        c.followupId ??= newId();
        final fRow = <String, dynamic>{'id': c.followupId, 'patient_id': c.patientId, 'operation_id': c.opId};
        for (final k in Fields.followupKeys) {
          fRow[k] = _clean(Fields.byKey[k]!, c.fu[k]);
        }
        await db.from('followups').upsert(fRow);
      }

      final now = DateTime.now().toUtc().toIso8601String();
      final gRows = <Map<String, dynamic>>[];
      for (var i = 0; i < c.grafts.length; i++) {
        final g = c.grafts[i];
        if (!['conduit', 'target', 'config', 'flow', 'pi'].any((k) => g[k] != null && g[k].toString().isNotEmpty)) continue;
        g['id'] ??= newId();
        gRows.add({'id': g['id'], 'operation_id': c.opId, 'position': i, 'conduit': g['conduit'], 'target': g['target'],
          'config': g['config'], 'flow': _num(g['flow']), 'pi': _num(g['pi'])});
      }
      if (gRows.isNotEmpty) await db.from('grafts').upsert(gRows);
      if (c.removedGrafts.isNotEmpty) await db.from('grafts').update({'deleted_at': now}).inFilter('id', c.removedGrafts.toList());

      final iRows = <Map<String, dynamic>>[];
      for (final r in c.inr) {
        if (r['date'] == null || _num(r['inr']) == null) continue;
        r['id'] ??= newId();
        iRows.add({'id': r['id'], 'operation_id': c.opId, 'date': r['date'], 'inr': _num(r['inr']), 'dose': _num(r['dose']), 'note': r['note']});
      }
      if (iRows.isNotEmpty) await db.from('inr_readings').upsert(iRows);
      if (c.removedInr.isNotEmpty) await db.from('inr_readings').update({'deleted_at': now}).inFilter('id', c.removedInr.toList());
    } on PostgrestException catch (e) {
      if (e.code == '23505') throw SaveException('This MR No. is already used by another patient.');
      if (e.code == '23514') throw SaveException('One value is not an allowed option: ${e.message}');
      if (e.code == '42501') throw SaveException('Your login is not allowed to change records. Ask the owner to change your role.');
      throw SaveException('Could not save: ${e.message}');
    }
    final fresh = await loadCase(c.opId);
    return fresh;
  }

  static num? _num(dynamic v) => v == null ? null : (v is num ? v : num.tryParse(v.toString()));

  static Future<void> deleteOperation(String opId) async {
    await db.from('operations').update({'deleted_at': DateTime.now().toUtc().toIso8601String()}).eq('id', opId);
  }

  // ---------------- photo reading ----------------
  /// Sends photos to the server function in batches of 4 and merges the results.
  static Future<ScanResult> readPhotos(List<Uint8List> images, void Function(int done, int total) onProgress) async {
    final result = ScanResult();
    const batch = 4;
    final total = (images.length / batch).ceil();
    for (var b = 0; b < total; b++) {
      onProgress(b, total);
      final part = images.skip(b * batch).take(batch).map(base64Encode).toList();
      final FunctionResponse res;
      try {
        res = await db.functions.invoke('read-photos', body: {'images': part});
      } on FunctionException catch (e) {
        final d = e.details;
        final code = d is Map ? (d['error'] ?? '') : '';
        throw SaveException(switch (code) {
          'not_configured' => 'Photo reading is not switched on yet (the Claude API key is missing on the server).',
          'bad_api_key' => 'The Claude API key on the server was rejected.',
          'busy' => 'Claude is busy right now. Try again in a minute.',
          _ => 'Photo reading failed (${e.status}). Check the internet and try again.',
        });
      }
      final data = Map<String, dynamic>.from(res.data as Map);
      final fields = Map<String, dynamic>.from((data['fields'] as Map?) ?? {});
      fields.forEach((k, v) {
        final f = Fields.byKey[k];
        if (f == null) return;
        if (f.type == 'l') {
          final list = (result.fields[k] as List?) ?? [];
          result.fields[k] = [...list, ...(v as List)];
        } else if (!result.fields.containsKey(k)) {
          result.fields[k] = v;
        } else if (result.fields[k].toString().toLowerCase() != v.toString().toLowerCase()) {
          if (f.type == 'ta') {
            result.fields[k] = '${result.fields[k]}\n$v';
          } else {
            result.uncertain.add(k);
            result.alternatives.putIfAbsent(k, () => []).add(v.toString());
          }
        }
      });
      result.uncertain.addAll(((data['uncertain'] as List?) ?? []).cast<String>());
      final n = (data['notes'] as String?)?.trim() ?? '';
      if (n.isNotEmpty) result.notes.add(n);
    }
    onProgress(total, total);
    return result;
  }
}

class ScanResult {
  final Map<String, dynamic> fields = {};
  final Set<String> uncertain = {};
  final Map<String, List<String>> alternatives = {};
  final List<String> notes = [];
}
