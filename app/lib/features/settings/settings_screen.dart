import 'package:flutter/material.dart';

import '../../ai/ai_controller.dart';
import '../../ai/ui/ai_settings_screen.dart';
import '../../app/services.dart';
import '../../app/session.dart';
import '../../data/auto_backup.dart';
import '../../data/icu.dart';
import '../../domain/domain.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show isPhone;
import '../../widgets/floating_dock.dart';
import '../../widgets/kit.dart';
import '../backup/backup_model.dart' show backupAge;
import '../backup/backup_pages.dart';
import 'device_pages.dart';
import 'people_pages.dart';
import 'safety_pages.dart';
import 'settings_model.dart';

enum _Topic { backup, deleted, ai, reader, team, security, icu, display, help, about }

/// The right side changes with a short fade, as it is not a step deeper.
class _TopicPage extends Page<void> {
  const _TopicPage({required super.key, required this.child});
  final Widget child;
  @override
  Route<void> createRoute(BuildContext context) => PageRouteBuilder<void>(
        settings: this,
        transitionDuration: const Duration(milliseconds: 120),
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => child,
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      );
}

/// Phone: a list, and each topic is a page of its own. Tablet: the list stays on the left, the topic is on the right.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.person});
  final Person person;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with UsesServices {
  late final model = SettingsModel(app.patients, app.team, app.audit, widget.person,
      aiNames: () async => [for (final a in (await AiController.open()).ais) a.name]);

  /// The topic on the right side of the tablet.
  _Topic topic = _Topic.backup;
  final _right = GlobalKey<NavigatorState>();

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

  Future<void> _open(_Topic t) async {
    // The AIs have two sides of their own on a tablet, so they always take the whole screen.
    if (t == _Topic.ai) {
      await Navigator.of(context).push(AiSettingsPage.route(widget.person));
      return model.loadAi();
    }
    if (!isPhone(context)) {
      _right.currentState?.popUntil((r) => r.isFirst);
      return setState(() => topic = t);
    }
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _page(t)));
  }

  Widget _page(_Topic t) => switch (t) {
        _Topic.backup => BackupPage(person: widget.person, records: model.loaded ? model.records : null),
        _Topic.deleted => DeletedPage(model: model),
        _Topic.reader || _Topic.ai => const ReaderSetupPage(),
        _Topic.team => TeamPage(model: model),
        _Topic.security => SecurityPage(model: model),
        _Topic.icu => IcuDrugsPage(model: model),
        _Topic.display => const DisplayPage(),
        _Topic.help => const HelpPage(),
        _Topic.about => AboutPage(model: model),
      };

  @override
  Widget build(BuildContext context) => KitTheme(
        child: ListenableBuilder(
          listenable: Listenable.merge([model, AutoBackup.i, DockPrefs.keepOpen]),
          builder: (context, _) {
            if (isPhone(context)) return _list(phone: true);
            return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(width: 372, child: _list(phone: false)),
              Expanded(
                child: NavigatorPopHandler(
                  onPopWithResult: (_) => _right.currentState?.maybePop(),
                  child: Navigator(
                    key: _right,
                    pages: [_TopicPage(key: ValueKey(topic), child: _page(topic))],
                    onDidRemovePage: (_) {},
                  ),
                ),
              ),
            ]);
          },
        ),
      );

  Widget _list({required bool phone}) {
    final lock = SoftButton(label: 'Lock now', small: true, onPressed: Session.i.lock);
    return ListView(
      key: const PageStorageKey('settings'),
      padding: EdgeInsets.fromLTRB(phone ? 16 : 24, phone ? 12 : 16, phone ? 16 : 12, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 0, 4),
          child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 4, children: [
            Semantics(
                header: true, child: const Text('Settings', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: -.8, height: 1.25))),
            if (!phone) lock,
          ]),
        ),
        if (phone) ...[
          const SizedBox(height: 8),
          KitGroup(children: [
            KitRow(
              leading: PersonCircle(widget.person, dark: true),
              title: widget.person.name,
              detail: roleWords(widget.person.role).name,
              trailing: lock,
            ),
          ]),
        ],
        if (model.failed)
          KitCaution(
              title: 'Some settings could not be read',
              text: 'Your records are not affected.',
              action: FilledButton(onPressed: model.load, child: const Text('Try again'))),
        for (final (title, topics) in [
          ('Your data', [_Topic.backup, _Topic.deleted]),
          ('Reading pages', [_Topic.ai, _Topic.reader]),
          ('People and safety', [_Topic.team, _Topic.security]),
          // The bottom bar is there only on a phone.
          ('This device', [_Topic.icu, if (phone) _Topic.display, _Topic.help, _Topic.about]),
        ]) ...[
          KitHeading(title),
          KitGroup(children: [
            for (final t in topics) _row(t, selected: !phone && t == topic),
          ]),
        ],
      ],
    );
  }

  Widget _row(_Topic t, {required bool selected}) {
    final auto = AutoBackup.i;
    final (icon, title, detail) = switch (t) {
      _Topic.backup => (
          Icons.cloud_done_outlined,
          'Backup and restore',
          !auto.on
              ? 'Off'
              : auto.error != null
                  ? 'Could not save'
                  : auto.last == null
                      ? 'On'
                      : 'On · saved ${backupAge(auto.last!)}'
        ),
      _Topic.deleted => (
          Icons.restore_from_trash_outlined,
          'Recently deleted',
          !model.loaded ? '' : model.deleted.isEmpty ? 'Nothing deleted' : '${model.deleted.length} ${model.deleted.length == 1 ? 'record' : 'records'}'
        ),
      _Topic.ai => (
          Icons.auto_awesome_outlined,
          'AI for reading',
          switch (model.aiNames) { null => 'Keys and models', [] => 'None added yet', final names => names.join(', ') }
        ),
      _Topic.reader => (Icons.content_paste_go_outlined, 'Claude Reader setup', 'Copy the instructions once'),
      _Topic.team => (Icons.groups_outlined, 'Team', !model.loaded ? '' : '${model.team.length} ${model.team.length == 1 ? 'person' : 'people'}'),
      _Topic.security => (Icons.shield_outlined, 'Security and audit log', 'Locks after 2 minutes'),
      _Topic.icu => (Icons.vaccines_outlined, 'ICU drugs', '${icuDrugs.length} standard strengths'),
      _Topic.display => (Icons.tune, 'Display', DockPrefs.keepOpen.value ? 'Bottom bar stays open' : 'Bottom bar shrinks'),
      _Topic.help => (Icons.help_outline, 'Help', 'Short steps for every feature'),
      _Topic.about => (Icons.info_outline, 'Storage and about', 'Version $appVersion'),
    };
    final trouble = t == _Topic.backup && (!auto.on || auto.error != null);
    return KitRow(
      leading: Icon(trouble ? Icons.cloud_off_outlined : icon, color: selected ? C.tonalInk : C.ink3),
      title: title,
      detail: trouble ? null : detail,
      detailWidget: trouble ? KitStatus(detail, color: C.amberInk) : null,
      trailing: rowArrow,
      selected: selected,
      onTap: () => _open(t),
    );
  }
}
