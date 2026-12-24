import '../../fields.dart';

/// The boxes of a section under a few headings, in the order they are filled in from the file. A field that is named
/// nowhere here still shows, at the end, so a new field can never be missing from the screen.
class FieldGroup {
  const FieldGroup(this.title, this.keys);
  final String title;
  final List<String> keys;
}

const _groups = <String, List<FieldGroup>>{
  'demo': [
    FieldGroup('Patient', ['mrn', 'name', 'guardian', 'age', 'sex', 'phone']),
    FieldGroup('Background', ['city', 'residence', 'education', 'occupation', 'payment']),
    FieldGroup('Hospital', ['admission_date', 'discharge_date', 'consultant', 'referred_by']),
  ],
  'risk': [
    FieldGroup('Body', ['height_cm', 'weight_kg', 'bmi', 'bsa']),
    FieldGroup('Risk factors', [
      'diabetes', 'smoking', 'hypertension', 'dyslipidemia', 'family_history', 'copd', 'cva', 'pvd', 'poor_mobility', 'rheumatic_history',
    ]),
    FieldGroup('Kidneys', ['creatinine', 'crcl', 'ckd', 'dialysis']),
    FieldGroup('Heart', [
      'nyha', 'ccs', 'rhythm', 'prior_mi', 'prior_pci', 'prior_cardiac_surgery', 'endocarditis', 'critical_preop', 'cardiogenic_shock',
    ]),
    FieldGroup('Blood tests', [
      'hb', 'hba1c', 'tlc', 'platelets', 'albumin', 'bilirubin', 'inr_preop', 'ntprobnp', 'tsh', 'troponin', 'hep_b', 'hep_c',
    ]),
  ],
  'scores': [
    FieldGroup('Coronary arteries', ['coronary_disease', 'left_main', 'dominance', 'cath_findings']),
    FieldGroup('Scores', ['syntax_score', 'syntax_category', 'euroscore2', 'sts_prom', 'sts_morbmort']),
  ],
  'echo': [
    FieldGroup('Heart', ['lvef', 'pasp', 'lv_function', 'lvedd', 'lvesd', 'la_size', 'tapse', 'la_thrombus']),
    FieldGroup('Mitral valve', ['ms_severity', 'mr_grade', 'mva', 'mv_mean_grad']),
    FieldGroup('Aortic valve', ['as_severity', 'ar_grade', 'ava', 'av_peak_grad', 'av_mean_grad']),
    FieldGroup('Tricuspid valve', ['tr_grade', 'ta_diameter']),
    FieldGroup('In words', ['valve_etiology', 'valve_lesion', 'echo_findings']),
  ],
  'op': [
    FieldGroup('Operation', [
      'surgery_date', 'op_duration', 'procedure_category', 'urgency', 'intervention_weight', 'pump', 'incision', 'thoracic_aorta', 'redo', 'conversion',
    ]),
    FieldGroup('Team', ['surgeon', 'assistant', 'anesthetist', 'perfusionist', 'entered_by']),
    FieldGroup('Support', ['iabp', 'ecmo']),
    FieldGroup('In words', ['procedure_details', 'intraop_events']),
  ],
  'cabg': [
    FieldGroup('Grafts', ['graft_list']),
    FieldGroup('In numbers', ['grafts', 'arterial_grafts', 'complete_revasc', 'sequential']),
    FieldGroup('Conduits', ['lima', 'bima', 'radial', 'ima_harvest', 'svg_harvest']),
    FieldGroup('Technique', ['proximal_technique', 'endarterectomy']),
  ],
  'valve': [
    FieldGroup('Mitral valve', ['mv_procedure', 'mv_prosthesis', 'mv_size', 'chordal_preservation', 'mv_ring']),
    FieldGroup('Aortic valve', ['av_procedure', 'av_prosthesis', 'av_size', 'annular_enlargement']),
    FieldGroup('Tricuspid valve', ['tv_procedure']),
    FieldGroup('Also', ['valve_type', 'laa_closure', 'maze', 'clot_removed']),
  ],
  'cpb': [
    FieldGroup('Bypass', ['cpb_time', 'xclamp_time', 'lowest_temp', 'lowest_map', 'pump_flow', 'second_run']),
    FieldGroup('Cardioplegia', ['cardioplegia_type', 'cardioplegia_route', 'cardioplegia_doses', 'cardioplegia_vol']),
    FieldGroup('Blood and fluids', [
      'lowest_hct', 'lowest_hb_cpb', 'peak_lactate', 'max_glucose', 'cpb_urine', 'prime_vol', 'prime_type', 'ultrafiltration', 'cell_saver',
    ]),
    FieldGroup('Heparin', ['heparin_dose', 'protamine', 'act_baseline', 'act_max']),
    FieldGroup('Coming off bypass', ['spontaneous_rhythm', 'wean_pacing', 'defib_count', 'vis_max', 'wean_inotropes']),
  ],
  'blood': [
    FieldGroup('Blood products', ['blood_units', 'ffp_units', 'platelet_units', 'cryo_units', 'tranexamic']),
    FieldGroup('Chest drains', ['drain_12h', 'drain_24h']),
  ],
  'postop': [
    FieldGroup('ICU', ['ventilation_hrs', 'icu_hrs', 'reintubation', 'reexploration']),
    FieldGroup('Heart', ['af_new', 'lcos', 'vasoplegia', 'periop_mi', 'chb_pacemaker', 'pericardial_effusion']),
    FieldGroup('Kidneys', ['peak_creatinine', 'new_dialysis', 'aki', 'aki_stage']),
    FieldGroup('Other complications', ['stroke', 'delirium', 'pneumonia', 'sepsis', 'gi_bleed', 'dswi', 'superficial_ssi', 'leg_wound']),
    FieldGroup('Echo after surgery', ['postop_lvef', 'postop_gradient', 'pvl', 'ppm']),
    FieldGroup('Outcome', [
      'los_days', 'discharge_status', 'mortality_30d', 'readmission_30d', 'death_date', 'cause_of_death', 'readmission_cause', 'discharge_meds',
    ]),
  ],
  'ac': [
    FieldGroup('INR', ['inr_log']),
    FieldGroup('Treatment', [
      'ac_regimen', 'target_inr', 'ttr', 'inr_discharge', 'warfarin_dose_discharge', 'warfarin_start_pod', 'heparin_bridge', 'inr_clinic',
    ]),
    FieldGroup('Problems', ['major_bleeding', 'minor_bleeding', 'thromboembolism', 'valve_thrombosis']),
    FieldGroup('Also', ['pregnancy', 'pregnancy_outcome', 'ac_notes']),
  ],
  'fu': [
    FieldGroup('Last visit', ['last_followup', 'followup_lvef', 'followup_nyha', 'followup_echo', 'followup_notes']),
    FieldGroup('Since the operation', ['late_mi', 'late_stroke', 'reintervention', 'late_death', 'late_death_date']),
  ],
};

/// The groups of [section] with the fields it really has. Those in [first] stand in a group of their own on top.
List<(String, List<FieldDef>)> groupsOf(SectionDef section, {Set<String> first = const {}, String firstTitle = ''}) {
  final left = {for (final f in section.fields) f.k: f};
  final out = <(String, List<FieldDef>)>[];
  void add(String title, Iterable<String> keys) {
    final found = [for (final k in keys) if (left.remove(k) case final f?) f];
    if (found.isNotEmpty) out.add((title, found));
  }

  add(firstTitle, [for (final f in section.fields) if (first.contains(f.k)) f.k]);
  for (final g in _groups[section.id] ?? const <FieldGroup>[]) {
    add(g.title, g.keys);
  }
  add(out.isEmpty ? '' : 'More', left.keys.toList());
  return out;
}

/// "LVEDD (mm)" is the name LVEDD and the unit mm. Only for boxes with a number in them.
(String, String?) nameAndUnit(FieldDef f) {
  if (f.type != 'n' && f.type != 'c') return (f.label, null);
  final m = RegExp(r'^(.+) \(([^()]+)\)$').firstMatch(f.label);
  if (m != null) return (m[1]!, m[2]);
  final words = RegExp(r'^(.+) units$').firstMatch(f.label);
  return words == null ? (f.label, null) : (words[1]!, 'units');
}

/// "Transfusion & bleeding" on a button is "Transfusion".
String shortTitle(SectionDef s) => s.title.split(RegExp(r' & | \(')).first;
