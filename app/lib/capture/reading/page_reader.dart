// The one interface between the capture module and whatever reads pages (an AI provider chosen in Settings).
// The module never knows which provider it is; a new provider is a new class behind this interface.

import 'dart:typed_data';

import '../model/capture_section.dart';
import '../model/read_job.dart';
import '../model/section_read.dart';
import 'route_policy.dart';

class PageRequest {
  const PageRequest({required this.section, required this.jpeg, required this.route, required this.tier});
  final CaptureSection section;

  /// The page in its chosen look (the copy the reader is meant to read). Names and numbers are not covered here:
  /// covering identity details is the reader's job, before anything leaves the tablet.
  final Uint8List jpeg;

  /// The methods to use and what to check twice.
  final ReadRoute route;

  /// The tier to read on now. Differs from the route's own tier on a second try.
  final ReadTier tier;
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

  /// One line for the doctor ("the reader was busy").
  final String message;

  /// How long the provider asked to wait, when it said so.
  final Duration? retryAfter;
}

abstract interface class PageReader {
  /// Reads one page. Two pages may be read at the same time, on different tiers. [cancelled] is worth checking
  /// before each request. Must not throw: problems come back as [PageFailed].
  Future<PageOutcome> read(PageRequest request, {bool Function()? cancelled});
}

/// Used until a reader is chosen in Settings: says so plainly, reads nothing.
class NotSetUpReader implements PageReader {
  const NotSetUpReader();

  @override
  Future<PageOutcome> read(PageRequest request, {bool Function()? cancelled}) async =>
      const PageFailed(ReadFailure.notSetUp, 'no reader is set up yet. Choose one in Settings, Reading');
}
