// Where each section is in reading, and what the doctor has checked there. Pure data.

import 'capture_section.dart';

enum ReadState {
  /// Has pages, not read yet (or reading was cancelled).
  notRead('not_read'),

  /// In the queue.
  waiting('waiting'),
  reading('reading'),
  read('read'),
  failed('failed');

  const ReadState(this.id);
  final String id;
  static ReadState fromId(String? id) => values.firstWhere((s) => s.id == id, orElse: () => ReadState.notRead);
}

/// Why reading failed, so the screen can say what to do.
enum ReadFailure {
  /// No internet: the section waits and continues by itself.
  offline('offline'),

  /// The reader was busy or limited the number of requests: Retry.
  busy('busy'),

  /// No reader is set up in Settings yet.
  notSetUp('not_set_up'),

  /// Someone has to look at what is covered first. The page has not left the tablet.
  cover('cover'),
  other('other');

  const ReadFailure(this.id);
  final String id;
  static ReadFailure fromId(String? id) => values.firstWhere((s) => s.id == id, orElse: () => ReadFailure.other);
}

class SectionRead {
  const SectionRead({
    required this.sessionId,
    required this.section,
    required this.state,
    required this.updatedAt,
    this.failure,
    this.failureText,
    this.result,
    this.edits = const {},
    this.confirmed = const {},
    this.readPageIds = const [],
  });

  final String sessionId;
  final CaptureSection section;
  final ReadState state;
  final DateTime updatedAt;
  final ReadFailure? failure;
  final String? failureText;

  /// What the reader returned: {"cardioreg": {...import format...}, "evidence": {...}} (reader contract).
  /// Never changed after reading; the doctor's changes are in [edits].
  final Map<String, Object?>? result;

  /// Values the doctor typed or changed, by field key ('_icu' holds the checked ICU stay).
  final Map<String, Object?> edits;

  /// Field keys the doctor confirmed in this section (shown with a green tick in the final review).
  final Set<String> confirmed;

  /// The pages the reader saw, in order: page n of the result is readPageIds[n - 1].
  final List<String> readPageIds;

  static SectionRead initial(String sessionId, CaptureSection s, DateTime now) =>
      SectionRead(sessionId: sessionId, section: s, state: ReadState.notRead, updatedAt: now);

  SectionRead copyWith({
    ReadState? state,
    DateTime? updatedAt,
    ReadFailure? failure,
    String? failureText,
    bool clearFailure = false,
    Map<String, Object?>? result,
    Map<String, Object?>? edits,
    Set<String>? confirmed,
    List<String>? readPageIds,
  }) =>
      SectionRead(
        sessionId: sessionId,
        section: section,
        state: state ?? this.state,
        updatedAt: updatedAt ?? this.updatedAt,
        failure: clearFailure ? null : (failure ?? this.failure),
        failureText: clearFailure ? null : (failureText ?? this.failureText),
        result: result ?? this.result,
        edits: edits ?? this.edits,
        confirmed: confirmed ?? this.confirmed,
        readPageIds: readPageIds ?? this.readPageIds,
      );
}
