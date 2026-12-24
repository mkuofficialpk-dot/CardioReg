import 'package:flutter/material.dart';

import '../../ai/ui/ai_kit.dart' show AiOption;
import '../../app/services.dart';
import '../../domain/domain.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show toast;
import '../../widgets/kit.dart';
import '../unlock/pin_pad.dart';
import '../unlock/unlock_model.dart';
import 'settings_model.dart';

class PersonCircle extends StatelessWidget {
  const PersonCircle(this.person, {super.key, this.dark = false});
  final Person person;

  /// The person who is using the app now.
  final bool dark;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CircleAvatar(
          radius: 22,
          backgroundColor: dark ? C.nav : C.track,
          child: Text(person.initials,
              textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: dark ? Colors.white : C.ink2)),
        ),
      );
}

class TeamPage extends StatelessWidget {
  const TeamPage({super.key, required this.model});
  final SettingsModel model;

  Future<void> _add(BuildContext context) async {
    final picked = await kitSheet<({String name, String role})>(context, plain: false, builder: (_) => const _AddPerson());
    if (picked == null || !context.mounted) return;
    final added = await Navigator.of(context, rootNavigator: true)
        .push<bool>(MaterialPageRoute(builder: (_) => _TheirPin(name: picked.name, role: picked.role, by: model.person)));
    await model.loadTeam();
    if (added == true && context.mounted) toast(context, '${picked.name} can now unlock CardioReg with their own PIN.');
  }

  Future<void> _open(BuildContext context, Person p) async {
    final remove = await kitSheet<bool>(context, builder: (c) {
      final role = roleWords(p.role);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KitSheetTitle(p.name),
        Text('${role.name}. ${role.can}.', style: const TextStyle(fontSize: 15, color: C.ink3, height: 1.45)),
        const SizedBox(height: 18),
        SoftButton(label: 'Remove from the team', icon: Icons.person_remove_outlined, ink: C.red, onPressed: () => Navigator.pop(c, true)),
      ]);
    });
    if (remove != true || !context.mounted) return;
    final yes = await kitConfirm(context,
        title: 'Remove ${p.name}?',
        text: 'They can no longer unlock CardioReg. Records they entered stay, with their name.',
        yes: 'Remove',
        danger: true);
    if (!yes) return;
    final ok = await model.removePerson(p);
    if (context.mounted) toast(context, ok ? '${p.name} removed.' : 'This could not be saved. Try again.');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final n = model.team.length;
          return KitPage(
            title: 'Team',
            subtitle: '$n ${n == 1 ? 'person' : 'people'}',
            actions: [
              if (model.canManage)
                FilledButton.icon(onPressed: () => _add(context), icon: const Icon(Icons.person_add_alt), label: const Text('Add person')),
            ],
            children: [
              KitGroup(children: [
                for (final p in model.team) _row(context, p, you: p.id == model.person.id),
              ]),
              const KitNote(Icons.info_outline, 'Each person unlocks with their own PIN. Every record shows who created it and who changed it last.'),
            ],
          );
        },
      );

  Widget _row(BuildContext context, Person p, {required bool you}) {
    final role = roleWords(p.role), change = model.canManage && !you;
    return KitRow(
      leading: PersonCircle(p, dark: you),
      title: you ? '${p.name} (you)' : p.name,
      detail: '${role.name}. ${role.can}',
      trailing: change ? rowArrow : null,
      onTap: change ? () => _open(context, p) : null,
    );
  }
}

class _AddPerson extends StatefulWidget {
  const _AddPerson();
  @override
  State<_AddPerson> createState() => _AddPersonState();
}

class _AddPersonState extends State<_AddPerson> {
  final name = TextEditingController();
  String role = Roles.registrar;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KitSheetBody(
        footer: FilledButton(
            onPressed: name.text.trim().isEmpty ? null : () => Navigator.pop(context, (name: name.text.trim(), role: role)),
            child: const Text('Next: their PIN')),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const KitSheetTitle('Add a person'),
          KitField(
              label: 'Name',
              controller: name,
              hint: 'For example Dr. Ayesha Noor',
              capitals: TextCapitalization.words,
              autofocus: true,
              onChanged: (_) => setState(() {})),
          const SizedBox(height: 16),
          const Text('What can they do?', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.ink3)),
          for (final r in Roles.all)
            AiOption(title: roleWords(r).name, detail: roleWords(r).can, selected: role == r, onTap: () => setState(() => role = r)),
        ]),
      );
}

/// The new person types their own PIN, twice.
class _TheirPin extends StatefulWidget {
  const _TheirPin({required this.name, required this.role, required this.by});
  final String name, role;
  final Person by;
  @override
  State<_TheirPin> createState() => _TheirPinState();
}

class _TheirPinState extends State<_TheirPin> with UsesServices {
  late final model = SetUpModel(app.team, name: widget.name, role: widget.role, by: widget.by, onDone: () {
    if (mounted) Navigator.pop(context, true);
  });

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KitTheme(
        child: Scaffold(
          backgroundColor: C.bg,
          body: SafeArea(
            child: ChoosePin(
              model: model,
              title: 'A 6-digit PIN for ${widget.name}',
              line: 'They choose it themselves and keep it to themselves.',
              onBack: () => Navigator.pop(context),
            ),
          ),
        ),
      );
}
