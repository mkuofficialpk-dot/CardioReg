// The one interface between the capture module and whatever reads pages (an AI provider chosen in Settings).
// The module never knows which provider it is; a new provider is a new class behind this interface.

import 'dart:typed_data';

import '../model/capture_section.dart';
import '../model/section_read.dart';

class ReadPageInput {
  const ReadPageInput(this.number, this.jpeg);

  /// 1-based, in the order sent; the result's "page" numbers refer to it.
  final int number;

  /// The page in its chosen look (the copy the reader is meant to read). Never names or numbers covered here:
  /// covering identity details is the reader's job, before anything leaves the tablet.
  final Uint8List jpeg;
}

class ReadRequest {
  const ReadRequest({required this.section, required this.pages});
  final CaptureSection section;
  final List<ReadPageInput> pages;
}

sealed class ReadOutcome {
  const ReadOutcome();
}

/// The reader's answer in the contract format: {"cardioreg": {...}, "evidence": {...}}.
class ReadDone extends ReadOutcome {
  const ReadDone(this.result);
  final Map<String, Object?> result;
}

class ReadFailed extends ReadOutcome {
  const ReadFailed(this.failure, this.message);
  final ReadFailure failure;

  /// One line for the doctor ("the reader was busy").
  final String message;
}

abstract interface class SectionReader {
  /// Reads one section. [onPage] reports progress (pages done); [cancelled] is checked between pages.
  /// Must not throw: problems come back as [ReadFailed].
  Future<ReadOutcome> read(ReadRequest request, {void Function(int done)? onPage, bool Function()? cancelled});
}

/// Used until a reader is chosen in Settings: says so plainly, reads nothing.
class NotSetUpReader implements SectionReader {
  const NotSetUpReader();

  @override
  Future<ReadOutcome> read(ReadRequest request, {void Function(int done)? onPage, bool Function()? cancelled}) async =>
      const ReadFailed(ReadFailure.notSetUp, 'no reader is set up yet. Choose one in Settings, Reading');
}
