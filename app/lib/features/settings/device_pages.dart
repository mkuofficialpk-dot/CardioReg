import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/icu.dart';
import '../../data/import_parser.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show toast;
import '../../widgets/floating_dock.dart';
import '../../widgets/kit.dart';
import 'help_texts.dart';
import 'settings_model.dart';

const appVersion = '2.8';
const _notSaved = 'This could not be saved. Try again.';

/// Numbered steps on one white surface.
class _Steps extends StatelessWidget {
  const _Steps(this.steps);
  final List<String> steps;
  @override
  Widget build(BuildContext context) => KitGroup(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(spacing: 14, children: [
            for (final (i, s) in steps.indexed)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(
                    radius: 13,
                    backgroundColor: C.tonal,
                    child: Text('${i + 1}',
                        textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.tonalInk))),
                const SizedBox(width: 14),
                Expanded(child: Text(s, style: const TextStyle(fontSize: 15.5, color: C.ink2, height: 1.45))),
              ]),
          ]),
        ),
      ]);
}

class ReaderSetupPage extends StatelessWidget {
  const ReaderSetupPage({super.key});

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: readerInstructions()));
    if (context.mounted) toast(context, 'Instructions copied. Paste them into the Claude project.');
  }

  @override
  Widget build(BuildContext context) => KitPage(
        title: 'Claude Reader setup',
        actions: [FilledButton.icon(onPressed: () => _copy(context), icon: const Icon(Icons.copy), label: const Text('Copy instructions'))],
        children: [
          const _Steps([
            'Copy the instructions below. You do this only once.',
            'In the Claude app, make a new project and name it “CardioReg Reader”.',
            'Open the project’s instructions, paste, and save. In ChatGPT, make a project or a custom GPT and paste the same text.',
            'For each patient, add photos of the file and send. Copy the reply, then choose Import from Claude in CardioReg.',
          ]),
          const KitCaution(title: 'Photos you send leave this device', text: 'Cover the name, MR number, phone and CNIC before you take the photo.'),
          const SizedBox(height: 16),
          KitGroup(children: [
            KitRow(
              leading: const Icon(Icons.visibility_outlined, color: C.ink3),
              title: 'Read the instructions',
              trailing: rowArrow,
              onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const _InstructionsPage())),
            ),
          ]),
        ],
      );
}

class _InstructionsPage extends StatelessWidget {
  const _InstructionsPage();
  @override
  Widget build(BuildContext context) => KitPage(title: 'The instructions', children: [
        KitGroup(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SelectableText(readerInstructions(), style: const TextStyle(fontSize: 13, fontFamily: 'monospace', height: 1.5, color: C.ink2)),
          ),
        ]),
      ]);
}

class IcuDrugsPage extends StatelessWidget {
  const IcuDrugsPage({super.key, required this.model});
  final SettingsModel model;

  Future<void> _set(BuildContext context, IcuDrug d, double v) async {
    if (!await model.setStrength(d.key, v) && context.mounted) toast(context, _notSaved);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) => KitPage(title: 'ICU drugs', subtitle: 'In a 50 mL syringe', children: [
          KitGroup(children: [
            for (final d in icuDrugs)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Text(d.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    if (d.double_ == null)
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Center(
                          widthFactor: 1,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 17),
                            child: Text(strengthText(d, d.single), style: const TextStyle(fontSize: 14.5, color: C.ink3)),
                          ),
                        ),
                      )
                    else
                      Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                        for (final v in [d.single, d.double_!])
                          KitPill(strengthText(d, v), on: (model.strengths[d.key] ?? d.single) == v, onTap: () => _set(context, d, v)),
                      ]),
                  ],
                ),
              ),
          ]),
          const KitNote(Icons.info_outline, 'New ICU records start with these. Records already started keep their own.'),
        ]),
      );
}

class DisplayPage extends StatelessWidget {
  const DisplayPage({super.key});
  @override
  Widget build(BuildContext context) => KitPage(title: 'Display', children: [
        KitGroup(children: [
          ValueListenableBuilder<bool>(
            valueListenable: DockPrefs.keepOpen,
            builder: (context, keep, _) => KitSwitchRow(
              title: 'Keep the bottom bar open',
              detail: 'Off: it shrinks while you scroll down',
              on: keep,
              onChanged: DockPrefs.setKeepOpen,
            ),
          ),
        ]),
        const KitNote(Icons.info_outline, 'A shrunk bar opens again when you scroll up a little, or tap it.'),
      ]);
}

class HelpPage extends StatefulWidget {
  const HelpPage({super.key});
  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final found = findGuides(search.text);
    return KitPage(title: 'Help', children: [
      Material(
        color: C.surface,
        shape: const StadiumBorder(),
        elevation: .6,
        shadowColor: const Color(0x33101828),
        child: TextField(
          controller: search,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          style: const TextStyle(fontSize: 16),
          decoration: InputDecoration(
            hintText: 'Search help',
            prefixIcon: const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.search, color: C.ink3)),
            suffixIcon: search.text.isEmpty
                ? null
                : IconButton(onPressed: () => setState(search.clear), icon: const Icon(Icons.close), tooltip: 'Clear search'),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 16),
          ),
        ),
      ),
      const SizedBox(height: 14),
      if (found.isEmpty)
        Padding(
          padding: const EdgeInsets.all(32),
          child: Text('No help for “${search.text.trim()}”.', textAlign: TextAlign.center, style: const TextStyle(fontSize: 15.5, color: C.ink3)),
        )
      else
        KitGroup(children: [
          for (final g in found)
            KitRow(
              title: g.title,
              trailing: rowArrow,
              onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => KitPage(title: g.title, children: [_Steps(g.steps)]))),
            ),
        ]),
    ]);
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key, required this.model});
  final SettingsModel model;

  Future<void> _unit(BuildContext context) async {
    final text = await kitSheet<String>(context, plain: false, builder: (_) => _UnitName(model.unit));
    if (text == null) return;
    if (!await model.setUnit(text) && context.mounted) toast(context, _notSaved);
  }

  Future<void> _tip(BuildContext context) async {
    final ok = await model.showExploreTipAgain();
    if (context.mounted) toast(context, ok ? 'The tip shows again the next time you open Explore.' : _notSaved);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) => KitPage(title: 'Storage and about', children: [
          KitGroup(children: [
            KitRow(
              title: 'Hospital or unit',
              detail: model.unit.isEmpty ? 'Not set. It is printed on case summaries and case logs' : model.unit,
              value: model.canManage ? (model.unit.isEmpty ? 'Set' : 'Change') : null,
              onTap: model.canManage ? () => _unit(context) : null,
            ),
            KitRow(title: 'Records on this device', detail: '${model.records} ${model.records == 1 ? 'patient record' : 'patient records'}'),
            const KitRow(title: 'Where data is kept', detail: 'Only on this device, and in your encrypted backup'),
            const KitRow(title: 'Version', detail: 'CardioReg $appVersion'),
            KitRow(title: 'Show the Explore tip again', onTap: () => _tip(context)),
          ]),
        ]),
      );
}

class _UnitName extends StatefulWidget {
  const _UnitName(this.now);
  final String now;
  @override
  State<_UnitName> createState() => _UnitNameState();
}

class _UnitNameState extends State<_UnitName> {
  late final text = TextEditingController(text: widget.now);

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KitSheetBody(
        footer: FilledButton(onPressed: () => Navigator.pop(context, text.text), child: const Text('Save')),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const KitSheetTitle('Hospital or unit'),
          KitField(
              label: 'Name',
              controller: text,
              hint: 'For example Department of Cardiac Surgery',
              capitals: TextCapitalization.words,
              under: 'Printed at the top of case summaries and case logs',
              autofocus: true),
        ]),
      );
}
