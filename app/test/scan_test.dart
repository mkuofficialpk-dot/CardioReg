import 'package:flutter_test/flutter_test.dart';
import 'package:cardioreg/data/scan_parser.dart';

void main() {
  test('finds lab values on a typical printed report', () {
    final (r, src) = ScanParser.parse([
      [
        'CITY LAB · Patient: XXXX',
        'MR No: MR-240866   Age: 48 Years   Sex: Female',
        'Haemoglobin 11.8 g/dL',
        'HbA1c 6.2 %',
        'S. Creatinine 1.4 mg/dL',
        'Platelet Count 210 x10^3/uL',
        'INR 1.1',
      ],
    ]);
    expect(r.values['mrn'], 'MR-240866');
    expect(r.values['age'], 48);
    expect(r.values['sex'], 'Female');
    expect(r.values['hb'], 11.8);
    expect(r.values['hba1c'], 6.2);
    expect(r.values['creatinine'], 1.4);
    expect(r.values['platelets'], 210);
    expect(r.values['inr_preop'], 1.1);
    expect(src['creatinine'], contains('page 1'));
  });

  test('value on the next line (two-column report)', () {
    final (r, _) = ScanParser.parse([
      ['LVEF', '45 %', 'TAPSE', '18 mm'],
    ]);
    expect(r.values['lvef'], 45);
    expect(r.values['tapse'], 18);
  });

  test('ranges and conflicting values are not guessed', () {
    final (r, _) = ScanParser.parse([
      ['EF: 55-60 %'],
      ['Hb 11.8', 'Hb 12.4'],
    ]);
    expect(r.values.containsKey('lvef'), isFalse);
    expect(r.values.containsKey('hb'), isFalse);
    expect(r.problems.length, 2);
  });

  test('creatinine clearance is not read as creatinine', () {
    final (r, _) = ScanParser.parse([
      ['Creatinine clearance 58 mL/min'],
    ]);
    expect(r.values.containsKey('creatinine'), isFalse);
  });
}
