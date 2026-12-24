import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/biometric.dart';
import '../domain/domain.dart';
import '../data/prefs.dart';
import '../app/services.dart';
import '../app/session.dart';
import '../theme.dart';
import '../widgets/common.dart' show isPhone;
import '../widgets/logo.dart';
import 'backup.dart';

class LockScreen extends StatefulWidget {
  const LockScreen({super.key});
  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> with UsesServices {
  List<Person>? people;
  int who = 0;
  String pin = '';
  String? error;
  int fails = 0;
  DateTime? waitUntil;
  bool checking = false;
  bool bioOn = false;
  bool _autoTried = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await app.team.people();
    fails = int.tryParse(await Prefs.get('pin_fails') ?? '') ?? 0;
    waitUntil = DateTime.tryParse(await Prefs.get('pin_wait') ?? '');
    if (waitUntil != null && waitUntil!.isAfter(DateTime.now())) {
      _countDown();
    }
    final last = await Prefs.get('last_person');
    final idx = p.indexWhere((x) => x.id == last);
    if (mounted) {
      setState(() {
        people = p;
        if (idx >= 0) who = idx;
      });
    }
    await _checkBio(autoPrompt: true);
  }

  Future<void> _checkBio({bool autoPrompt = false}) async {
    final list = people;
    if (list == null || list.isEmpty) return;
    final p = list[who.clamp(0, list.length - 1)];
    final on = await Biometric.enabledFor(p) && await Biometric.available();
    if (!mounted) return;
    setState(() => bioOn = on);
    if (on && autoPrompt && !_autoTried) {
      _autoTried = true;
      _bio();
    }
  }

  Future<void> _bio() async {
    final p = people![who];
    final ok = await Biometric.verify('Unlock CardioReg as ${p.name}');
    if (!ok || !mounted) return;
    await _unlocked(p, 'fingerprint');
  }

  Future<void> _unlocked(Person p, String how) async {
    await Prefs.set('pin_fails', null);
    await Prefs.set('pin_wait', null);
    await Prefs.set('last_person', p.id);
    await app.audit.add(p, 'unlock', detail: how);
    Session.i.unlock(p);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  bool get _paused => waitUntil != null && DateTime.now().isBefore(waitUntil!);

  /// Shows the time left until the pause after too many wrong PINs is over.
  void _countDown() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!_paused) t.cancel();
      if (mounted) setState(() {});
    });
  }

  /// Rounded up, so the last second shows 0:01 and not 0:00.
  String get _timeLeft {
    final left = waitUntil!.difference(DateTime.now()).inMilliseconds;
    final secs = (left / 1000).ceil().clamp(0, 3600);
    return '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
  }

  Future<void> _press(String d) async {
    if (checking || _paused) return;
    HapticFeedback.selectionClick();
    if (d == 'del') {
      setState(() => pin = pin.isEmpty ? '' : pin.substring(0, pin.length - 1));
      return;
    }
    if (pin.length >= 6) return;
    setState(() {
      pin += d;
      error = null;
    });
    if (pin.length < 6) return;
    setState(() => checking = true);
    final p = people![who];
    final ok = await app.team.checkPin(p, pin);
    if (!mounted) return;
    if (ok) {
      await _unlocked(p, 'PIN');
      return;
    }
    // Wrong PIN. The count survives closing the app. From the 5th wrong PIN the wait doubles each time, up to 1 hour.
    fails++;
    await Prefs.set('pin_fails', '$fails');
    String? msg;
    if (fails >= 5) {
      final secs = (30 * (1 << (fails - 5).clamp(0, 7))).clamp(30, 3600);
      waitUntil = DateTime.now().add(Duration(seconds: secs));
      await Prefs.set('pin_wait', waitUntil!.toIso8601String());
      await app.audit.add(p, 'wrong PIN', detail: '$fails in a row');
      _countDown();
    } else {
      msg = 'Wrong PIN · ${5 - fails} ${5 - fails == 1 ? 'try' : 'tries'} left before a pause';
    }
    if (!mounted) return;
    setState(() {
      checking = false;
      pin = '';
      error = msg;
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = people;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final body = list == null
        ? const Center(child: CircularProgressIndicator())
        : list.isEmpty
            ? _FirstRun(onDone: _load)
            : _unlock(list);
    // White like the splash screen, so the opening animation runs straight into it. The logo sits in the corner on a
    // tablet and above the sign-in on a phone.
    return Theme(
      data: brandTheme(Theme.of(context)),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: whiteSystemBars,
        child: Scaffold(
          backgroundColor: C.surface,
          body: SafeArea(
            child: wide
                ? Stack(children: [
                    Positioned.fill(child: body),
                    const Positioned(left: 40, top: 36, child: CardioRegWordmark(width: 176)),
                  ])
                : Column(children: [
                    const Padding(padding: EdgeInsets.only(top: 28, bottom: 4), child: CardioRegWordmark(width: 152)),
                    Expanded(child: body),
                  ]),
          ),
        ),
      ),
    );
  }

  /// Up to three people share the width; more slide sideways in one row, so the keys stay where they are.
  Widget _people(List<Person> list) => LayoutBuilder(builder: (context, box) {
        final width = list.length == 1 ? 260.0 : math.max(
                // Room for the longest word when Android's text is set larger.
                MediaQuery.textScalerOf(context).scale(92),
                math.min(148.0, box.maxWidth / math.min(list.length, 3.3)));
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < list.length; i++)
              _PersonTile(
                  person: list[i],
                  selected: i == who,
                  width: width,
                  onTap: () {
                    setState(() {
                      who = i;
                      pin = '';
                      error = null;
                    });
                    _checkBio();
                  }),
          ]),
        );
      });

  Widget _unlock(List<Person> list) {
    final p = list[who.clamp(0, list.length - 1)];
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(isPhone(context) ? 16 : 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Who is signing in?',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: -.4)),
          const SizedBox(height: 16),
          _people(list),
          const SizedBox(height: 12),
          // The two states have the same height, so the keys never move.
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 104),
            child: _paused
                ? Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Semantics(
                      label: 'Time left',
                      child: Text(_timeLeft,
                          style: const TextStyle(
                              fontFamily: brandFont,
                              fontSize: 44,
                              height: 1.1,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()])),
                    ),
                    const SizedBox(height: 4),
                    const Text('Too many wrong PINs. Try again after this.',
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: C.ink2)),
                  ])
                : Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('Enter PIN for ${p.name}', style: const TextStyle(fontSize: 15, color: C.ink2)),
                    const SizedBox(height: 16),
                    PinDots(count: pin.length, wrong: error != null && pin.isEmpty),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 36),
                      child: Center(
                        heightFactor: 1,
                        child: Text(error ?? '',
                            style: const TextStyle(color: C.red, fontSize: 14, fontWeight: FontWeight.w600),
                            textAlign: TextAlign.center),
                      ),
                    ),
                  ]),
          ),
          const SizedBox(height: 4),
          PinPad(onKey: _press, onFingerprint: bioOn ? _bio : null, canDelete: pin.isNotEmpty, enabled: !_paused),
        ]),
      ),
    );
  }
}

/// Six dots, one filled for each digit typed. Red for a moment after a wrong PIN.
class PinDots extends StatelessWidget {
  const PinDots({super.key, required this.count, this.wrong = false});
  final int count;
  final bool wrong;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$count of 6 digits entered',
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 6; i++)
            Container(
              width: 14,
              height: 14,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < count ? C.blue : null,
                border: i < count ? null : Border.all(color: wrong ? C.red : const Color(0xFF98A2B3), width: 2),
              ),
            ),
        ]),
      );
}

/// The number keys: flat round keys that turn into rounded squares while pressed, as on Android's own lock screen.
/// Fingerprint and delete are plain icons, so only the numbers look like number keys.
class PinPad extends StatelessWidget {
  const PinPad({super.key, required this.onKey, this.onFingerprint, this.canDelete = true, this.enabled = true});
  final ValueChanged<String> onKey;

  /// Shows a fingerprint key beside the 0. Null when the person has not turned fingerprint on.
  final VoidCallback? onFingerprint;

  /// False while no digit is typed: there is nothing to delete, so the key is not there.
  final bool canDelete;

  /// False during the pause after too many wrong PINs.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(width: 20), empty = SizedBox(width: _PadKey.size, height: _PadKey.size);
    Widget digit(String d) => _PadKey(
          label: d,
          onTap: enabled ? () => onKey(d) : null,
          child: Text(d,
              style: TextStyle(
                  fontFamily: brandFont, fontSize: 28, fontWeight: FontWeight.w500, color: enabled ? C.ink : C.ink3)),
        );
    final fingerprint = onFingerprint == null || !enabled
        ? empty
        : _PadKey(
            label: 'Use fingerprint',
            plain: true,
            onTap: onFingerprint,
            child: const Icon(Icons.fingerprint, color: C.blue, size: 34));
    final delete = !canDelete || !enabled
        ? empty
        : _PadKey(
            label: 'Delete',
            plain: true,
            onTap: () => onKey('del'),
            child: const Icon(Icons.backspace_outlined, color: C.ink2, size: 26));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      for (final row in [
        [digit('1'), digit('2'), digit('3')],
        [digit('4'), digit('5'), digit('6')],
        [digit('7'), digit('8'), digit('9')],
        [fingerprint, digit('0'), delete],
      ])
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [row[0], gap, row[1], gap, row[2]]),
        ),
    ]);
  }
}

class _PadKey extends StatefulWidget {
  const _PadKey({required this.label, required this.child, required this.onTap, this.plain = false});
  final String label;
  final Widget child;
  final VoidCallback? onTap;
  final bool plain;
  static const double size = 72;

  @override
  State<_PadKey> createState() => _PadKeyState();
}

class _PadKeyState extends State<_PadKey> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(_down ? 22 : _PadKey.size / 2);
    return Semantics(
      label: widget.label,
      button: true,
      enabled: widget.onTap != null,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 120),
        width: _PadKey.size,
        height: _PadKey.size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
            color: widget.plain ? Colors.transparent : (widget.onTap == null ? C.muted.withValues(alpha: .6) : C.muted),
            borderRadius: shape),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            onHighlightChanged: (v) => setState(() => _down = v),
            child: Center(child: widget.child),
          ),
        ),
      ),
    );
  }
}

/// One person to choose. The chosen one has a blue circle and the logo's blue line under the name.
class _PersonTile extends StatelessWidget {
  const _PersonTile({required this.person, required this.selected, required this.width, required this.onTap});
  final Person person;
  final bool selected;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Container(
              width: width,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Column(children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: selected ? C.blue : C.muted,
                  child: Text(person.initials,
                      style: TextStyle(
                          fontFamily: brandFont,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: selected ? Colors.white : C.ink2)),
                ),
                const SizedBox(height: 10),
                Text(person.name,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: selected ? C.ink : C.ink3)),
                const SizedBox(height: 2),
                Text(person.role.split(' · ').first,
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: C.ink3)),
                const SizedBox(height: 8),
                Container(width: 24, height: 4, color: selected ? C.blue : Colors.transparent),
              ]),
            ),
          ),
        ),
      );
}

/// First launch: create the consultant's account.
class _FirstRun extends StatefulWidget {
  const _FirstRun({required this.onDone});
  final VoidCallback onDone;
  @override
  State<_FirstRun> createState() => _FirstRunState();
}

class _FirstRunState extends State<_FirstRun> with UsesServices {
  final name = TextEditingController();
  String pin = '', first = '';
  String? error;
  bool saving = false;

  bool _named = false;

  Future<void> _key(String d) async {
    if (saving) return;
    setState(() {
      error = null;
      if (d == 'del') {
        pin = pin.isEmpty ? '' : pin.substring(0, pin.length - 1);
      } else if (pin.length < 6) {
        pin += d;
      }
    });
    if (pin.length < 6) return;
    if (first.isEmpty) {
      setState(() {
        first = pin;
        pin = '';
      });
      return;
    }
    if (pin != first) {
      setState(() {
        error = 'The PINs did not match. Choose a PIN again.';
        first = '';
        pin = '';
      });
      return;
    }
    setState(() => saving = true);
    await app.team.add(name.text, Roles.consultant, pin, null);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: SizedBox(
          width: 460,
          child: Column(crossAxisAlignment: CrossAxisAlignment.center, children: [
            const Text('Set up CardioReg', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: -.4)),
            const SizedBox(height: 8),
            const Text('You will be the consultant with full access. You can add your team later in Settings.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.ink3, height: 1.45)),
            const SizedBox(height: 24),
            if (!_named) ...[
              OutlinedButton.icon(
                onPressed: () async {
                  final ok = await Backup.restore(context, null);
                  if (ok) widget.onDone();
                },
                icon: const Icon(Icons.restore),
                label: const Text('New tablet? Restore from a backup'),
              ),
              const SizedBox(height: 20),
              const Row(children: [
                Expanded(child: Divider()),
                Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('or start fresh', style: TextStyle(color: C.ink3))),
                Expanded(child: Divider()),
              ]),
              const SizedBox(height: 20),
              TextField(
                controller: name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                style: const TextStyle(fontSize: 18),
                decoration: const InputDecoration(labelText: 'Your name', hintText: 'e.g. Dr. Sajid Hamid'),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) {
                  if (name.text.trim().isNotEmpty) setState(() => _named = true);
                },
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: name.text.trim().isEmpty ? null : () => setState(() => _named = true),
                  child: const Text('Next: choose a PIN'),
                ),
              ),
            ] else ...[
              Text(first.isEmpty ? 'Choose a 6-digit PIN' : 'Enter the same PIN again',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              PinDots(count: pin.length, wrong: error != null && pin.isEmpty),
              SizedBox(
                height: 36,
                child: Center(
                    child: Text(error ?? '', style: const TextStyle(color: C.red, fontWeight: FontWeight.w600))),
              ),
              PinPad(onKey: _key, canDelete: pin.isNotEmpty),
              const SizedBox(height: 8),
              TextButton(onPressed: () => setState(() {
                    _named = false;
                    first = '';
                    pin = '';
                  }), child: Text('Back · ${name.text.trim()}')),
            ],
          ]),
        ),
      ),
    );
  }
}
