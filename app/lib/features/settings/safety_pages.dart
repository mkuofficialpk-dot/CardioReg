import 'package:flutter/material.dart';

import '../../domain/domain.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show fmtDate, isoDate, toast;
import '../../widgets/kit.dart';
import 'audit_line.dart';
import 'settings_model.dart';

const _notSaved = 'This could not be saved. Try again.';

class DeletedPage extends StatelessWidget {
  const DeletedPage({super.key, required this.model});
  final SettingsModel model;

  static String _name(CaseRecord r) => r.name.isEmpty ? 'No name' : r.name;

  String _detail(CaseRecord r) {
    final day = DateTime.tryParse(r.updatedAt)?.toLocal();
    final by = r.updatedBy == model.person.name ? 'you' : r.updatedBy;
    return [
      if (r.mrn.isNotEmpty) 'MR ${r.mrn}',
      if (r.procedure.isNotEmpty) r.procedure,
      'deleted${by == null ? '' : ' by $by'}${day == null ? '' : ', ${fmtDate(isoDate(day))}'}',
    ].join(' · ');
  }

  Future<void> _restore(BuildContext context, CaseRecord r) async {
    final ok = await model.restore(r);
    if (context.mounted) toast(context, ok ? '${r.name.isEmpty ? 'The record' : r.name} is back in Patients.' : _notSaved);
  }

  Future<void> _forever(BuildContext context, CaseRecord r) async {
    final yes = await kitConfirm(context,
        title: 'Delete ${r.name.isEmpty ? 'this record' : r.name} forever?',
        text: 'It is removed from this device and can’t be brought back from here. The next automatic backup removes it from the '
            'backup file too. Google Drive may keep older versions of that file for about 30 days.',
        yes: 'Delete forever',
        no: 'Keep it',
        danger: true);
    if (!yes) return;
    final ok = await model.deleteForever(r);
    if (context.mounted) toast(context, ok ? 'Deleted forever.' : _notSaved);
  }

  Future<void> _open(BuildContext context, CaseRecord r) async {
    final forever = await kitSheet<bool>(context, builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          KitSheetTitle(_name(r)),
          Text(_detail(r), style: const TextStyle(fontSize: 15, color: C.ink3, height: 1.45)),
          const SizedBox(height: 18),
          FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('Restore')),
          const SizedBox(height: 10),
          SoftButton(label: 'Delete forever', icon: Icons.delete_forever_outlined, ink: C.red, onPressed: () => Navigator.pop(c, true)),
        ]));
    if (forever == null || !context.mounted) return;
    await (forever ? _forever(context, r) : _restore(context, r));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final list = model.deleted, forever = model.person.canDelete;
          if (list.isEmpty) {
            return const KitPage(title: 'Recently deleted', children: [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 96, horizontal: 24),
                child: Column(spacing: 6, children: [
                  Text('Nothing deleted', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  Text('A deleted record waits here, so it can be restored.',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.ink3, height: 1.45)),
                ]),
              ),
            ]);
          }
          return KitPage(
            title: 'Recently deleted',
            subtitle: '${list.length} ${list.length == 1 ? 'record' : 'records'}',
            children: [
              KitNote(Icons.info_outline, 'A deleted record waits here${forever ? '. Tap one to delete it forever.' : ' and can be restored.'}'),
              const SizedBox(height: 12),
              KitGroup(children: [
                for (final r in list)
                  KitRow(
                    title: _name(r),
                    detail: _detail(r),
                    trailing: SoftButton(label: 'Restore', small: true, onPressed: () => _restore(context, r)),
                    onTap: forever ? () => _open(context, r) : null,
                  ),
              ]),
            ],
          );
        },
      );
}

class SecurityPage extends StatelessWidget {
  const SecurityPage({super.key, required this.model});
  final SettingsModel model;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) => KitPage(title: 'Security and audit log', children: [
          KitGroup(children: [
            KitSwitchRow(
              icon: Icons.fingerprint,
              title: 'Fingerprint for ${model.person.name}',
              detail: model.hasFingerprint ? 'Your PIN keeps working too' : 'Add a fingerprint in Android’s settings first',
              on: model.fingerprint,
              onChanged: model.hasFingerprint ? model.setFingerprint : null,
            ),
            KitSwitchRow(
              icon: Icons.screenshot_outlined,
              title: 'Allow screenshots',
              detail: model.canManage ? 'On while testing. Turn off before real patients' : 'Only the consultant can change this',
              on: model.screenshots,
              onChanged: model.canManage ? model.setScreenshots : null,
            ),
          ]),
          const KitHeading('Always on'),
          const KitGroup(children: [
            KitRow(leading: Icon(Icons.lock_outline, color: C.ink3), title: 'Encrypted records', detail: 'The key never leaves this device'),
            KitRow(leading: Icon(Icons.lock_clock_outlined, color: C.ink3), title: 'Locks by itself', detail: 'After 2 minutes without a touch, or away from the app'),
            KitRow(leading: Icon(Icons.pin_outlined, color: C.ink3), title: 'Wrong PINs', detail: 'Unlocking pauses from the 5th wrong PIN, for up to 1 hour'),
            KitRow(leading: Icon(Icons.cloud_off_outlined, color: C.ink3), title: 'No Android cloud backup', detail: 'Only CardioReg’s own encrypted backup is used'),
          ]),
          const KitHeading('History'),
          KitGroup(children: [
            KitRow(
              leading: const Icon(Icons.history, color: C.ink3),
              title: 'Audit log',
              detail: 'Who did what, and when',
              trailing: rowArrow,
              onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => AuditPage(model: model))),
            ),
          ]),
        ]),
      );
}

class AuditPage extends StatefulWidget {
  const AuditPage({super.key, required this.model});
  final SettingsModel model;
  @override
  State<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<AuditPage> {
  SettingsModel get model => widget.model;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    model.auditKind = AuditKind.all;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => failed = false);
    final ok = await model.loadAudit();
    if (mounted) setState(() => failed = !ok);
  }

  static String _day(DateTime? d) {
    if (d == null) return 'No date';
    final now = DateTime.now(), days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inHours / 24;
    return switch (days.round()) { 0 => 'Today', 1 => 'Yesterday', _ => fmtDate(isoDate(d)) };
  }

  static const _kinds = {
    AuditKind.all: 'Everything',
    AuditKind.changes: 'Changes',
    AuditKind.deleted: 'Deleted',
    AuditKind.exports: 'Exports',
    AuditKind.unlocks: 'Unlocks',
  };

  @override
  Widget build(BuildContext context) => KitTheme(
        child: Scaffold(
          backgroundColor: C.bg,
          body: SafeArea(
            bottom: false,
            child: ListenableBuilder(
              listenable: model,
              builder: (context, _) => LayoutBuilder(builder: (context, box) {
                final side = ((box.maxWidth - 800) / 2).clamp(box.maxWidth < 600 ? 16.0 : 28.0, double.infinity);
                // Lines of one day stand together, newest day first.
                final days = <String, List<AuditLine>>{};
                for (final l in model.auditShown) {
                  (days[_day(l.at)] ??= []).add(l);
                }
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: side - 16),
                    child: KitBar(title: 'Audit log', subtitle: 'Newest first', onBack: () => Navigator.maybePop(context)),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.fromLTRB(side, 4, side, 4),
                    child: Row(spacing: 8, children: [
                      for (final k in _kinds.entries) KitPill(k.value, on: model.auditKind == k.key, onTap: () => model.showAudit(k.key)),
                    ]),
                  ),
                  Expanded(
                    child: failed
                        ? Center(
                            child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
                            const Text('The audit log could not be read.', style: TextStyle(fontSize: 15.5, color: C.ink2)),
                            SoftButton(label: 'Try again', small: true, onPressed: _load),
                          ]))
                        : model.audit == null
                            ? const Center(child: CircularProgressIndicator())
                            : days.isEmpty
                                ? const Center(child: Text('Nothing here yet.', style: TextStyle(fontSize: 15.5, color: C.ink3)))
                                : CustomScrollView(slivers: [
                                    for (final d in days.entries) ...[
                                      SliverPadding(
                                          padding: EdgeInsets.symmetric(horizontal: side), sliver: SliverToBoxAdapter(child: KitHeading(d.key))),
                                      SliverPadding(
                                        padding: EdgeInsets.symmetric(horizontal: side),
                                        sliver: KitSliverGroup(count: d.value.length, row: (_, i) => _AuditRow(d.value[i])),
                                      ),
                                    ],
                                    SliverToBoxAdapter(child: SizedBox(height: listEnd + MediaQuery.paddingOf(context).bottom)),
                                  ]),
                  ),
                ]);
              }),
            ),
          ),
        ),
      );
}

class _AuditRow extends StatelessWidget {
  const _AuditRow(this.line);
  final AuditLine line;
  @override
  Widget build(BuildContext context) => KitRow(
        title: line.person.isEmpty ? 'CardioReg' : line.person,
        detail: line.text,
        trailing: line.at == null
            ? null
            : Text('${line.at!.hour.toString().padLeft(2, '0')}:${line.at!.minute.toString().padLeft(2, '0')}',
                style: const TextStyle(fontSize: 13.5, color: C.ink4, fontFeatures: tabular)),
      );
}
