import 'capture_section.dart';
import 'look.dart';
import 'quality.dart';
import 'writing.dart';

/// Where a page came from.
enum PageSource {
  scanner('scanner'),
  photo('photo'),
  file('file');

  const PageSource(this.id);
  final String id;
  static PageSource fromId(String? id) => values.firstWhere((s) => s.id == id, orElse: () => PageSource.file);
}

/// Where a page is in its life.
enum PageState {
  /// Added, not read yet.
  added('added'),

  /// Sent to the reader.
  read('read'),

  /// Added after its section was read ("New").
  addedAfterRead('new');

  const PageState(this.id);
  final String id;
  static PageState fromId(String? id) => values.firstWhere((s) => s.id == id, orElse: () => PageState.added);
}

/// One page of the patient's file. Immutable: every change makes a copy ([copyWith]).
///
/// The photo itself is never held here, only the names of its two encrypted files in the page vault.
class CapturePage {
  const CapturePage({
    required this.id,
    required this.sessionId,
    required this.section,
    required this.position,
    required this.source,
    required this.look,
    required this.quality,
    required this.state,
    required this.createdAt,
    this.hash,
    this.sourceName,
    this.lookSet = false,
    this.quarterTurns = 0,
    this.printedLetters,
    this.writingChoice,
  });

  final String id;
  final String sessionId;
  final CaptureSection section;

  /// Order inside its section, 0-based. Kept dense (0, 1, 2 …) by the store.
  final int position;
  final PageSource source;
  final Look look;
  final QualityReport quality;
  final PageState state;
  final DateTime createdAt;

  /// True when the user chose this page's look; false while it follows the section's default.
  final bool lookSet;

  /// Clockwise quarter turns the user applied (Rotate), 0-3. The original photo is never changed.
  final int quarterTurns;

  /// Letters recognised as print on this tablet; null until measured. Kept as a count, not a verdict, so a better
  /// rule (or a move to another section) applies to pages already added.
  final int? printedLetters;

  /// The user said how the page is written; null while it follows what was measured.
  final Writing? writingChoice;

  /// Image hash for the repeat check (64 hex characters), null until measured.
  final String? hash;

  /// File name or "Labs_10Nov.pdf, page 5", for the user; never sent to the reader.
  final String? sourceName;

  /// Vault file names. Fixed by the page id, so they never need storing separately.
  String get originalFile => '$id.orig';
  String get lookFile => '$id.look';

  /// The last two take a function so that null can be set: `printedLetters: () => null`.
  CapturePage copyWith({
    CaptureSection? section,
    int? position,
    Look? look,
    QualityReport? quality,
    PageState? state,
    String? hash,
    bool? lookSet,
    int? quarterTurns,
    int? Function()? printedLetters,
    Writing? Function()? writingChoice,
  }) =>
      CapturePage(
        id: id,
        sessionId: sessionId,
        section: section ?? this.section,
        position: position ?? this.position,
        source: source,
        look: look ?? this.look,
        quality: quality ?? this.quality,
        state: state ?? this.state,
        createdAt: createdAt,
        hash: hash ?? this.hash,
        sourceName: sourceName,
        lookSet: lookSet ?? this.lookSet,
        quarterTurns: (quarterTurns ?? this.quarterTurns) % 4,
        printedLetters: printedLetters == null ? this.printedLetters : printedLetters(),
        writingChoice: writingChoice == null ? this.writingChoice : writingChoice(),
      );

  @override
  bool operator ==(Object other) =>
      other is CapturePage &&
      other.id == id &&
      other.section == section &&
      other.position == position &&
      other.look == look &&
      other.state == state &&
      other.hash == hash &&
      other.lookSet == lookSet &&
      other.quarterTurns == quarterTurns &&
      other.printedLetters == printedLetters &&
      other.writingChoice == writingChoice;

  @override
  int get hashCode => Object.hash(id, section, position, look, state, hash);
}
