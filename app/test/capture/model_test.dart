import 'package:cardioreg/capture/model/capture_page.dart';
import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/model/capture_session.dart';
import 'package:cardioreg/capture/model/capture_settings.dart';
import 'package:cardioreg/capture/model/look.dart';
import 'package:cardioreg/capture/model/quality.dart';
import 'package:cardioreg/capture/store/rows.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sections', () {
    test('ids are unique and unknown ids fall back to Not sure', () {
      final ids = [for (final s in CaptureSection.values) s.id];
      expect(ids.toSet().length, ids.length);
      expect(CaptureSection.fromId('from_a_newer_app'), CaptureSection.notSure);
      expect(CaptureSection.fromId(null), CaptureSection.notSure);
    });

    test("every reader page type belongs to exactly one section", () {
      const readerTypes = {
        'clinic_note', 'lab_report', 'echo_report', 'cath_report', 'op_note', 'perfusion_record',
        'icu_flow_sheet', 'discharge_summary', 'followup_note', 'other',
      };
      final all = [for (final s in CaptureSection.values) ...s.pageTypes];
      expect(all.toSet(), readerTypes);
      expect(all.length, readerTypes.length);
    });

    test('ICU is read first', () {
      expect([for (final s in CaptureSection.values) if (s.readFirst) s], [CaptureSection.icu]);
    });
  });

  group('quality', () {
    QualityReport judge({double sharp = 200, double bright = 170, double contrast = 50, double glare = 0, int side = 3000}) =>
        QualityReport.judge(sharpness: sharp, brightness: bright, contrast: contrast, glare: glare, longSidePx: side);

    test('a good page has no issues', () => expect(judge().isSharp, isTrue));

    test('lab thresholds: warn below 60, suggest retake below 25', () {
      expect(judge(sharp: 59).issues, {QualityIssue.blurry});
      expect(judge(sharp: 59).retakeSuggested, isFalse);
      expect(judge(sharp: 24).retakeSuggested, isTrue);
      expect(judge(sharp: 60).issues, isEmpty);
    });

    test('dark, glare, faint and small are found', () {
      expect(judge(bright: 80).issues, {QualityIssue.dark});
      expect(judge(bright: 50).retakeSuggested, isTrue);
      expect(judge(glare: 0.05).issues, {QualityIssue.glare});
      expect(judge(contrast: 10).issues, {QualityIssue.lowContrast});
      expect(judge(side: 800).issues, {QualityIssue.small});
    });

    test('survives a save and load', () {
      final q = judge(sharp: 40).withRepeat();
      final back = QualityReport.fromJson(q.toJson());
      expect(back.issues, {QualityIssue.blurry, QualityIssue.repeat});
      expect(back.sharpness, 40);
      expect(QualityReport.fromJson(null).isPending, isTrue);
    });
  });

  group('settings', () {
    test('defaults: 7 days, remind on, photos not kept', () {
      const s = CaptureSettings.defaults;
      expect([s.deleteAfterDays, s.remindDayBefore, s.keepPhotosAfterConfirming], [7, true, false]);
    });

    test('a value outside the choices falls back to the default', () {
      expect(CaptureSettings.fromJson({'delete_after_days': 999}).deleteAfterDays, 7);
      expect(CaptureSettings.fromJson({'delete_after_days': 14}).deleteAfterDays, 14);
    });
  });

  group('rows', () {
    test('a session survives a save and load', () {
      final s = CaptureSession(
        id: 's1',
        caseId: 'case-9',
        createdAt: DateTime.utc(2026, 12, 10, 8),
        updatedAt: DateTime.utc(2026, 12, 11, 9),
        remindedAt: DateTime.utc(2026, 12, 17),
        defaultLooks: {CaptureSection.labs: Look.blackWhite},
      );
      final back = Rows.sessionFrom(Rows.session(s));
      expect(back.caseId, 'case-9');
      expect(back.updatedAt, s.updatedAt);
      expect(back.remindedAt, s.remindedAt);
      expect(back.defaultLookFor(CaptureSection.labs), Look.blackWhite);
      expect(back.defaultLookFor(CaptureSection.icu), Look.enhanced);
    });

    test('a page survives a save and load', () {
      final p = CapturePage(
        id: 'p1',
        sessionId: 's1',
        section: CaptureSection.echoCath,
        position: 3,
        source: PageSource.file,
        look: Look.original,
        quality: QualityReport.judge(sharpness: 30, brightness: 150, contrast: 40, glare: 0, longSidePx: 2400),
        state: PageState.addedAfterRead,
        createdAt: DateTime.utc(2026, 12, 17, 10),
        hash: '0123456789abcdef',
        sourceName: 'Echo_Nov.pdf, page 2',
        lookSet: true,
        quarterTurns: 3,
      );
      final back = Rows.pageFrom(Rows.page(p));
      expect(back, p);
      expect(back.quality.issues, {QualityIssue.blurry});
      expect(back.sourceName, 'Echo_Nov.pdf, page 2');
    });

    test('a damaged JSON column does not crash loading', () {
      final row = Rows.page(CapturePage(
        id: 'p2',
        sessionId: 's1',
        section: CaptureSection.icu,
        position: 0,
        source: PageSource.scanner,
        look: Look.standard,
        quality: QualityReport.pending,
        state: PageState.added,
        createdAt: DateTime.utc(2026, 12, 17),
      ))
        ..['quality'] = '{not json';
      expect(Rows.pageFrom(row).quality.isPending, isTrue);
    });
  });
}
