// Puts the answers of a section's pages together into one result. On the tablet, no network.

import '../model/capture_section.dart';
import '../model/read_job.dart';
import 'result_merge.dart';

abstract interface class SectionAssembler {
  /// [pages] in page order; null for a page that could not be read. In the result, page 1 is the first of them.
  Map<String, Object?> assemble(CaptureSection section, List<PageAnswer?> pages);
}

/// Adds page after page: the first value read stays, a page that disagrees turns it red with both readings shown.
class MergeAssembler implements SectionAssembler {
  const MergeAssembler();

  @override
  Map<String, Object?> assemble(CaptureSection section, List<PageAnswer?> pages) {
    var out = const <String, Object?>{};
    for (final (i, page) in pages.indexed) {
      out = ResultMerge.addPages(out, page?.result ?? _unread, i);
    }
    return out;
  }

  /// Never silent: the doctor sees that the page's values are missing.
  static const _unread = <String, Object?>{
    'evidence': {
      'unreadable': [
        {'what': 'The whole page', 'page': 1},
      ],
    },
  };
}
