import 'package:flutter/material.dart';

import '../domain/domain.dart';
import '../fields.dart';
import '../theme.dart';
import 'common.dart' show fmtDate;
import 'kit.dart';

Widget patientStatus(CaseRecord r) => DotWord(
    r.statusLabel,
    switch (r.status) {
      CaseStatus.check => C.warn,
      CaseStatus.complete => C.greenInk,
      CaseStatus.followup => C.red,
      CaseStatus.draft => C.blue,
      CaseStatus.inProgress => C.ink3,
    });

const patientNameStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink, height: 1.3);
String patientName(CaseRecord r) => r.name.isEmpty ? 'No name yet' : r.name;

String patientAgeSex(CaseRecord r) => [r.data['age'], if (filled(r.data['sex'])) '${r.data['sex']}'[0]].where(filled).join(' ');

/// One patient in two lines: who and how it stands, then the number, the operation and its day.
class PatientCard extends StatelessWidget {
  const PatientCard(this.record, {super.key, required this.onTap});
  final CaseRecord record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final about = [if (r.mrn.isNotEmpty) r.mrn.toUpperCase().startsWith('MR') ? r.mrn : 'MR ${r.mrn}', patientAgeSex(r), r.procedure].where(filled).join(' · ');
    const small = TextStyle(fontSize: 14, color: C.ink3, height: 1.4, fontFeatures: tabular);
    final name = Text(patientName(r), style: r.name.isEmpty ? patientNameStyle.copyWith(color: C.ink4) : patientNameStyle);
    final day = r.surgeryDate.isEmpty ? null : Text(fmtDate(r.surgeryDate), style: small);
    // With large text the status and the day go under the name.
    final narrow = MediaQuery.textScalerOf(context).scale(16) > 21;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, spacing: 3, children: [
              if (narrow) ...[name, patientStatus(r), Text(about, style: small), if (day != null) day] else ...[
                Row(spacing: 12, children: [Expanded(child: name), patientStatus(r)]),
                Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [Expanded(child: Text(about, style: small)), if (day != null) day]),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
