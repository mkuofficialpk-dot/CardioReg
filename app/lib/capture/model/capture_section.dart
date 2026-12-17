// The sections a patient's paper file is sorted into.
//
// Pure Dart: no Flutter, no storage. Colours and icons live in the UI layer (ui/kit/section_style.dart),
// so this file can be used by the store, the queue and tests alike.

/// One section of the paper file. The order here is the order shown on the Pages list.
enum CaptureSection {
  icu('icu', 'ICU flow sheet', ['icu_flow_sheet'], readFirst: true),
  operation('operation', 'Operation & perfusion', ['op_note', 'perfusion_record']),
  labs('labs', 'Lab reports', ['lab_report']),
  echoCath('echo_cath', 'Echo & cath', ['echo_report', 'cath_report']),
  discharge('discharge', 'Discharge summary', ['discharge_summary']),
  history('history', 'Admission & history notes', ['clinic_note']),
  followUp('follow_up', 'Follow-up visits', ['followup_note']),
  notSure('not_sure', 'Not sure', ['other']);

  const CaptureSection(this.id, this.title, this.pageTypes, {this.readFirst = false});

  /// Stable id stored in the database. Never rename an existing id.
  final String id;

  /// Name shown to the user.
  final String title;

  /// Page types the reader module may classify this section's pages as (the reader's page_types.json).
  final List<String> pageTypes;

  /// Read before other waiting sections (ICU: the most values, read most carefully).
  final bool readFirst;

  /// The section for a stored id. Unknown ids (from a newer app version) fall back to [notSure],
  /// so a page is never lost.
  static CaptureSection fromId(String? id) =>
      values.firstWhere((s) => s.id == id, orElse: () => CaptureSection.notSure);
}
