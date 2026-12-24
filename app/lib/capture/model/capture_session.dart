import 'capture_section.dart';
import 'case_facts.dart';
import 'look.dart';

/// Where a whole capture session is.
enum SessionState {
  open('open'),
  done('done');

  const SessionState(this.id);
  final String id;
  static SessionState fromId(String? id) => values.firstWhere((s) => s.id == id, orElse: () => SessionState.open);
}

/// One patient's file being captured. There is at most one open session per record.
class CaptureSession {
  const CaptureSession({
    required this.id,
    required this.caseId,
    required this.createdAt,
    required this.updatedAt,
    this.state = SessionState.open,
    this.remindedAt,
    this.defaultLooks = const {},
    this.dates = CaseDates.none,
  });

  final String id;

  /// The CardioReg record this file belongs to. The module never reads the record itself.
  final String caseId;
  final DateTime createdAt;

  /// Last time a page was added, moved or changed. Cleanup counts from here.
  final DateTime updatedAt;
  final SessionState state;

  /// When the "deleted tomorrow" reminder was shown, so it is shown once.
  final DateTime? remindedAt;

  /// Default look per section, when the user changed it from [Look.standard].
  final Map<CaptureSection, Look> defaultLooks;

  /// The record's dates when it was last opened here, so that reading can go on after a restart.
  final CaseDates dates;

  Look defaultLookFor(CaptureSection s) => defaultLooks[s] ?? Look.standard;

  CaptureSession copyWith({
    DateTime? updatedAt,
    SessionState? state,
    DateTime? remindedAt,
    Map<CaptureSection, Look>? defaultLooks,
    CaseDates? dates,
  }) =>
      CaptureSession(
        id: id,
        caseId: caseId,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        state: state ?? this.state,
        remindedAt: remindedAt ?? this.remindedAt,
        defaultLooks: defaultLooks ?? this.defaultLooks,
        dates: dates ?? this.dates,
      );

  Map<String, String> defaultLooksToJson() => {for (final e in defaultLooks.entries) e.key.id: e.value.id};

  static Map<CaptureSection, Look> defaultLooksFromJson(Map<String, Object?>? j) => {
        for (final e in (j ?? const {}).entries) CaptureSection.fromId(e.key): Look.fromId(e.value?.toString()),
      };
}
