// Words shown by the module, in one place so wording stays consistent and is easy to change.

import '../model/capture_section.dart';
import '../model/quality.dart';
import '../model/writing.dart';

class Copy {
  const Copy._();

  static String pages(int n) => n == 1 ? '1 page' : '$n pages';

  static String emptyTitle(CaptureSection s) => switch (s) {
        CaptureSection.icu => 'Add the ICU flow sheets',
        CaptureSection.operation => 'Add the operation notes and perfusion record',
        CaptureSection.labs => 'Add the lab reports',
        CaptureSection.echoCath => 'Add the echo and cath reports',
        CaptureSection.discharge => 'Add the discharge summary',
        CaptureSection.history => 'Add the admission and history notes',
        CaptureSection.followUp => 'Add the follow-up visit notes',
        CaptureSection.notSure => 'Add pages you are not sure about',
      };

  static String emptyBody(CaptureSection s) => s == CaptureSection.notSure
      ? 'Put any page here. You can move pages to the right section later.'
      : 'Photograph them, or add photos and PDFs you already have. You can mix all three.';

  /// Banner sentence for a page with [issue] ("Page 3 is blurry.").
  static String issueTitle(int number, QualityIssue issue) => switch (issue) {
        QualityIssue.blurry => 'Page $number is blurry.',
        QualityIssue.dark => 'Page $number is dark.',
        QualityIssue.glare => 'Page $number has glare.',
        QualityIssue.lowContrast => 'Page $number is faint.',
        QualityIssue.small => 'Page $number is a small photo.',
        QualityIssue.repeat => 'Page $number looks the same as another page.',
        QualityIssue.unchecked => 'Page $number could not be checked.',
      };

  /// Pages finish in any order, so this counts them instead of naming one.
  static String readingProgress(int done, int total) => 'Reading, $done of ${pages(total)} done';

  static const queueNote = 'ICU sheets are read first, then other handwritten pages. Printed pages are read alongside.';

  static const checkingNote = 'Checking sharpness, light, glare and repeats.';
  static String writing(Writing w) => switch (w) {
        Writing.printed => 'Printed',
        Writing.handwritten => 'Handwritten',
      };

  static const readHint = 'Or read each section from inside it as soon as it is complete.';
  static const lookFooter = 'The reader reads the look you choose. The untouched photo is kept only as a backup.';
}
