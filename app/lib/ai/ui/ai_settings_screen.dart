// Settings › AI for reading. Phone: one screen at a time. Tablet: the list on the left, the rest on the right.
//
// The key lives in one text field while it is typed. It is cleared as soon as it is saved or the user leaves.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/domain.dart';
import '../../app/services.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show isPhone;
import '../ai_controller.dart';
import '../ai_tester.dart';
import '../catalog/model_choice.dart';
import '../model/ai_model.dart';
import '../model/ai_provider.dart';
import '../model/saved_ai.dart';
import '../net/ai_problem.dart';
import 'ai_copy.dart';
import 'ai_kit.dart';
import 'ai_panes.dart';

/// Opens the screen, and says so plainly if the settings can't be read.
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({super.key, required this.person});
  final Person person;
  static Route<void> route(Person person) => MaterialPageRoute(builder: (_) => AiSettingsPage(person: person));
  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> with UsesServices {
  late Future<AiController> _open = AiController.open();

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _open,
        builder: (context, s) => switch (s) {
          AsyncSnapshot(:final data?) => AiSettingsScreen(
              ai: data,
              canChange: widget.person.canManageTeam,
              onAudit: (action, name) => app.audit.add(widget.person, action, detail: name),
            ),
          AsyncSnapshot(hasError: true) => Scaffold(
              appBar: AppBar(title: const Text(AiCopy.title)),
              body: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('The AI settings could not be opened. Your records are not affected.'),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: () => setState(() => _open = AiController.open()), child: const Text('Try again')),
                ]),
              ),
            ),
          _ => const Scaffold(backgroundColor: C.bg, body: Center(child: CircularProgressIndicator())),
        },
      );
}

/// The left side on a tablet.
const _listWidth = 372.0;

enum _View { add, key, own, test, one, models }

class AiSettingsScreen extends StatefulWidget {
  const AiSettingsScreen({super.key, required this.ai, required this.canChange, required this.onAudit, this.openUrl = _launch});
  final AiController ai;

  /// Only the person who manages the team may add, change or remove an AI.
  final bool canChange;

  /// Writes to the app's audit log: what was done and to which AI. Never the key.
  final Future<void> Function(String action, String name) onAudit;
  final Future<bool> Function(Uri) openUrl;

  static Future<bool> _launch(Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);
  @override
  State<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends State<AiSettingsScreen> {
  AiController get _ai => widget.ai;

  /// The screens opened on top of the list, the visible one last.
  final List<_View> _views = [];

  final _key = TextEditingController(), _ownName = TextEditingController(), _ownAddress = TextEditingController();
  AiWire _ownWire = AiWire.openai;
  String? _keyError, _addressError;

  /// The AI being added, tested or looked at. For one that is already added, the saved one is used ([_current]).
  SavedAi? _draft;
  bool _replacing = false;

  /// Testing with the key that is already saved.
  bool _testingSaved = false;
  TestStep _step = TestStep.connect;
  TestResult? _result;
  PageKind _kind = PageKind.handwritten;
  bool _refreshing = false;

  /// Raised whenever a running test no longer matters.
  int _run = 0;

  _View? get _view => _views.lastOrNull;
  bool get _adding => _views.contains(_View.test);
  SavedAi get _current => _adding ? _draft! : _ai.byId(_draft!.id) ?? _draft!;

  @override
  void initState() {
    super.initState();
    _key.addListener(_clearKeyError);
    _ownAddress.addListener(_clearAddressError);
    if (widget.canChange) unawaited(_ai.refreshOld());
  }

  @override
  void dispose() {
    _run++;
    _key.dispose();
    _ownName.dispose();
    _ownAddress.dispose();
    super.dispose();
  }

  String _lastKey = '';
  void _clearKeyError() {
    if (_key.text == _lastKey) return;
    _lastKey = _key.text;
    if (_keyError != null) setState(() => _keyError = null);
  }

  void _clearAddressError() {
    if (_addressError != null && _ownAddress.text != _badAddress) setState(() => _addressError = null);
  }

  String _badAddress = '';

  // ------------------------------------------------------------------ moving around

  void _show(_View v) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() => _views.add(v));
  }

  void _back() {
    if (_views.isEmpty) return;
    _run++;
    setState(() {
      final left = _views.removeLast();
      if (left == _View.key || left == _View.own) _forgetKey();
      if (left == _View.test) _result = null;
    });
  }

  void _forgetKey() {
    _key.clear();
    _keyError = null;
    _replacing = false;
  }

  void _closeAll([List<_View> then = const []]) {
    _run++;
    setState(() {
      _views
        ..clear()
        ..addAll(then);
      _forgetKey();
      _ownName.clear();
      _ownAddress.clear();
      _ownWire = AiWire.openai;
      _addressError = null;
      _result = null;
      _testingSaved = false;
    });
  }

  void _openAdd() {
    _closeAll([_View.add]);
    unawaited(_ai.updateOldDirectory());
  }

  void _openOne(String id) {
    _closeAll([_View.one]);
    _draft = _ai.byId(id);
  }

  /// A short message, above the button at the bottom so that it never covers it.
  void _say(String text) {
    if (!mounted) return;
    final width = MediaQuery.sizeOf(context).width;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        margin: isPhone(context) ? const EdgeInsets.fromLTRB(16, 0, 16, 92) : EdgeInsets.fromLTRB(_listWidth + (width - _listWidth - 480) / 2, 0, (width - _listWidth - 480) / 2, 92),
      ));
  }

  // ------------------------------------------------------------------ adding

  void _pick(AiProvider p) {
    if (_ai.byId(p.id) != null) return _openOne(p.id);
    _draft = _ai.draft(p);
    _show(_View.key);
  }

  Future<void> _paste() async {
    final text = AiController.tidyKey((await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '');
    if (!mounted) return;
    if (text.isEmpty) return _say('Nothing is copied yet. Copy the key first.');
    _key.text = text;
  }

  Future<void> _openSite(AiProvider p) async {
    var ok = false;
    try {
      ok = await widget.openUrl(Uri.parse(p.keyPage));
    } on PlatformException {
      ok = false;
    }
    if (!ok) _say('Couldn’t open the browser. Go to ${p.keyPage.replaceFirst('https://', '')}');
  }

  void _testKey() {
    if (AiController.tidyKey(_key.text).isEmpty) return;
    if (_view == _View.own) {
      final checked = checkAddress(_ownAddress.text);
      if (checked.base == null) {
        _badAddress = _ownAddress.text;
        return setState(() => _addressError = checked.problem);
      }
      _draft = _ai.draft(AiProvider(
          id: 'own_${DateTime.now().millisecondsSinceEpoch}', name: _ownName.text.trim(), base: checked.base!, wire: _ownWire, origin: AiOrigin.own));
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _testingSaved = false;
    _show(_View.test);
    unawaited(_runTest());
  }

  void _testAgain() {
    _draft = _current;
    _testingSaved = true;
    _show(_View.test);
    unawaited(_runTest());
  }

  Future<void> _runTest() async {
    final run = ++_run;
    setState(() {
      _result = null;
      _step = TestStep.connect;
    });
    void onStep(TestStep s) {
      if (run == _run && mounted) setState(() => _step = s);
    }

    final r = _testingSaved ? await _ai.testSaved(_draft!, onStep: onStep) : await _ai.test(_draft!, AiController.tidyKey(_key.text), onStep: onStep);
    if (run != _run || !mounted) return;
    final problem = r == null ? AiProblem.badKey : r.problem;
    if (r != null) _draft = r.ai;
    if (problem == AiProblem.badKey) return _keyRefused();
    if (problem == AiProblem.limit) return _save(AiStatus.limit, '${_draft!.name} saved. Its limit is used up for now.');
    if (problem == AiProblem.notAnAi && _views.contains(_View.own)) {
      _badAddress = _ownAddress.text;
      return setState(() {
        _views.removeLast();
        _addressError = AiCopy.notAnAi;
      });
    }
    setState(() => _result = r);
  }

  Future<void> _keyRefused() async {
    if (_testingSaved) {
      await _ai.update(_ai.byId(_draft!.id)!.copyWith(status: AiStatus.badKey));
      return _openOne(_draft!.id);
    }
    setState(() {
      _views.removeLast();
      _keyError = AiCopy.badKey(_draft!.provider);
    });
  }

  Future<void> _save(AiStatus status, String message, {bool open = true}) async {
    final ai = _draft!, key = AiController.tidyKey(_key.text), known = _ai.byId(ai.id) != null;
    try {
      if (_testingSaved) {
        await _ai.update(ai.copyWith(status: status));
      } else {
        await _ai.add(ai, key, status);
        await widget.onAudit(known ? 'AI key replaced' : 'AI added', ai.name);
        // The key is safe now, so it doesn't need to stay on the clipboard.
        final copied = await Clipboard.getData(Clipboard.kTextPlain);
        if (AiController.tidyKey(copied?.text ?? '') == key) await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (e) {
      debugPrint('AI not saved: ${e.runtimeType}');
      return _say('Couldn’t save the key on this device. Try again.');
    }
    if (!mounted) return;
    open ? _openOne(ai.id) : _closeAll();
    _say(message);
  }

  // ------------------------------------------------------------------ changing one that is added

  Future<void> _change(SavedAi ai) async {
    if (_adding) return setState(() => _draft = ai);
    await _ai.update(ai);
    if (mounted) setState(() {});
  }

  void _setPlan(ModelPlan p) => unawaited(_change(_current.copyWith(plan: p, picks: {})));

  void _openModels(PageKind k) {
    _kind = k;
    _show(_View.models);
  }

  void _pickModel(String? id) {
    unawaited(_change(_current.copyWith(picks: {..._current.picks}..removeWhere((k, _) => k == _kind)..addAll({if (id != null) _kind: id}))));
    _back();
    // A model chosen because the last one failed is tested at once.
    if (_view == _View.test && _result?.passed != true) unawaited(_runTest());
  }

  Future<void> _refresh() async {
    final name = _current.name;
    setState(() => _refreshing = true);
    final r = await _ai.refresh(_current.id);
    if (!mounted) return;
    setState(() => _refreshing = false);
    _say(r.problem != null
        ? AiCopy.refreshProblem(r.problem!, name)
        : r.added.isEmpty
            ? 'You have the latest list.'
            : '${r.added.length == 1 ? '1 new model: ${r.added.single}.' : '${r.added.length} new models.'}'
                '${r.nowUsed == null ? '' : ' ${r.nowUsed} read the sample page well, so Automatic uses it now.'}');
  }

  Future<void> _remove() async {
    final ai = _current;
    final other = ReadingPlan.of([for (final a in _ai.ais) if (a.id != ai.id) a], const {}).handwritten;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => KitTheme(
        child: AlertDialog(
          title: Text('Remove ${ai.name}?', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 400,
            child: Text(
                'Its key is erased from this device. ${other == null ? 'Pages will wait until you add another AI.' : '${other.name} will read the pages that are waiting.'} '
                'Values already read stay.\n\nTo cancel the key itself, delete it at ${ai.provider.place}.',
                style: const TextStyle(fontSize: 15, height: 1.45, color: C.ink3)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep it')),
            FilledButton(style: FilledButton.styleFrom(backgroundColor: C.red), onPressed: () => Navigator.pop(c, true), child: Text('Remove ${ai.name}')),
          ],
        ),
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await _ai.remove(ai);
      await widget.onAudit('AI removed', ai.name);
    } catch (e) {
      debugPrint('AI not removed: ${e.runtimeType}');
      return _say('Couldn’t remove it. Try again.');
    }
    _closeAll();
    _say('${ai.name} removed. Its key is erased.');
  }

  Future<void> _chooseReader(PageKind kind) async {
    final hand = kind == PageKind.handwritten;
    final now = _ai.readers[kind];
    final picked = await showModalBottomSheet<({String? id})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: C.surface,
      constraints: const BoxConstraints(maxWidth: 560),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(hand ? 'Who reads handwritten pages' : 'Who reads printed pages', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
                hand
                    ? 'Handwriting is the hardest to read, so the strongest model is best.'
                    : 'Print is easier. A fast model saves the strong one for handwriting.',
                style: const TextStyle(fontSize: 14.5, color: C.ink3, height: 1.45)),
            const SizedBox(height: 6),
            AiOption(
                title: 'Automatic',
                detail: 'Recommended. The best free model first. A paid one only if you have no free one',
                selected: now == null,
                onTap: () => Navigator.pop(c, (id: null))),
            for (final a in _ai.ais)
              AiOption(
                  title: a.name,
                  detail: ModelChoice.inUse(a, kind)?.name ?? 'No model to use',
                  selected: now == a.id,
                  onTap: () => Navigator.pop(c, (id: a.id))),
          ]),
        ),
      ),
    );
    if (picked != null) await _ai.setReader(kind, picked.id);
  }

  // ------------------------------------------------------------------ building

  Widget _home(BuildContext context, {bool split = false}) => AiHomePane(
        ai: _ai,
        canChange: widget.canChange,
        onBack: () => Navigator.pop(context),
        onAdd: _openAdd,
        onOpen: _openOne,
        onReader: _chooseReader,
        openId: split && _views.firstOrNull == _View.one ? _draft?.id : null,
        quiet: split && _view != null,
      );

  Widget _open(_View v, bool wide) => switch (v) {
        _View.add => AiAddPane(ai: _ai, onBack: _back, onPick: _pick, onOwn: () => _show(_View.own), wide: wide),
        _View.key => AiKeyPane(
            provider: _draft!.provider,
            keyText: _key,
            error: _keyError,
            replacing: _replacing,
            onBack: _back,
            onOpenSite: _draft!.provider.keyPage.isEmpty ? null : () => _openSite(_draft!.provider),
            onPaste: _paste,
            onTest: _testKey,
            wide: wide),
        _View.own => AiOwnPane(
            name: _ownName,
            address: _ownAddress,
            keyText: _key,
            wire: _ownWire,
            onWire: (w) => setState(() => _ownWire = w),
            addressError: _addressError,
            keyError: _keyError,
            onBack: _back,
            onPaste: _paste,
            onTest: _testKey,
            wide: wide),
        _View.test => AiTestPane(
            ai: _draft!,
            step: _step,
            result: _result,
            onBack: _back,
            onDone: () => _save(AiStatus.working, _ai.byId(_draft!.id) == null ? '${_draft!.name} added.' : '${_draft!.name} is working.', open: false),
            onRetry: _runTest,
            onLater: () => _save(_result?.problem == AiProblem.noCredit ? AiStatus.noCredit : AiStatus.untested, '${_draft!.name} saved. Test it when you’re ready.'),
            onOther: _openAdd,
            onPlan: _setPlan,
            onModel: _openModels,
            wide: wide),
        _View.one => AiOnePane(
            ai: _current,
            onBack: _back,
            onReplace: () {
              _draft = _current;
              _replacing = true;
              _show(_View.key);
            },
            onTest: _testAgain,
            onRemove: _remove,
            onPlan: _setPlan,
            onModel: _openModels,
            wide: wide),
        _View.models => AiModelsPane(
            ai: _current,
            kind: _kind,
            onBack: _back,
            onPick: _pickModel,
            onPlan: _setPlan,
            onRefresh: _adding ? null : _refresh,
            refreshing: _refreshing,
            wide: wide),
      };

  @override
  Widget build(BuildContext context) => KitTheme(
        child: PopScope(
          canPop: _views.isEmpty,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: Scaffold(
            backgroundColor: C.bg,
            body: SafeArea(
              child: ListenableBuilder(
                listenable: _ai,
                builder: (context, _) {
                  final v = _view;
                  if (isPhone(context)) return v == null ? _home(context) : KeyedSubtree(key: ValueKey(v), child: _open(v, false));
                  return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(width: _listWidth, child: _home(context, split: true)),
                    const VerticalDivider(width: 1, thickness: 1, color: C.border),
                    Expanded(child: v == null ? AiNothingOpen(empty: _ai.ais.isEmpty) : KeyedSubtree(key: ValueKey(v), child: _open(v, true))),
                  ]);
                },
              ),
            ),
          ),
        ),
      );
}
