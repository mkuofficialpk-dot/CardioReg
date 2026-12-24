// The AI screens. Each one only shows what it is given and says what was tapped; ai_settings_screen.dart decides
// what happens next.

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../ai_controller.dart';
import '../ai_tester.dart';
import '../catalog/ai_catalog.dart';
import '../catalog/model_choice.dart';
import '../model/ai_model.dart';
import '../model/ai_provider.dart';
import '../model/saved_ai.dart';
import '../net/ai_problem.dart';
import 'ai_copy.dart';
import 'ai_kit.dart';

/// The AIs that are added, and who reads what.
class AiHomePane extends StatelessWidget {
  const AiHomePane(
      {super.key, required this.ai, required this.canChange, required this.onBack, required this.onAdd, required this.onOpen, required this.onReader, this.openId, this.quiet = false});
  final AiController ai;
  final bool canChange;
  final VoidCallback onBack, onAdd;
  final ValueChanged<String> onOpen;
  final ValueChanged<PageKind> onReader;
  final String? openId;

  /// Something else on the screen is the main action now (tablet), so Add steps back.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final plan = ai.plan;
    final empty = ai.ais.isEmpty;
    final label = empty ? 'Add an AI' : 'Add another AI';
    String reads(SavedAi? a, PageKind k) => a == null ? 'No AI is working' : AiCopy.modelOf(a, ModelChoice.inUse(a, k));
    return KitPane(
      title: AiCopy.title,
      onBack: onBack,
      footer: [
        if (canChange)
          quiet || ai.ais.length > 1
              ? SoftButton(label: label, icon: empty ? null : Icons.add, onPressed: onAdd)
              : empty
                  ? FilledButton(onPressed: onAdd, child: Text(label))
                  : FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.add, size: 20), label: Text(label)),
        if (empty) const Text('You can still add pages without one.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.ink4)),
      ],
      children: [
        if (empty)
          const _Middle(Icons.description_outlined, 'No AI added yet',
              'Add an AI and its key. It will read the pages you photograph and fill in the values for you to check.')
        else ...[
          const KitHeading('Your AIs'),
          KitGroup(children: [
            for (final a in ai.ais)
              KitRow(
                leading: AiLogo(a.provider),
                title: a.name,
                detailWidget: AiStatusLabel(a.status),
                trailing: canChange ? rowArrow : null,
                selected: a.id == openId,
                onTap: canChange ? () => onOpen(a.id) : null,
              ),
          ]),
          const KitHeading('Who reads what'),
          KitGroup(children: [
            for (final (k, title) in const [(PageKind.handwritten, 'Handwritten pages'), (PageKind.printed, 'Printed pages')])
              KitRow(
                title: title,
                detail: reads(k == PageKind.handwritten ? plan.handwritten : plan.printed, k),
                value: ai.readers[k] == null ? 'Automatic' : 'Chosen',
                onTap: canChange ? () => onReader(k) : null,
              ),
            KitRow(
              title: 'Unclear pages',
              detail: plan.second == null ? 'Add a second AI to read them again' : '${plan.second!.name} reads them a second time',
              trailing: plan.second == null && canChange ? const Icon(Icons.add, color: C.blue) : null,
              onTap: plan.second == null && canChange ? onAdd : null,
            ),
          ]),
        ],
        if (!empty) const KitNote(Icons.lock_outline, AiCopy.covered),
        if (!canChange) const KitNote(Icons.info_outline, AiCopy.onlyConsultant),
      ],
    );
  }
}

class _Middle extends StatelessWidget {
  const _Middle(this.icon, this.title, this.text);
  final IconData icon;
  final String title, text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 56, 20, 24),
        child: Column(children: [
          Icon(icon, size: 40, color: C.ink4),
          const SizedBox(height: 14),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: C.ink3, height: 1.45)),
          ),
        ]),
      );
}

/// The tablet's right side while nothing is open.
class AiNothingOpen extends StatelessWidget {
  const AiNothingOpen({super.key, required this.empty});
  final bool empty;
  @override
  Widget build(BuildContext context) => Center(
      child: SingleChildScrollView(
          child: empty
              ? const _Middle(Icons.touch_app_outlined, 'Nothing to show yet', 'Add an AI to start reading pages.')
              : const _Middle(Icons.touch_app_outlined, 'Choose an AI', 'Its key and models open here.')));
}

/// Choose an AI from the list, by name, or add one by its address.
class AiAddPane extends StatefulWidget {
  const AiAddPane({super.key, required this.ai, required this.onBack, required this.onPick, required this.onOwn, this.wide = false});
  final AiController ai;
  final VoidCallback onBack, onOwn;
  final ValueChanged<AiProvider> onPick;
  final bool wide;
  @override
  State<AiAddPane> createState() => _AiAddPaneState();
}

class _AiAddPaneState extends State<AiAddPane> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final AiCatalog catalog = widget.ai.catalog;
    final q = _query.trim();
    final builtIn = q.isEmpty ? catalog.builtIn : catalog.searchBuiltIn(q);
    final others = q.isEmpty ? const <AiProvider>[] : catalog.searchDirectory(q);
    final none = builtIn.isEmpty && others.isEmpty;
    return KitPane(
      title: 'Add an AI',
      onBack: widget.onBack,
      wide: widget.wide,
      children: [
        AiSearchField(hint: 'Search by name', onChanged: (v) => setState(() => _query = v)),
        if (q.isEmpty) ...[
          const KitHeading('Free to start'),
          KitGroup(children: [for (final p in builtIn) if (p.listedAsFree) _row(p)]),
          const KitHeading('Paid'),
          KitGroup(children: [for (final p in builtIn) if (!p.listedAsFree) _row(p)]),
          const KitHeading('Not in the list?'),
        ] else ...[
          if (builtIn.isNotEmpty) ...[const KitHeading('Built in'), KitGroup(children: [for (final p in builtIn) _row(p)])],
          if (others.isNotEmpty) ...[const KitHeading('Found in the AI directory'), KitGroup(children: [for (final p in others) _row(p)])],
          if (none)
            _Middle(Icons.search_off, 'No AI called “$q”', 'Check the spelling, or add it with the address from its website.')
          else
            const KitHeading('Not the one you want?'),
        ],
        KitGroup(children: [
          KitRow(
              leading: const Icon(Icons.link, color: C.ink),
              title: 'Add your own AI',
              detail: 'Any AI that gives you an address and a key',
              trailing: rowArrow,
              onTap: widget.onOwn),
        ]),
      ],
    );
  }

  Widget _row(AiProvider p) {
    final added = widget.ai.byId(p.id) != null;
    return KitRow(
      leading: AiLogo(p),
      title: p.name,
      detail: p.recommended && !added ? '${p.company}. Recommended to start with' : p.company,
      value: added ? 'Added' : null,
      trailing: added ? null : rowArrow,
      onTap: () => widget.onPick(p),
    );
  }
}

class AiSearchField extends StatelessWidget {
  const AiSearchField({super.key, required this.hint, required this.onChanged});
  final String hint;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) {
    OutlineInputBorder line(Color c, double w) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide(color: c, width: w));
    return TextField(
      onChanged: onChanged,
      autocorrect: false,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.search, color: C.ink4),
          border: line(C.borderStrong, 1),
          enabledBorder: line(const Color(0xFF98A2B3), 1),
          focusedBorder: line(C.blue, 2)),
    );
  }
}

/// The key field, hidden by default, with Paste while it is empty.
class AiKeyField extends StatefulWidget {
  const AiKeyField({super.key, required this.controller, required this.onPaste, this.error, this.onDone});
  final TextEditingController controller;
  final VoidCallback onPaste;
  final VoidCallback? onDone;
  final String? error;
  @override
  State<AiKeyField> createState() => _AiKeyFieldState();
}

class _AiKeyFieldState extends State<AiKeyField> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) => _Field(
          label: 'API key',
          error: widget.error,
          child: TextField(
            controller: widget.controller,
            obscureText: !_shown,
            autocorrect: false,
            enableSuggestions: false,
            // Stops keyboards from learning the key.
            enableIMEPersonalizedLearning: false,
            keyboardType: TextInputType.visiblePassword,
            onSubmitted: (_) => widget.onDone?.call(),
            decoration: _decoration('Paste your key', bad: widget.error != null).copyWith(
              suffixIcon: widget.controller.text.isEmpty
                  ? TextButton(onPressed: widget.onPaste, child: const Text('Paste'))
                  : IconButton(
                      onPressed: () => setState(() => _shown = !_shown),
                      icon: Icon(_shown ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: C.ink3),
                      tooltip: _shown ? 'Hide the key' : 'Show the key'),
            ),
          ),
        ),
      );
}

InputDecoration _decoration(String hint, {bool bad = false}) {
  OutlineInputBorder line(Color c, double w) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: w));
  return InputDecoration(
      hintText: hint, enabledBorder: bad ? line(C.red, 2) : line(const Color(0xFF98A2B3), 1), focusedBorder: line(bad ? C.red : C.blue, 2));
}

class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child, this.error, this.help});
  final String label;
  final Widget child;
  final String? error, help;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ExcludeSemantics(child: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink2))),
          const SizedBox(height: 6),
          Semantics(label: label, child: child),
          if (error != null)
            KitFieldError(error!)
          else if (help != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(help!, style: const TextStyle(fontSize: 13.5, color: C.ink4))),
        ]),
      );
}

/// The key of an AI whose address is known.
class AiKeyPane extends StatelessWidget {
  const AiKeyPane(
      {super.key, required this.provider, required this.keyText, required this.onBack, required this.onOpenSite, required this.onPaste, required this.onTest, this.error, this.replacing = false, this.wide = false});
  final AiProvider provider;
  final TextEditingController keyText;
  final VoidCallback onBack, onPaste, onTest;
  final VoidCallback? onOpenSite;
  final String? error;
  final bool replacing, wide;

  @override
  Widget build(BuildContext context) {
    final p = provider;
    return KitPane(
      title: replacing ? 'Replace key' : 'Add ${p.name}',
      onBack: onBack,
      wide: wide,
      footer: [_TestButton(keyText: keyText, onTest: onTest)],
      children: [
        AiTop(p, title: Text(p.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)), detail: 'Your key and pages go to ${p.host}'),
        KitGroup(children: [
          KitRow(
            title: p.listedAsFree ? 'Get a free key' : 'Get your key',
            detail: p.keyPlace.isEmpty ? 'Sign in on the website of ${p.name}, create an API key and copy it' : 'Sign in at ${p.keyPlace}, create a key and copy it',
            trailing: onOpenSite == null ? null : SoftButton(label: 'Open', icon: Icons.open_in_new, small: true, onPressed: onOpenSite),
          ),
        ]),
        AiKeyField(controller: keyText, onPaste: onPaste, error: error, onDone: onTest),
        if (p.origin != AiOrigin.builtIn)
          const KitCaution(
              title: 'CardioReg hasn’t tested this AI',
              text: 'Use it only if you trust this company. It will read a sample page first, so you can see how well it does. Check its values with extra care.'),
        const KitNote(Icons.lock_outline, AiCopy.keyLocked),
        if (p.mayKeepFree)
          KitNote(Icons.info_outline, 'On free plans, ${p.freeRule == FreeRule.price ? 'the AI company' : p.company} may keep what you send. Identity details are covered first.'),
      ],
    );
  }
}

class _TestButton extends StatelessWidget {
  const _TestButton({required this.keyText, required this.onTest, this.also = const []});
  final TextEditingController keyText;
  final List<TextEditingController> also;
  final VoidCallback onTest;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([keyText, ...also]),
        builder: (context, _) =>
            FilledButton(onPressed: [keyText, ...also].every((c) => c.text.trim().isNotEmpty) ? onTest : null, child: const Text('Test and save')),
      );
}

/// Name, address, connection type and key of any other AI.
class AiOwnPane extends StatelessWidget {
  const AiOwnPane(
      {super.key, required this.name, required this.address, required this.keyText, required this.wire, required this.onWire, required this.onBack, required this.onPaste, required this.onTest, this.addressError, this.keyError, this.wide = false});
  final TextEditingController name, address, keyText;
  final AiWire wire;
  final ValueChanged<AiWire> onWire;
  final VoidCallback onBack, onPaste, onTest;
  final String? addressError, keyError;
  final bool wide;

  @override
  Widget build(BuildContext context) => KitPane(
        title: 'Add your own AI',
        onBack: onBack,
        wide: wide,
        footer: [_TestButton(keyText: keyText, also: [name, address], onTest: onTest)],
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text('Copy these from the AI’s website, on its “API” page.', style: TextStyle(fontSize: 15, color: C.ink3, height: 1.45)),
          ),
          _Field(
            label: 'Name',
            child: TextField(controller: name, textCapitalization: TextCapitalization.words, maxLength: 40, decoration: _decoration('For example, Hospital AI').copyWith(counterText: '')),
          ),
          _Field(
            label: 'Address',
            error: addressError,
            help: 'Often called “base URL”. It usually ends in /v1.',
            child: TextField(
                controller: address, autocorrect: false, enableSuggestions: false, keyboardType: TextInputType.url, decoration: _decoration('https://', bad: addressError != null)),
          ),
          _Field(
            label: 'Connection type',
            help: 'Most AIs use the OpenAI type.',
            child: KitSegments<AiWire>(label: 'Connection type', choices: {for (final w in AiWire.values) w: w.label}, value: wire, onChanged: onWire),
          ),
          AiKeyField(controller: keyText, onPaste: onPaste, error: keyError, onDone: onTest),
          const KitCaution(title: 'Add only an AI you trust', text: 'Covered pages will be sent to this address. CardioReg hasn’t tested it.'),
          const KitNote(Icons.lock_outline, AiCopy.keyLocked),
        ],
      );
}

/// The two "which model" rows, with the choice between free and paid above them when there is one.
class AiModelRows extends StatelessWidget {
  const AiModelRows({super.key, required this.ai, required this.onPlan, required this.onOpen});
  final SavedAi ai;
  final ValueChanged<ModelPlan> onPlan;
  final ValueChanged<PageKind> onOpen;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const KitHeading('Models'),
        AiPlanChoice(ai: ai, onPlan: onPlan),
        KitGroup(children: [
          for (final (k, title) in const [(PageKind.handwritten, 'For handwritten pages'), (PageKind.printed, 'For printed pages')])
            KitRow(
              title: title,
              detail: ModelChoice.inUse(ai, k)?.name ?? 'No model to use',
              value: ai.models.any((m) => m.id == ai.picks[k]) ? 'Chosen' : 'Automatic',
              trailing: rowArrow,
              onTap: () => onOpen(k),
            ),
        ]),
      ]);
}

/// Free, Paid or Both; one plain line when the AI has only one kind; nothing when that isn't known.
class AiPlanChoice extends StatelessWidget {
  const AiPlanChoice({super.key, required this.ai, required this.onPlan});
  final SavedAi ai;
  final ValueChanged<ModelPlan> onPlan;

  @override
  Widget build(BuildContext context) {
    final free = ai.models.any((m) => m.free == true), paid = ai.models.any((m) => m.free == false);
    Widget line(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10), child: Text(t, style: const TextStyle(fontSize: 13.5, color: C.ink4, height: 1.45)));
    if (free && paid) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KitSegments<ModelPlan>(label: 'Free or paid models', choices: planChoices, value: ai.plan, onChanged: onPlan),
        const SizedBox(height: 8),
        line(AiCopy.plan(ai.plan, ai.provider, unknown: ai.models.any((m) => m.free == null && ai.plan.allows(m)))),
      ]);
    }
    if (free) return line('All ${ai.name} models are free, up to a limit.');
    if (paid) return line('${ai.name} has no free models. ${AiCopy.company(ai.provider)} charges you for each page.');
    return const SizedBox.shrink();
  }
}

/// The three checks, live, and what came out.
class AiTestPane extends StatelessWidget {
  const AiTestPane(
      {super.key, required this.ai, required this.step, required this.result, required this.onBack, required this.onDone, required this.onRetry, required this.onLater, required this.onOther, required this.onPlan, required this.onModel, this.wide = false});
  final SavedAi ai;
  final TestStep step;
  final TestResult? result;
  final VoidCallback onBack, onDone, onRetry, onLater, onOther;
  final ValueChanged<ModelPlan> onPlan;
  final ValueChanged<PageKind> onModel;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final failed = r?.problem;
    final stop = failed == null ? null : AiCopy.stopped(failed, ai.name, r!.modelName, r.score, ai.provider.place);
    final at = failed != null ? r!.failedAt! : step;
    final chooseModel = failed == AiProblem.cannotRead || failed == AiProblem.modelUnavailable;
    return KitPane(
      title: stop?.title ?? (r == null ? 'Testing ${ai.name}' : '${ai.name} is ready'),
      onBack: onBack,
      wide: wide,
      footer: [
        if (r == null)
          TextButton(onPressed: onBack, child: const Text('Cancel'))
        else if (r.passed)
          FilledButton(onPressed: onDone, child: const Text('Done'))
        else if (chooseModel && ai.models.isNotEmpty) ...[
          FilledButton(onPressed: () => onModel(PageKind.handwritten), child: const Text('Choose another model')),
          TextButton(onPressed: onOther, child: const Text('Add a different AI')),
        ] else ...[
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
          TextButton(onPressed: onLater, child: const Text('Save and test later')),
        ],
      ],
      children: [
        Semantics(
          liveRegion: true,
          child: KitGroup(children: [
            for (final (s, text) in [(TestStep.connect, 'Connecting to ${ai.name}'), (TestStep.key, 'Checking the key'), (TestStep.page, 'Reading a sample page')])
              _step(text, done: r?.passed == true || s.index < at.index, now: r == null && s == at, problem: s == at ? stop?.step : null,
                  detail: s == TestStep.page && r?.passed == true ? '${r!.score} of 12 values right' : null),
          ]),
        ),
        if (r == null) const KitNote(Icons.info_outline, 'The sample is a made-up report. No patient’s page is used.'),
        if (stop != null) KitNote(Icons.info_outline, stop.advice),
        if (r?.passed == true) ...[
          AiModelRows(ai: ai, onPlan: onPlan, onOpen: onModel),
          const KitNote(Icons.info_outline, AiCopy.sampleNote),
        ],
      ],
    );
  }

  Widget _step(String text, {required bool done, required bool now, String? problem, String? detail}) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            SizedBox(
              width: 24,
              child: Center(
                child: problem != null
                    ? const Icon(Icons.error_outline, color: C.red, semanticLabel: 'Stopped')
                    : done
                        ? const Icon(Icons.check, color: Color(0xFF067647), semanticLabel: 'Done')
                        : now
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 3))
                            : const Icon(Icons.circle_outlined, size: 14, color: Color(0xFF98A2B3), semanticLabel: 'Waiting'),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(text,
                    style: TextStyle(fontSize: 16, fontWeight: done || now || problem != null ? FontWeight.w600 : FontWeight.w500, color: done || now || problem != null ? C.ink : C.ink4)),
                if (problem ?? detail case final line?)
                  Text(line, style: TextStyle(fontSize: 13.5, color: problem != null ? C.red : C.ink4, height: 1.4)),
              ]),
            ),
          ]),
        ),
      );
}

/// One AI that is added.
class AiOnePane extends StatelessWidget {
  const AiOnePane(
      {super.key, required this.ai, required this.onBack, required this.onReplace, required this.onTest, required this.onRemove, required this.onPlan, required this.onModel, this.wide = false});
  final SavedAi ai;
  final VoidCallback onBack, onReplace, onTest, onRemove;
  final ValueChanged<ModelPlan> onPlan;
  final ValueChanged<PageKind> onModel;
  final bool wide;

  @override
  Widget build(BuildContext context) => KitPane(
        title: ai.name,
        onBack: onBack,
        wide: wide,
        children: [
          AiTop(ai.provider, title: AiStatusLabel(ai.status), detail: ai.provider.host),
          switch (ai.status) {
            AiStatus.badKey => KitCaution(
                title: '${ai.name} no longer accepts this key',
                text: 'It may have been deleted or expired. Pages wait until it works again.',
                action: FilledButton(onPressed: onReplace, child: const Text('Replace key'))),
            AiStatus.limit => const KitCaution(
                title: 'Today’s free limit is used up', text: 'It works again by itself when the limit resets. To go on now, add another AI.'),
            AiStatus.noCredit => KitCaution(title: 'No credit left', text: 'Add credit at ${ai.provider.place}, then test the key again.'),
            _ => const SizedBox.shrink(),
          },
          const KitHeading('Key'),
          KitGroup(children: [
            KitRow(title: 'Ends in ${ai.keyEnd}', detail: 'Added ${AiCopy.day(ai.addedAt)}', trailing: SoftButton(label: 'Replace', small: true, onPressed: onReplace)),
            KitRow(title: ai.status == AiStatus.untested ? 'Test the key' : 'Test again', detail: 'Reads the sample page', trailing: rowArrow, onTap: onTest),
          ]),
          if (ai.models.isNotEmpty) AiModelRows(ai: ai, onPlan: onPlan, onOpen: onModel),
          const SizedBox(height: 16),
          TextButton(style: TextButton.styleFrom(foregroundColor: C.red), onPressed: onRemove, child: Text('Remove ${ai.name}')),
        ],
      );
}

/// Every model of the AI that can read photos.
class AiModelsPane extends StatefulWidget {
  const AiModelsPane({super.key, required this.ai, required this.kind, required this.onBack, required this.onPick, required this.onPlan, this.onRefresh, this.refreshing = false, this.wide = false});
  final SavedAi ai;
  final PageKind kind;
  final VoidCallback onBack;

  /// Null when the list was fetched a moment ago (while adding).
  final VoidCallback? onRefresh;
  final bool refreshing, wide;

  /// The model's id, or null for Automatic.
  final ValueChanged<String?> onPick;
  final ValueChanged<ModelPlan> onPlan;
  @override
  State<AiModelsPane> createState() => _AiModelsPaneState();
}

class _AiModelsPaneState extends State<AiModelsPane> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final ai = widget.ai, hand = widget.kind == PageKind.handwritten;
    final q = _query.trim().toLowerCase();
    final all = [for (final m in ai.models) if (ai.plan.allows(m)) m];
    final shown = [for (final m in all) if ('${m.name} ${m.id}'.toLowerCase().contains(q)) m];
    final auto = ModelChoice.automatic(ai, widget.kind);
    final picked = ai.models.any((m) => m.id == ai.picks[widget.kind]) ? ai.picks[widget.kind] : null;
    return KitPane(
      title: hand ? 'Model for handwriting' : 'Model for printed pages',
      subtitle: widget.refreshing ? 'Getting the latest list…' : AiCopy.updated(ai.modelsAt, DateTime.now()),
      onBack: widget.onBack,
      wide: widget.wide,
      action: widget.refreshing
          ? const SizedBox(width: 48, height: 48, child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 3))))
          : widget.onRefresh == null
              ? null
              : IconButton(onPressed: widget.onRefresh, icon: const Icon(Icons.refresh), tooltip: 'Get the latest models'),
      children: [
        AiPlanChoice(ai: ai, onPlan: widget.onPlan),
        if (ai.models.length > 8) AiSearchField(hint: 'Search ${ai.name} models', onChanged: (v) => setState(() => _query = v)),
        if (q.isEmpty)
          AiOption(
            title: 'Automatic',
            detail: auto == null ? 'No model to use' : 'Now ${auto.name}. ${hand ? 'The strongest one' : 'A fast one that is good with print'}',
            selected: picked == null,
            onTap: () => widget.onPick(null),
          ),
        KitHeading(q.isEmpty ? '${all.length} ${all.length == 1 ? 'model' : 'models'} to choose from' : '${shown.length} found'),
        if (shown.isEmpty)
          const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text('No model has that name. Try a shorter word.', style: TextStyle(fontSize: 14, color: C.ink3))),
        for (final m in shown)
          AiOption(
            key: ValueKey(m.id),
            title: m.name,
            detail: ai.unusable.contains(m.id) ? 'Didn’t work in the last test. ${AiCopy.cost(m)}' : AiCopy.cost(m),
            isNew: ai.newSince.containsKey(m.id),
            selected: picked == m.id,
            onTap: () => widget.onPick(m.id),
          ),
        const KitNote(Icons.info_outline, AiCopy.listNote),
      ],
    );
  }
}
