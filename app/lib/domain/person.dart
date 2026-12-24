import 'case_record.dart';

/// Someone in the team, and what their role lets them do. The repositories check these rules, not only the screens.
class Person {
  final String id, name, role;
  const Person(this.id, this.name, this.role);
  bool get canDelete => role == Roles.consultant || role == Roles.registrar;
  bool get canManageTeam => role == Roles.consultant;

  /// Registrars see only cases they entered, operated or assisted. Everyone else sees all.
  bool canSee(CaseRecord c) =>
      role != Roles.registrar || c.createdBy == name || c.data['surgeon'] == name || c.data['assistant'] == name;
  String get initials {
    final parts = name.replaceAll('Dr.', '').trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }
}

class Roles {
  static const consultant = 'Consultant · full access';
  static const registrar = 'Registrar · own cases';
  static const entry = 'Data entry only';
  static const all = [consultant, registrar, entry];
}
