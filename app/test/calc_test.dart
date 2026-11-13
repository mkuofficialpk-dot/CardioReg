// Reference values were produced by CardioReg v1 (the tested web version) for the same inputs.
import 'package:flutter_test/flutter_test.dart';
import 'package:cardioreg/calc/scores.dart';
import 'package:cardioreg/calc/syntax.dart';

void main() {
  group('EuroSCORE II', () {
    test('lowest-risk patient is 0.50%', () {
      expect(euroscore2({'age': 60, 'sex': 'Male', 'urgency': 'Elective', 'intervention_weight': 'Isolated CABG'}), 0.5);
    });
    test('moderate-risk valve patient', () {
      expect(
          euroscore2({
            'age': 48, 'sex': 'Female', 'urgency': 'Elective', 'intervention_weight': 'Single non-CABG',
            'dialysis': 'No', 'crcl': 58, 'nyha': 'III', 'lv_function': 'Moderate (31-50%)', 'pasp': 52,
          }),
          1.84);
    });
    test('very high-risk patient', () {
      expect(
          euroscore2({
            'age': 72, 'sex': 'Female', 'urgency': 'Urgent', 'intervention_weight': 'Two procedures', 'crcl': 45,
            'pvd': 'Yes', 'diabetes': 'Insulin', 'nyha': 'III', 'lvef': 28, 'prior_mi': '≤21 days', 'pasp': 58,
            'copd': 'Yes', 'critical_preop': 'Yes', 'redo': 'Yes', 'thoracic_aorta': 'Yes', 'ccs': '4',
            'poor_mobility': 'Yes', 'endocarditis': 'Yes',
          }),
          97.39);
    });
    test('missing urgency gives no score', () {
      expect(euroscore2({'age': 60, 'sex': 'Male', 'intervention_weight': 'Isolated CABG'}), isNull);
    });
  });

  group('Body and kidney', () {
    final f = {'age': 48, 'weight_kg': 62, 'height_cm': 158, 'creatinine': 1.4, 'sex': 'Female'};
    test('Cockcroft–Gault', () => expect(crcl(f), 48));
    test('BMI', () => expect(bmi(f), 24.8));
    test('BSA (Mosteller)', () => expect(bsa(f), 1.65));
    test('text values from the form are read', () => expect(bmi({'height_cm': '158', 'weight_kg': '62'}), 24.8));
  });

  test('TTR (Rosendaal)', () {
    expect(
        ttr({
          'target_inr': '2.5–3.5',
          'inr_log': [
            {'date': '2026-01-01', 'inr': 2.1}, {'date': '2026-01-08', 'inr': 2.8}, {'date': '2026-01-15', 'inr': 3.2},
            {'date': '2026-01-22', 'inr': 3.9}, {'date': '2026-02-05', 'inr': 3.0}, {'date': '2026-02-26', 'inr': 2.6},
          ],
        }),
        75);
  });

  group('SYNTAX', () {
    final l1 = Lesion(segs: ['6'], bifurcation: 'C', calcified: true);
    final l2 = Lesion(segs: ['2'], totalOcclusion: true, olderThan3Months: true, bluntStump: true, bridging: true);
    final l3 = Lesion(segs: ['11'], longer20mm: true);
    test('lesion scores', () {
      expect(l1.score(false).total, 10);
      expect(l2.score(false).total, 8);
      expect(l3.score(false).total, 4);
    });
    test('left main is weighted 6 in left dominance', () => expect(Lesion(segs: ['5']).score(true).total, 12));
    test('total and tertile', () {
      final t = syntaxTotal([l1, l2, l3]);
      expect(t, 22);
      expect(syntaxCategory({'syntax_score': t}), 'Low (≤22)');
    });
    test('saved lesions load back the same', () {
      expect(Lesion.fromJson(l2.toJson()).score(false).total, 8);
    });
  });

  test('recalc fills and clears calculated fields', () {
    final f = <String, Object?>{'height_cm': 158, 'weight_kg': 62};
    recalc(f);
    expect(f['bmi'], 24.8);
    f.remove('weight_kg');
    recalc(f);
    expect(f.containsKey('bmi'), isFalse);
  });
}
