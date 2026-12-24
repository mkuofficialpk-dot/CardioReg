// The module's privacy settings: how long unread pages are kept, the reminder, keeping photos.
// Design v4 screen 43. (Which AI reads the pages is set in CardioReg's own Settings, designed later.)

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../session/capture_controller.dart';
import 'kit/capture_theme.dart';
import 'sheets.dart';
import 'widgets.dart';

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key, required this.controller});
  final CaptureController controller;

  @override
  Widget build(BuildContext context) => CaptureTheme(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final s = controller.settings;
            return Scaffold(
              backgroundColor: C.bg,
              appBar: const CaptureBar(title: 'Privacy'),
              body: LayoutBuilder(builder: (context, box) {
                // A readable width in the middle on tablets.
                final side = ((box.maxWidth - 780) / 2).clamp(16.0, double.infinity);
                return ListView(padding: EdgeInsets.fromLTRB(side, 6, side, 24), children: [
                  KitGroup(children: [
                    KitRow(
                      title: 'Delete unread pages after',
                      detail: 'Pages never read are removed automatically',
                      value: '${s.deleteAfterDays} days',
                      onTap: () async {
                        final d = await pickDays(context, s.deleteAfterDays);
                        if (d != null) await controller.saveSettings(controller.settings.copyWith(deleteAfterDays: d));
                      },
                    ),
                    _switch(
                      'Show me the covers first',
                      s.checkCovers
                          ? 'You see what is covered on every page before it is sent to an AI'
                          : 'You only see the pages where the tablet didn’t find the name',
                      s.checkCovers,
                      (v) => controller.saveSettings(controller.settings.copyWith(checkCovers: v)),
                    ),
                    _switch(
                      'Remind me a day before',
                      'A note in the record before unread pages are deleted',
                      s.remindDayBefore,
                      (v) => controller.saveSettings(controller.settings.copyWith(remindDayBefore: v)),
                    ),
                    _switch(
                      'Keep photos after confirming',
                      'Off: photos are deleted once their values are added to the record',
                      s.keepPhotosAfterConfirming,
                      (v) => controller.saveSettings(controller.settings.copyWith(keepPhotosAfterConfirming: v)),
                    ),
                  ]),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(2, 14, 2, 0),
                    child: Text(
                      'Photos are always stored encrypted on this tablet and never appear in the gallery.',
                      style: TextStyle(fontSize: 13.5, color: C.ink4, height: 1.45),
                    ),
                  ),
                ]);
              }),
            );
          },
        ),
      );

  static Widget _switch(String title, String detail, bool value, ValueChanged<bool> onChanged) => MergeSemantics(
        child: KitRow(
          title: title,
          detail: detail,
          onTap: () => onChanged(!value),
          trailing: Switch(value: value, onChanged: onChanged),
        ),
      );
}
