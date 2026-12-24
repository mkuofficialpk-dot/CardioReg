import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../data/export_files.dart';
import '../domain/domain.dart';
import '../data/prefs.dart';
import '../app/services.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Case summary / flow sheet: a live PDF preview with print and share built in.
class CaseSummaryScreen extends StatefulWidget {
  const CaseSummaryScreen({super.key, required this.record, required this.person});
  final CaseRecord record;
  final Person person;
  @override
  State<CaseSummaryScreen> createState() => _CaseSummaryScreenState();
}

class _CaseSummaryScreenState extends State<CaseSummaryScreen> with UsesServices {
  bool hide = false;
  bool onlyConfirmed = false;
  String unit = '';

  @override
  void initState() {
    super.initState();
    Prefs.get('unit_name').then((u) {
      if (mounted) setState(() => unit = u ?? '');
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final file = 'CardioReg-summary-${hide ? 'anonymous' : (r.mrn.isEmpty ? r.id.substring(0, 8) : r.mrn)}.pdf';
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Container(
            height: 72,
            padding: const EdgeInsets.only(left: 8, right: 16),
            decoration: const BoxDecoration(color: C.surface, border: Border(bottom: BorderSide(color: C.border))),
            child: Row(children: [
              IconButton(
                  tooltip: 'Back',
                  style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back)),
              const SizedBox(width: 6),
              const Expanded(child: Text('Case summary', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
            ]),
          ),
          Container(
            color: C.surface,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              Pill(label: 'Hide name and MR', selected: hide, onTap: () => setState(() => hide = !hide)),
              if (r.unverified.isNotEmpty)
                Pill(
                    label: 'Leave out unchecked values',
                    selected: onlyConfirmed,
                    onTap: () => setState(() => onlyConfirmed = !onlyConfirmed)),
            ]),
          ),
          Expanded(
            child: PdfPreview(
              key: ValueKey('$hide$onlyConfirmed$unit'),
              build: (_) => caseSummaryPdf(r, unit: unit, by: widget.person.name, hideNames: hide, onlyConfirmed: onlyConfirmed),
              pdfFileName: file,
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
              allowPrinting: true,
              allowSharing: true,
              previewPageMargin: const EdgeInsets.all(12),
              scrollViewDecoration: const BoxDecoration(color: Color(0xFFE4E7EC)),
              onPrinted: (_) => _log('printed'),
              onShared: (_) => _log('shared'),
              loadingWidget: const Center(child: CircularProgressIndicator()),
            ),
          ),
        ]),
      ),
    );
  }

  Future<void> _log(String how) async {
    await app.audit.add(widget.person, 'case summary $how', caseId: widget.record.id, detail: hide ? 'names hidden' : widget.record.mrn);
    if (mounted) toast(context, 'Case summary $how.');
  }
}
