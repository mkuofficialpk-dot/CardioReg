import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/biometric.dart';
import '../data/store.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/logo.dart';
import 'backup.dart';

class LockScreen extends StatefulWidget {
  const LockScreen({super.key});
  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  List<Person>? people;
  int who = 0;
  String pin = '';
  String? error;
  int fails = 0;
  DateTime? waitUntil;
  bool checking = false;
  bool bioOn = false;
  bool _autoTried = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await Store.i.people();
    fails = int.tryParse(await Prefs.get('pin_fails') ?? '') ?? 0;
    waitUntil = DateTime.tryParse(await Prefs.get('pin_wait') ?? '');
    if (waitUntil != null && waitUntil!.isAfter(DateTime.now())) {
      error = 'Too many wrong PINs. Try again after ${_clock(waitUntil!)}.';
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
    await Store.i.log(p, 'unlock', null, how);
    Session.i.unlock(p);
  }

  static String _clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  Future<void> _press(String d) async {
    if (checking) return;
    if (waitUntil != null && DateTime.now().isBefore(waitUntil!)) {
      setState(() => error = 'Too many wrong PINs. Try again after ${_clock(waitUntil!)}.');
      return;
    }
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
    final ok = await Store.i.checkPin(p, pin);
    if (!mounted) return;
    if (ok) {
      await _unlocked(p, 'PIN');
      return;
    }
    // Wrong PIN. The count survives closing the app. From the 5th wrong PIN the wait doubles each time, up to 1 hour.
    fails++;
    await Prefs.set('pin_fails', '$fails');
    String msg;
    if (fails >= 5) {
      final secs = (30 * (1 << (fails - 5).clamp(0, 7))).clamp(30, 3600);
      waitUntil = DateTime.now().add(Duration(seconds: secs));
      await Prefs.set('pin_wait', waitUntil!.toIso8601String());
      await Store.i.log(p, 'wrong PIN', null, '$fails in a row');
      msg = 'Too many wrong PINs. Try again after ${_clock(waitUntil!)}.';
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
    return Scaffold(
      body: Row(children: [
        const _Brand(),
        Expanded(
          child: SafeArea(
            child: list == null
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                    ? _FirstRun(onDone: _load)
                    : _unlock(list),
          ),
        ),
      ]),
    );
  }

  Widget _unlock(List<Person> list) {
    final p = list[who.clamp(0, list.length - 1)];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Who is using CardioReg?', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          const SizedBox(height: 24),
          Wrap(spacing: 14, runSpacing: 14, alignment: WrapAlignment.center, children: [
            for (var i = 0; i < list.length; i++)
              _PersonTile(person: list[i], selected: i == who, onTap: () {
                setState(() {
                  who = i;
                  pin = '';
                  error = null;
                });
                _checkBio();
              }),
          ]),
          const SizedBox(height: 28),
          Text('Enter PIN for ${p.name}', style: const TextStyle(fontSize: 15, color: C.ink2)),
          const SizedBox(height: 16),
          Semantics(
            label: '${pin.length} of 6 digits entered',
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < 6; i++)
                Container(
                  width: 16,
                  height: 16,
                  margin: const EdgeInsets.symmetric(horizontal: 7),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < pin.length ? C.blue : null,
                    border: i < pin.length ? null : Border.all(color: const Color(0xFF98A2B3), width: 2),
                  ),
                ),
            ]),
          ),
          SizedBox(
            height: 36,
            child: Center(
              child: Text(error ?? '',
                  style: const TextStyle(color: C.red, fontSize: 14, fontWeight: FontWeight.w600), textAlign: TextAlign.center),
            ),
          ),
          PinPad(onKey: _press),
          if (bioOn) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
              onPressed: _bio,
              icon: const Icon(Icons.fingerprint),
              label: const Text('Use fingerprint'),
            ),
          ],
        ]),
      ),
    );
  }
}

class PinPad extends StatelessWidget {
  const PinPad({super.key, required this.onKey});
  final ValueChanged<String> onKey;

  @override
  Widget build(BuildContext context) {
    Widget key(String label, String value, {String? semantics}) => Padding(
          padding: const EdgeInsets.all(6),
          child: Semantics(
            label: semantics ?? label,
            button: true,
            excludeSemantics: true,
            child: Material(
              color: C.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: C.border)),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onKey(value),
                child: SizedBox(
                  width: 76,
                  height: 64,
                  child: Center(
                    child: value == 'del'
                        ? const Icon(Icons.backspace_outlined, color: C.ink)
                        : Text(label, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            ),
          ),
        );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']])
        Row(mainAxisSize: MainAxisSize.min, children: [for (final d in row) key(d, d)]),
      Row(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(width: 88, height: 76),
        key('0', '0'),
        key('', 'del', semantics: 'Delete'),
      ]),
    ]);
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({required this.person, required this.selected, required this.onTap});
  final Person person;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? C.blueSoft : C.surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: selected ? C.blue : C.borderStrong, width: selected ? 2 : 1)),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Container(
              width: 168,
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: selected ? C.blue : C.muted,
                  child: Text(person.initials,
                      style: TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w700, color: selected ? Colors.white : C.ink2)),
                ),
                const SizedBox(height: 10),
                Text(person.name,
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(person.role,
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: C.ink3)),
              ]),
            ),
          ),
        ),
      );
}

/// Tablet: the navy panel beside the sign-in. The logo's blue line runs on to the edge, towards the PIN.
class _Brand extends StatelessWidget {
  const _Brand();
  static const _width = 420.0, _inset = 48.0;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    if (screen.width < 900) return const SizedBox.shrink();
    // The mark takes about a third of the height, so the text below always fits.
    final mark = (screen.height * .42).clamp(180.0, 330.0);
    return Container(
      width: _width,
      color: C.nav,
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
          label: 'CardioReg',
          image: true,
          child: CustomPaint(size: Size(_width, mark), painter: const _BrandPainter(_inset)),
        ),
        const Spacer(),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: _inset),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('CardioReg',
                style: TextStyle(color: Colors.white, fontSize: 40, height: 1.1, fontWeight: FontWeight.w700, letterSpacing: -1)),
            SizedBox(height: 12),
            Text('Cardiac surgery registry for patient records and research.',
                style: TextStyle(color: Colors.white, fontSize: 17, height: 1.5)),
            SizedBox(height: 24),
            Text('Encrypted on this tablet. Locks itself after 2 minutes idle. Works without internet.',
                style: TextStyle(color: C.navInk, fontSize: 14, height: 1.5)),
          ]),
        ),
      ]),
    );
  }
}

class _BrandPainter extends CustomPainter {
  const _BrandPainter(this.inset);
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.height / 100;
    canvas.translate(inset - CardioRegLogo.left * scale, 0);
    canvas.scale(scale);
    CardioRegLogo.paintMark(canvas, LogoColors.dark, lineTo: CardioRegLogo.left + (size.width - inset) / scale);
  }

  @override
  bool shouldRepaint(_BrandPainter old) => old.inset != inset;
}

/// First launch: create the consultant's account.
class _FirstRun extends StatefulWidget {
  const _FirstRun({required this.onDone});
  final VoidCallback onDone;
  @override
  State<_FirstRun> createState() => _FirstRunState();
}

class _FirstRunState extends State<_FirstRun> {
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
    await Store.i.addPerson(name.text, Roles.consultant, pin, null);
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
            const Text('Set up CardioReg', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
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
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < 6; i++)
                  Container(
                    width: 16,
                    height: 16,
                    margin: const EdgeInsets.symmetric(horizontal: 7),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < pin.length ? C.blue : null,
                      border: i < pin.length ? null : Border.all(color: const Color(0xFF98A2B3), width: 2),
                    ),
                  ),
              ]),
              SizedBox(
                height: 36,
                child: Center(
                    child: Text(error ?? '', style: const TextStyle(color: C.red, fontWeight: FontWeight.w600))),
              ),
              PinPad(onKey: _key),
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
