// The note in a patient's record while pages are waiting (design v4 screen 42):
// "7 pages are waiting to be read. Unread pages are deleted in 6 days. [Continue]".
// Shows nothing when there is no open session, or if the module cannot open (the record is never affected).

import 'package:flutter/material.dart';

import '../capture_module.dart';
import '../model/cleanup_policy.dart';
import 'kit/capture_theme.dart';
import 'widgets.dart';

class CapturePendingNote extends StatefulWidget {
  const CapturePendingNote({super.key, required this.caseId, required this.onContinue, this.version = 0});
  final String caseId;
  final VoidCallback onContinue;

  /// Change it to look again (after the module closes).
  final int version;

  @override
  State<CapturePendingNote> createState() => _CapturePendingNoteState();
}

class _CapturePendingNoteState extends State<CapturePendingNote> {
  late Future<String?> _text = _load();

  @override
  void didUpdateWidget(CapturePendingNote old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version || old.caseId != widget.caseId) _text = _load();
  }

  Future<String?> _load() async {
    try {
      final m = CaptureModule.instance;
      if (!await m.open()) return null;
      final session = await m.repository.openSessionFor(widget.caseId);
      if (session == null) return null;
      final pages = await m.repository.pages(session.id);
      if (pages.isEmpty) return null;
      final reads = await m.repository.sectionReads(session.id);
      final read = {for (final r in reads) ...r.readPageIds};
      final waiting = pages.where((p) => !read.contains(p.id)).length;
      final days = CleanupPolicy.daysLeft(session, await m.repository.settings(), DateTime.now().toUtc());
      final when = days <= 0 ? 'today' : (days == 1 ? 'tomorrow' : 'in $days days');
      if (waiting == 0) {
        return 'The file’s values are read and waiting for your check. Unchecked pages are deleted $when.';
      }
      return '${waiting == 1 ? '1 page is' : '$waiting pages are'} waiting to be read. Unread pages are deleted $when.';
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
        future: _text,
        builder: (context, snap) {
          final text = snap.data;
          if (text == null) return const SizedBox.shrink();
          return CaptureTheme(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              QuietNote(Icons.photo_camera_outlined, text),
              Padding(
                padding: const EdgeInsets.only(left: 31, bottom: 14),
                child: SoftButton(small: true, label: 'Continue', onPressed: widget.onContinue),
              ),
            ]),
          );
        },
      );
}
