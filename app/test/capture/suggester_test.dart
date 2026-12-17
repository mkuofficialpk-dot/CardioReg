import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/processing/section_suggester.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const s = SectionSuggester();

  test('printed reports go to their section', () {
    expect(
        s.suggest('CITY LABORATORY  Department of Haematology\nTest name  Result  Normal range\n'
                'Haemoglobin 11.2 g/dL  Platelet count 221000  Creatinine 1.1 mg/dL')
            .section,
        CaptureSection.labs);
    expect(
        s.suggest('ECHOCARDIOGRAPHY REPORT\nM-mode: LVIDd 52 mm  LVEF 35-40%\nDoppler: mild mitral regurgitation, '
                'trivial tricuspid regurgitation. Conclusion: LV dysfunction')
            .section,
        CaptureSection.echoCath);
    expect(
        s.suggest('DISCHARGE SUMMARY\nDate of admission 02/11  Date of discharge 12/11\nHospital course uneventful. '
                'Discharge medications: aspirin, atorvastatin')
            .section,
        CaptureSection.discharge);
    expect(
        s.suggest('PERFUSION RECORD  Cardiopulmonary bypass time 92 min  Cross clamp 61 min  '
                'Cardioplegia cold blood  Heparin 30000 IU  Protamine 300 mg')
            .section,
        CaptureSection.operation);
  });

  test('handwritten pages (little printed text) get no suggestion', () {
    final r = s.suggest('Hb 11  Cr 1.1  BP');
    expect(r.section, isNull);
    expect(r.handwritten, isTrue);
  });

  test('no clear winner, no suggestion', () {
    final r = s.suggest('Patient seen today. The weather was fine and the family asked about the next appointment '
        'time at the hospital reception desk on the ground floor.');
    expect(r.section, isNull);
    expect(r.handwritten, isFalse);
  });

  test('whole words only: "lad" inside "ladder" does not count', () {
    expect(s.suggest('ladder ladder ladder ladder ladder ladder ladder ladder ladder ladder ladder ladder').section,
        isNull);
  });
}
