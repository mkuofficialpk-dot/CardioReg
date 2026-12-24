import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../theme.dart';
import '../../widgets/common.dart' show isPhone, toast;
import '../../widgets/kit.dart';
import 'case_summary_model.dart';

/// The PDF of one patient, as it will be printed or shared.
class CaseSummaryScreen extends StatefulWidget {
  const CaseSummaryScreen({super.key, required this.model});

  /// Closed together with this screen.
  final CaseSummaryModel model;
  @override
  State<CaseSummaryScreen> createState() => _CaseSummaryScreenState();
}

class _CaseSummaryScreenState extends State<CaseSummaryScreen> {
  CaseSummaryModel get model => widget.model;

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> _print() => _send('printed', (bytes, name) => Printing.layoutPdf(onLayout: (_) => bytes, name: name));
  Future<void> _share() => _send('shared', (bytes, name) => Printing.sharePdf(bytes: bytes, filename: name));

  Future<void> _send(String how, Future<bool> Function(Uint8List bytes, String name) send) async {
    final done = await model.send(how, send);
    if (mounted && done != false) toast(context, done == true ? 'Case summary $how.' : 'The summary could not be $how. Try again.');
  }

  @override
  Widget build(BuildContext context) => KitTheme(
        child: Scaffold(
          backgroundColor: C.bg,
          body: SafeArea(bottom: false, child: ListenableBuilder(listenable: model, builder: (context, _) => isPhone(context) ? _phone() : _tablet())),
        ),
      );

  Widget _phone() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _bar(),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _choices()),
        Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 0), child: _preview())),
        BottomActions(children: [
          Row(spacing: 10, children: [Expanded(child: _printButton()), Expanded(child: _shareButton())]),
        ]),
      ]);

  Widget _tablet() => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 360,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _bar(),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 12, 28), children: [
                _choices(),
                const KitNote(Icons.info_outline, 'Printing and sharing are written in the audit log.'),
                const SizedBox(height: 18),
                _shareButton(),
                const SizedBox(height: 10),
                _printButton(),
              ]),
            ),
          ]),
        ),
        Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 24, 24), child: _preview())),
      ]);

  Widget _bar() =>
      KitBar(title: 'Case summary', subtitle: model.record.name.isEmpty ? 'No name' : model.record.name, onBack: () => Navigator.maybePop(context));

  Widget _choices() => KitGroup(children: [
        KitSwitchRow(title: 'Hide name and MR', detail: 'A case code stands in their place', on: model.hideNames, onChanged: model.setHideNames),
        if (model.unchecked > 0)
          KitSwitchRow(
              title: 'Leave out values not checked',
              detail: '${model.unchecked} ${model.unchecked == 1 ? 'value' : 'values'}',
              on: model.onlyChecked,
              onChanged: model.setOnlyChecked),
      ]);

  Widget _printButton() => SoftButton(label: 'Print', icon: Icons.print_outlined, onPressed: model.busy ? null : _print);
  Widget _shareButton() => FilledButton.icon(onPressed: model.busy ? null : _share, icon: const Icon(Icons.ios_share, size: 20), label: const Text('Share PDF'));

  Widget _preview() => ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: PdfPreview(
          key: ValueKey(model.version),
          build: (_) => model.pdf(),
          useActions: false,
          canDebug: false,
          maxPageWidth: 720,
          previewPageMargin: const EdgeInsets.all(12),
          scrollViewDecoration: const BoxDecoration(color: Color(0xFFE4E7EC)),
          loadingWidget: const Center(child: CircularProgressIndicator()),
          onError: (_, __) => const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('The preview could not be shown. Printing and sharing may still work.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.ink3, height: 1.5)),
            ),
          ),
        ),
      );
}
