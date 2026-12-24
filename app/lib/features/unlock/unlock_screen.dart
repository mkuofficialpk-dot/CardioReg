import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/services.dart';
import '../../app/session.dart';
import '../../domain/domain.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import '../../widgets/logo.dart';
import 'pin_pad.dart';
import 'unlock_model.dart';

/// The first page after the opening animation: choose the person, then PIN or fingerprint. On a new device it first
/// makes the consultant.
class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key, required this.restore});

  /// Restores a backup; true when the records are back.
  final Future<bool> Function(BuildContext context) restore;

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> with UsesServices {
  late final model = UnlockModel(app.team, app.audit, onUnlocked: Session.i.unlock);

  @override
  void initState() {
    super.initState();
    model.load();
  }

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KitTheme(
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: whiteSystemBars.copyWith(systemNavigationBarColor: C.bg),
          child: Scaffold(
            backgroundColor: C.bg,
            body: SafeArea(
              child: ListenableBuilder(
                listenable: model,
                builder: (context, _) => switch (model.people) {
                  _ when model.failed => _failed(),
                  null => const Center(child: CircularProgressIndicator()),
                  [] => _SetUp(restore: widget.restore, onDone: model.load),
                  final people => _unlock(people),
                },
              ),
            ),
          ),
        ),
      );

  Widget _failed() => PinPage(builder: (_) => [
        const Text('The list of people could not be read.', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: C.ink2)),
        const SizedBox(height: 16),
        FilledButton(onPressed: model.load, child: const Text('Try again')),
      ]);

  Widget _unlock(List<Person> people) => PinPage(builder: (key) => [
        const CardioRegWordmark(width: 164),
        const SizedBox(height: 28),
        _People(people: people, chosen: model.who, onTap: model.choose),
        const SizedBox(height: 14),
        // Both states are equally high, so the keys stay where they are.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 84),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: model.paused
                ? [
                    Semantics(
                      label: 'Time left',
                      child: Text(model.timeLeft,
                          style: const TextStyle(
                              fontSize: 46, height: 1.05, fontWeight: FontWeight.w700, letterSpacing: -1.5, fontFeatures: [FontFeature.tabularFigures()])),
                    ),
                    const SizedBox(height: 6),
                    Text('${model.wrongPins} wrong PINs.\nClosing the app does not end the pause.',
                        textAlign: TextAlign.center, style: const TextStyle(fontSize: 14.5, color: C.ink3, height: 1.35)),
                  ]
                : [
                    PinDots(count: model.pin.length, wrong: model.error != null),
                    const SizedBox(height: 12),
                    PinLine('Enter PIN', error: model.error),
                  ],
          ),
        ),
        const SizedBox(height: 14),
        PinPad(
          size: key,
          enabled: !model.paused,
          onDigit: model.type,
          onDelete: model.delete,
          onFingerprint: model.fingerprint ? model.useFingerprint : null,
        ),
      ]);
}

/// Up to three people share the width; more slide sideways in one row.
class _People extends StatelessWidget {
  const _People({required this.people, required this.chosen, required this.onTap});
  final List<Person> people;
  final Person? chosen;
  final ValueChanged<Person> onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final width = math.max(
          // Room for a longer word when Android's text is set larger.
          MediaQuery.textScalerOf(context).scale(96),
          people.length == 1 ? 240.0 : math.min(132.0, box.maxWidth / math.min(people.length, 3.4)),
        );
        return Semantics(
          label: 'Who is signing in?',
          container: true,
          explicitChildNodes: true,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final p in people)
                Semantics(
                  button: true,
                  selected: p == chosen,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => onTap(p),
                    child: SizedBox(
                      width: width,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
                        child: Column(children: [
                          Container(
                            width: 74,
                            height: 74,
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                                shape: BoxShape.circle, border: p == chosen ? Border.all(color: C.blue, width: 2.5) : null),
                            child: Container(
                              alignment: Alignment.center,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: p == chosen ? C.nav : C.track),
                              child: ExcludeSemantics(
                                child: Text(p.initials,
                                    textScaler: TextScaler.noScaling,
                                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: p == chosen ? Colors.white : C.ink2)),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(p.name,
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 14.5, height: 1.25, fontWeight: FontWeight.w600, color: p == chosen ? C.ink : C.ink3)),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        );
      });
}

class _SetUp extends StatefulWidget {
  const _SetUp({required this.restore, required this.onDone});
  final Future<bool> Function(BuildContext context) restore;
  final VoidCallback onDone;

  @override
  State<_SetUp> createState() => _SetUpState();
}

class _SetUpState extends State<_SetUp> with UsesServices {
  late final model = SetUpModel(app.team, onDone: widget.onDone);
  final _name = TextEditingController();

  @override
  void dispose() {
    model.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    if (await widget.restore(context) && mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) => PopScope(
          canPop: !model.named,
          onPopInvokedWithResult: (popped, _) => popped ? null : model.back(),
          child: model.named ? _pin() : _nameForm(),
        ),
      );

  static const _title = TextStyle(fontSize: 26, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -.6);
  static const _sub = TextStyle(fontSize: 15.5, color: C.ink3, height: 1.5);

  Widget _nameForm() => PinPage(builder: (_) => [
        const CardioRegMark(size: 64),
        const SizedBox(height: 20),
        Semantics(header: true, child: const Text('Set up CardioReg', textAlign: TextAlign.center, style: _title)),
        const SizedBox(height: 6),
        const Text('Your cardiac surgery registry. Encrypted on this device, and it works without internet.', textAlign: TextAlign.center, style: _sub),
        const SizedBox(height: 28),
        KitGroup(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
            child: KitField(
              label: 'Your name',
              controller: _name,
              hint: 'For example Dr. Sajid Hamid',
              capitals: TextCapitalization.words,
              under: 'You will be the consultant, with full access. Add your team later in Settings.',
              onChanged: model.typeName,
            ),
          ),
        ]),
        const SizedBox(height: 24),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: model.canContinue ? model.next : null, child: const Text('Next: choose a PIN'))),
        const SizedBox(height: 6),
        TextButton(onPressed: _restore, child: const Text('I have a backup, restore it')),
      ]);

  Widget _pin() => Stack(children: [
        PinPage(builder: (key) => [
              const SizedBox(height: 32),
              Semantics(
                  header: true,
                  child: Text(model.again ? 'Enter the same PIN again' : 'Choose a 6-digit PIN', textAlign: TextAlign.center, style: _title)),
              const SizedBox(height: 28),
              PinDots(count: model.pin.length, wrong: model.error != null),
              const SizedBox(height: 14),
              PinLine('You will use it every time you open CardioReg.', error: model.error),
              const SizedBox(height: 26),
              PinPad(size: key, onDigit: model.type, onDelete: model.delete),
            ]),
        Positioned(left: 8, top: 8, child: IconButton(onPressed: model.back, icon: const Icon(Icons.arrow_back), tooltip: 'Back')),
      ]);
}
