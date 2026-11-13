// SYNTAX score (I). Segment weights for right and left dominance, as in v1.

class Segment {
  final String id, name;
  final double? right, left;
  const Segment(this.id, this.name, this.right, this.left);
  double? weight(bool leftDominant) => leftDominant ? left : right;
}

const segments = <Segment>[
  Segment('1', 'RCA proximal', 1, 0),
  Segment('2', 'RCA mid', 1, 0),
  Segment('3', 'RCA distal', 1, 0),
  Segment('4', 'PDA (from RCA)', 1, null),
  Segment('16', 'PLB from RCA', 0.5, null),
  Segment('16a', 'PLB 1st', 0.5, null),
  Segment('16b', 'PLB 2nd', 0.5, null),
  Segment('16c', 'PLB 3rd', 0.5, null),
  Segment('5', 'Left main', 5, 6),
  Segment('6', 'LAD proximal', 3.5, 3.5),
  Segment('7', 'LAD mid', 2.5, 2.5),
  Segment('8', 'LAD apical', 1, 1),
  Segment('9', '1st diagonal', 1, 1),
  Segment('9a', '1st diagonal a', 1, 1),
  Segment('10', '2nd diagonal', 0.5, 0.5),
  Segment('10a', '2nd diagonal a', 0.5, 0.5),
  Segment('11', 'LCx proximal', 1.5, 2.5),
  Segment('12', 'Intermediate / ramus', 1, 1),
  Segment('12a', '1st OM', 1, 1),
  Segment('12b', '2nd OM', 1, 1),
  Segment('13', 'LCx distal', 0.5, 1.5),
  Segment('14', 'L posterolateral', 0.5, 1),
  Segment('14a', 'L posterolateral a', 0.5, 1),
  Segment('14b', 'L posterolateral b', 0.5, 1),
  Segment('15', 'PDA (from LCx)', null, 1),
];

final segmentById = {for (final s in segments) s.id: s};

/// Groups for the picker.
const vesselGroups = <String, List<String>>{
  'Left main': ['5'],
  'LAD': ['6', '7', '8', '9', '9a', '10', '10a'],
  'Circumflex': ['11', '12', '12a', '12b', '13', '14', '14a', '14b', '15'],
  'RCA': ['1', '2', '3', '4', '16', '16a', '16b', '16c'],
};

/// Bifurcation types: Medina A–C score 1, D–G score 2.
const bifurcationTypes = {
  'A': 'A · Medina 1,0,0', 'B': 'B · Medina 0,1,0', 'C': 'C · Medina 1,1,0', 'D': 'D · Medina 1,1,1',
  'E': 'E · Medina 0,0,1', 'F': 'F · Medina 1,0,1', 'G': 'G · Medina 0,1,1',
};

class Lesion {
  List<String> segs;
  bool totalOcclusion, olderThan3Months, bluntStump, bridging, sideBranch;
  int beyondSegments; // non-visualised segments beyond the occlusion
  int trifurcation; // 0 none, else number of diseased segments 1–4
  String bifurcation; // '' or A–G
  bool angleUnder70, aortoOstial, tortuous, longer20mm, calcified, thrombus;

  Lesion({
    List<String>? segs,
    this.totalOcclusion = false,
    this.olderThan3Months = false,
    this.bluntStump = false,
    this.bridging = false,
    this.sideBranch = false,
    this.beyondSegments = 0,
    this.trifurcation = 0,
    this.bifurcation = '',
    this.angleUnder70 = false,
    this.aortoOstial = false,
    this.tortuous = false,
    this.longer20mm = false,
    this.calcified = false,
    this.thrombus = false,
  }) : segs = segs ?? [];

  ({double base, double extra, double total}) score(bool leftDominant) {
    final w = segs.fold<double>(0, (s, id) => s + (segmentById[id]?.weight(leftDominant) ?? 0));
    final base = w * (totalOcclusion ? 5 : 2);
    var add = 0.0;
    if (totalOcclusion) {
      if (olderThan3Months) add++;
      if (bluntStump) add++;
      if (bridging) add++;
      add += beyondSegments < 0 ? 0 : beyondSegments;
      if (sideBranch) add++;
    }
    add += const {1: 3, 2: 4, 3: 5, 4: 6}[trifurcation] ?? 0;
    if (bifurcation.isNotEmpty) {
      add += 'ABC'.contains(bifurcation) ? 1 : 2;
      if (angleUnder70) add++;
    }
    if (aortoOstial) add++;
    if (tortuous) add += 2;
    if (longer20mm) add++;
    if (calcified) add += 2;
    if (thrombus) add++;
    return (base: base, extra: add, total: base + add);
  }

  /// Plain-language chips for the lesion card.
  List<String> describe() => [
        totalOcclusion ? 'Total occlusion' : '50–99% stenosis',
        if (totalOcclusion && olderThan3Months) 'Over 3 months',
        if (totalOcclusion && bluntStump) 'Blunt stump',
        if (totalOcclusion && bridging) 'Bridging collaterals',
        if (totalOcclusion && sideBranch) 'Side branch at occlusion',
        if (totalOcclusion && beyondSegments > 0) '$beyondSegments segment(s) not seen beyond',
        if (trifurcation > 0) 'Trifurcation, $trifurcation diseased',
        if (bifurcation.isNotEmpty) 'Bifurcation type $bifurcation',
        if (bifurcation.isNotEmpty && angleUnder70) 'Angle under 70°',
        if (aortoOstial) 'Aorto-ostial',
        if (tortuous) 'Severe tortuosity',
        if (longer20mm) 'Length over 20 mm',
        if (calcified) 'Heavy calcification',
        if (thrombus) 'Thrombus',
      ];

  Map<String, Object?> toJson() => {
        'segs': segs, 'to': totalOcclusion, 'toOld': olderThan3Months, 'blunt': bluntStump, 'bridging': bridging,
        'sideBranch': sideBranch, 'beyond': beyondSegments, 'tri': trifurcation, 'bif': bifurcation,
        'angle': angleUnder70, 'ostial': aortoOstial, 'tort': tortuous, 'long': longer20mm, 'calc': calcified,
        'thrombus': thrombus,
      };

  factory Lesion.fromJson(Map j) => Lesion(
        segs: ((j['segs'] as List?) ?? []).map((e) => e.toString()).toList(),
        totalOcclusion: j['to'] == true, olderThan3Months: j['toOld'] == true, bluntStump: j['blunt'] == true,
        bridging: j['bridging'] == true, sideBranch: j['sideBranch'] == true,
        beyondSegments: (j['beyond'] as num?)?.toInt() ?? 0, trifurcation: (j['tri'] as num?)?.toInt() ?? 0,
        bifurcation: (j['bif'] ?? '').toString(), angleUnder70: j['angle'] == true, aortoOstial: j['ostial'] == true,
        tortuous: j['tort'] == true, longer20mm: j['long'] == true, calcified: j['calc'] == true,
        thrombus: j['thrombus'] == true,
      );
}

/// Total SYNTAX score: sum of lesions plus one point per diffusely diseased segment.
double syntaxTotal(List<Lesion> lesions, {bool leftDominant = false, int diffuseSegments = 0}) {
  final s = lesions.fold<double>(0, (a, l) => a + l.score(leftDominant).total) + diffuseSegments;
  return (s * 10).round() / 10;
}
