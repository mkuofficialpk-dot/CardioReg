import '../../fields.dart';

/// What a line of the audit log is about, for the filters above it.
enum AuditKind { all, changes, deleted, exports, unlocks }

/// One line of the audit log in plain words. Unknown actions keep the word they were saved with.
class AuditLine {
  AuditLine(Map<String, Object?> row, {String? mrn})
      : at = DateTime.tryParse('${row['at']}')?.toLocal(),
        person = '${row['person'] ?? ''}',
        _action = '${row['action'] ?? ''}',
        _detail = '${row['detail'] ?? ''}',
        _mrn = mrn ?? '';

  final DateTime? at;
  final String person;
  final String _action, _detail, _mrn;

  static const _kinds = {
    'delete': AuditKind.deleted,
    'deleted forever': AuditKind.deleted,
    'export': AuditKind.exports,
    'analysis exported': AuditKind.exports,
    'sent to Claude': AuditKind.exports,
    'unlock': AuditKind.unlocks,
    'wrong PIN': AuditKind.unlocks,
  };

  AuditKind get kind => _action.startsWith('case summary') ? AuditKind.exports : _kinds[_action] ?? AuditKind.changes;

  String get text {
    final (words, more) = switch (_action) {
      'create' => ('Added a patient', _mr(_detail)),
      'edit' => ('Changed ${_fields(_detail)}', _mr(_mrn)),
      'delete' => ('Deleted a record', _mr(_detail.isEmpty ? _mrn : _detail)),
      'restore' when _detail.contains('from backup') => ('Restored from a backup', _detail.split(' from backup').first),
      'restore' => ('Brought back a record', _mr(_detail.isEmpty ? _mrn : _detail)),
      'deleted forever' => ('Deleted a record forever', _mr(_detail)),
      'unlock' => (_detail.isEmpty ? 'Unlocked the app' : 'Unlocked with ${_detail == 'PIN' ? 'the PIN' : 'a $_detail'}', ''),
      'wrong PIN' => ('Wrong PIN', _detail),
      'export' => ('Exported data', _detail),
      'import' => ('Imported values', [_detail, _mr(_mrn)].where((s) => s.isNotEmpty).join(' · ')),
      'person added' => ('Added a person', _detail),
      'person removed' => ('Removed a person', _detail),
      'backup' => ('Saved an extra backup copy', _detail),
      'automatic backup on' => ('Turned on automatic backup', _detail),
      'automatic backup off' => ('Turned off automatic backup', ''),
      'fingerprint on' => ('Turned on fingerprint unlock', ''),
      'fingerprint off' => ('Turned off fingerprint unlock', ''),
      'screenshots allowed' => ('Allowed screenshots', ''),
      'screenshots blocked' => ('Blocked screenshots', ''),
      _ => ('${_action.isEmpty ? '' : _action[0].toUpperCase()}${_action.isEmpty ? '' : _action.substring(1)}', _detail),
    };
    return more.isEmpty ? words : '$words · $more';
  }

  static String _mr(String mrn) => mrn.isEmpty ? '' : 'MR $mrn';

  /// "CPB time and 3 more"
  static String _fields(String keys) {
    final list = [for (final k in keys.split(', ')) if (k.isNotEmpty) Fields.byKey[k]?.label ?? k];
    return switch (list.length) {
      0 => 'a record',
      1 => list.single,
      2 => '${list.first} and ${list.last}',
      final n => '${list.first} and ${n - 1} more',
    };
  }
}
