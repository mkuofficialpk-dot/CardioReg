// One page waiting to be read, being read, or read and waiting for the rest of its section. Pure data.
//
// Jobs are saved, so closing the app never loses a page that was already read. They are deleted as soon as their
// section's values are put together.

import 'capture_section.dart';
import 'section_read.dart';

/// How strong a model a page needs. Which model that is belongs to the reader, not to the queue.
enum ReadTier {
  fast('fast', ReadLane.fast),
  strong('strong', ReadLane.strong),

  /// As strong, but from a different provider than the first try.
  strongOther('strong_other', ReadLane.strong);

  const ReadTier(this.id, this.lane);
  final String id;
  final ReadLane lane;

  static ReadTier? fromId(String? id) {
    for (final t in values) {
      if (t.id == id) return t;
    }
    return null;
  }
}

/// The two lines pages wait in. Each reads one page at a time, side by side with the other.
enum ReadLane { strong, fast }

enum JobState {
  waiting('waiting'),
  reading('reading'),
  done('done'),
  failed('failed');

  const JobState(this.id);
  final String id;
  static JobState fromId(String? id) => values.firstWhere((s) => s.id == id, orElse: () => JobState.waiting);

  bool get isFinished => this == done || this == failed;
}

/// A reader's answer for one page: the contract format, with "page": 1 meaning this page.
class PageAnswer {
  const PageAnswer(this.result, {this.doubts = const []});
  final Map<String, Object?> result;

  /// Why the answer looks doubtful ("no hourly values came back"). Empty when it looks right.
  final List<String> doubts;
}

class ReadJob {
  const ReadJob({
    required this.pageId,
    required this.sessionId,
    required this.section,
    required this.position,
    required this.queuedAt,
    this.state = JobState.waiting,
    this.route,
    this.tier,
    this.secondTry = false,
    this.answer,
    this.failure,
    this.failureText,
  });

  final String pageId;
  final String sessionId;
  final CaptureSection section;

  /// The page's place in its section when it was queued.
  final int position;
  final DateTime queuedAt;
  final JobState state;

  /// The route's name and the tier to read on now. Null until the page has been looked at.
  final String? route;
  final ReadTier? tier;

  /// The first answer looked doubtful and the page is being read once more. Never more than once.
  final bool secondTry;

  /// The best answer so far.
  final PageAnswer? answer;
  final ReadFailure? failure;
  final String? failureText;

  bool get isRouted => tier != null;

  ReadJob copyWith({JobState? state, ReadTier? tier, bool? secondTry, PageAnswer? answer}) => ReadJob(
        pageId: pageId,
        sessionId: sessionId,
        section: section,
        position: position,
        queuedAt: queuedAt,
        state: state ?? this.state,
        route: route,
        tier: tier ?? this.tier,
        secondTry: secondTry ?? this.secondTry,
        answer: answer ?? this.answer,
      );

  /// Sends the page down a route, or back to be looked at again (both null).
  ReadJob routed(String? route, ReadTier? tier) => ReadJob(
        pageId: pageId,
        sessionId: sessionId,
        section: section,
        position: position,
        queuedAt: queuedAt,
        route: route,
        tier: tier,
      );

  ReadJob failedWith(ReadFailure failure, String text) => ReadJob(
        pageId: pageId,
        sessionId: sessionId,
        section: section,
        position: position,
        queuedAt: queuedAt,
        state: JobState.failed,
        route: route,
        tier: tier,
        secondTry: secondTry,
        answer: answer,
        failure: failure,
        failureText: text,
      );
}
