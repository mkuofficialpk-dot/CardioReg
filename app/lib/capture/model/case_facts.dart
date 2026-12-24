// The few things the module is told about the record it reads for. It never opens the record itself.

class CaseFacts {
  const CaseFacts({this.names = const [], this.numbers = const [], this.dates = CaseDates.none});

  /// The patient's name and the father's or husband's name, as in the record.
  final List<String> names;

  /// MR number, phone, CNIC.
  final List<String> numbers;
  final CaseDates dates;

  static const none = CaseFacts();

  /// From the record's values. Empty ones are left out.
  factory CaseFacts.of(Map<String, Object?> data) {
    List<String> words(List<String> keys) => [
          for (final k in keys)
            if ('${data[k] ?? ''}'.trim().isNotEmpty) '${data[k]}'.trim(),
        ];
    return CaseFacts(
      names: words(const ['name', 'guardian']),
      numbers: words(const ['mrn', 'phone']),
      dates: CaseDates(surgery: '${data['surgery_date'] ?? ''}', admission: '${data['admission_date'] ?? ''}'),
    );
  }
}

/// Needed to tell a result before surgery from one after it. Saved with the session, unlike the names and numbers.
class CaseDates {
  const CaseDates({this.surgery = '', this.admission = ''});

  /// yyyy-mm-dd, or empty when not known.
  final String surgery, admission;

  static const none = CaseDates();
  bool get isEmpty => surgery.isEmpty && admission.isEmpty;

  Map<String, Object?> toJson() => {if (surgery.isNotEmpty) 'surgery': surgery, if (admission.isNotEmpty) 'admission': admission};
  static CaseDates fromJson(Map<String, Object?> j) =>
      CaseDates(surgery: j['surgery'] as String? ?? '', admission: j['admission'] as String? ?? '');

  @override
  bool operator ==(Object other) => other is CaseDates && other.surgery == surgery && other.admission == admission;
  @override
  int get hashCode => Object.hash(surgery, admission);
}
