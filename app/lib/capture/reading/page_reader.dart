// The one interface between the capture module and whatever reads pages (an AI provider chosen in Settings).
// The module never knows which provider it is; a new provider is a new class behind this interface.

import '../model/capture_section.dart';
import '../model/case_facts.dart';
import '../model/read_job.dart';
import '../model/section_read.dart';
import 'covered_page.dart';
import 'route_policy.dart';

class PageRequest {
  const PageRequest({required this.section, required this.page, required this.route, required this.tier, this.dates = CaseDates.none});
  final CaptureSection section;

  /// The page in its chosen look, with the names and numbers already covered.
  final CoveredPage page;

  /// The methods to use and what to check twice.
  final ReadRoute route;

  /// The tier to read on now. Differs from the route's own tier on a second try.
  final ReadTier tier;

  /// The record's dates, for a sheet that has none written on it.
  final CaseDates dates;
}

sealed class PageOutcome {
  const PageOutcome();
}

class PageRead extends PageOutcome {
  const PageRead(this.answer);
  final PageAnswer answer;
}

class PageFailed extends PageOutcome {
  const PageFailed(this.failure, this.message, {this.retryAfter});
  final ReadFailure failure;

  static const notSetUp = PageFailed(ReadFailure.notSetUp, 'no AI is added yet. Add one in Settings, AI for reading');

  /// One line for the doctor ("the reader was busy").
  final String message;

  /// How long the provider asked to wait, when it said so.
  final Duration? retryAfter;
}

abstract interface class PageReader {
  /// False until the user has chosen something that can read. Pages then stay where they are.
  Future<bool> get isSetUp;

  /// Reads one page. Two pages may be read at the same time, on different tiers. [cancelled] is worth checking
  /// before each request. Must not throw: problems come back as [PageFailed].
  Future<PageOutcome> read(PageRequest request, {bool Function()? cancelled});
}

/// Used until a reader is chosen in Settings: says so plainly, reads nothing.
class NotSetUpReader implements PageReader {
  const NotSetUpReader();

  @override
  Future<bool> get isSetUp async => false;

  @override
  Future<PageOutcome> read(PageRequest request, {bool Function()? cancelled}) async => PageFailed.notSetUp;
}
