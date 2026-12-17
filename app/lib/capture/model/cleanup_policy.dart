// Which sessions to delete, and which to remind about. Pure: the store runs it, the clock is passed in.

import 'capture_session.dart';
import 'capture_settings.dart';

class CleanupPlan {
  const CleanupPlan({this.delete = const [], this.remind = const []});

  /// Sessions whose unread pages are past the limit.
  final List<CaptureSession> delete;

  /// Sessions that will be deleted within a day and have not been reminded yet.
  final List<CaptureSession> remind;

  bool get isEmpty => delete.isEmpty && remind.isEmpty;
}

class CleanupPolicy {
  const CleanupPolicy._();

  /// The moment a session's unread pages are deleted.
  static DateTime deleteAt(CaptureSession s, CaptureSettings settings) =>
      s.updatedAt.add(Duration(days: settings.deleteAfterDays));

  /// Whole days left before deletion (0 = today). Shown on the record: "deleted in 6 days".
  static int daysLeft(CaptureSession s, CaptureSettings settings, DateTime now) {
    final left = deleteAt(s, settings).difference(now);
    if (left.isNegative) return 0;
    return (left.inHours / 24).ceil();
  }

  static CleanupPlan plan(Iterable<CaptureSession> sessions, CaptureSettings settings, DateTime now) {
    final delete = <CaptureSession>[];
    final remind = <CaptureSession>[];
    for (final s in sessions) {
      if (s.state == SessionState.done) {
        // Values already added: photos go now unless the user keeps them.
        if (!settings.keepPhotosAfterConfirming) delete.add(s);
        continue;
      }
      final at = deleteAt(s, settings);
      if (!now.isBefore(at)) {
        delete.add(s);
      } else if (settings.remindDayBefore &&
          s.remindedAt == null &&
          at.difference(now) <= const Duration(days: 1)) {
        remind.add(s);
      }
    }
    return CleanupPlan(delete: delete, remind: remind);
  }
}
