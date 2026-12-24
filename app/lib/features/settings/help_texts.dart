/// Settings › Help. Short steps, with the same words the screens use.
typedef Guide = ({String title, List<String> steps});

const guides = <Guide>[
  (
    title: 'Add a patient',
    steps: [
      'Patients › New patient.',
      'Type the MR number. If the patient is already here, open the record or add a new operation.',
      'Choose the procedure. Sections that don’t apply are hidden.',
      'Choose how to fill it: type it in, add the patient’s file, scan a printed form, or import from Claude. Everything saves as you type.',
    ]
  ),
  (
    title: 'Add photos of the paper file',
    steps: [
      'New patient › Add the patient’s file, or ⋮ › Add the patient’s file inside a record.',
      'Photograph the pages, or choose photos or a PDF. Pages are sorted by type on this device.',
      'Handwritten pages carry a small pen. If the app guessed wrong, open the page and correct it with one tap.',
    ]
  ),
  (
    title: 'Scan a printed form',
    steps: [
      'New patient › Scan printed form, or ⋮ › Scan a printed form inside a record.',
      'Photograph the pages flat and in good light. The text is read on this device, without internet.',
      'Check each value against the page. Tap a page to zoom. Then add the values.',
      'In the record, amber values still need you to confirm them. Handwriting reads better with Import from Claude.',
    ]
  ),
  (
    title: 'Import a handwritten file with Claude',
    steps: [
      'One time: Settings › Claude Reader setup › Copy instructions, and paste them into a Claude project.',
      'Cover the name, MR number, phone and CNIC. Send photos of the file to that project and copy the reply.',
      'New patient › Import from Claude. Look through the new, different and same values, then add them.',
      'Confirm each amber value in the record.',
    ]
  ),
  (
    title: 'Record an ICU stay',
    steps: [
      'Open the patient › ICU stay. Read the flow sheet from photos, or tap Start by hand.',
      'Set the ICU arrival time first. It stands at the top of the flow sheet, and every hour is counted from it.',
      'Add an hour for each column of the sheet: vitals, GCS, support, urine, drains and infusions in mL/h.',
      'Add events (intubated, extubated, blood, back to theatre), blood gases and labs, and the fluid totals of each shift.',
      'Ventilation hours, ICU hours, VIS, AKI, drains and fluid balance are worked out and filled in for you.',
      'For research, use the filters in Explore, and Export › ICU research data.',
    ]
  ),
  (
    title: 'Find a group of patients',
    steps: [
      'Open Explore. Tap a quick filter, or Add filter for any field.',
      'The count changes at once. Combine filters, or use Match any for “either”.',
      'Save group keeps the rule. New matching patients join by themselves.',
    ]
  ),
  (
    title: 'Analyse a group',
    steps: [
      'Explore › Analyse. Describe gives a Table 1. Compare splits by any field and picks the right test.',
      'Outcomes shows rates with 95% confidence intervals. Trends and Risk check show charts.',
      'Share the result as a PDF report or CSV, or copy it. Ask Claude about this group copies the data without names.',
    ]
  ),
  (
    title: 'Work out a SYNTAX score',
    steps: [
      'Scores is a quick calculator. For a patient, open the record › ⋮ › SYNTAX calculator.',
      'New lesion: tap every segment the lesion crosses, then add what else it has.',
      'Save to record writes the score, the dominance and every lesion.',
    ]
  ),
  (
    title: 'Give evidence or data to someone',
    steps: [
      'Patients › Export, or Explore › Analyse › Share for a filtered group.',
      'Choose a case log for evidence, the full dataset for research, or your own columns.',
      'Turn on Hide names before you share outside the team.',
    ]
  ),
  (
    title: 'Print a case summary',
    steps: [
      'Open the patient › ⋮ › Case summary.',
      'Print or share the PDF. You can hide the name, or leave out values nobody has checked.',
    ]
  ),
  (
    title: 'Do follow-ups',
    steps: [
      'Patients › Follow-ups shows who is overdue, due this week, and later.',
      'Tap a patient and enter the visit date and findings. The next review is planned by itself.',
    ]
  ),
  (
    title: 'Keep data safe',
    steps: [
      'Settings › Backup and restore › Turn on automatic backup, and choose Google Drive once.',
      'Write the backup password on paper. Without it the backup can’t be opened.',
      'On a new device: install CardioReg, then restore from the backup file on the first page.',
    ]
  ),
  (
    title: 'Undo or recover',
    steps: [
      'Undo in the record takes back your last changes, one by one.',
      'Deleted records wait in Settings › Recently deleted, and can be restored from there.',
    ]
  ),
];

/// Guides with every typed word in the title or the steps.
List<Guide> findGuides(String text) {
  final words = text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  return [
    for (final g in guides)
      if (words.every('${g.title} ${g.steps.join(' ')}'.toLowerCase().contains)) g,
  ];
}
