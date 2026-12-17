// The module's privacy settings: how long unread pages are kept, the reminder, keeping photos.
// Design v4 screen 43. (Which AI reads the pages is set in CardioReg's own Settings, designed later.)

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../session/capture_controller.dart';
import 'kit/capture_theme.dart';
import 'kit/capture_tokens.dart';
import 'sheets.dart';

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
              appBar: AppBar(
                backgroundColor: C.bg,
                surfaceTintColor: Colors.transparent,
                titleSpacing: 0,
                title: const Text('Privacy', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.ink)),
              ),
              body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(CaptureTokens.rCard),
                  child: Material(
                    color: C.surface,
                    child: Column(children: [
                      ListTile(
                        minTileHeight: 72,
                        title: const Text('Delete unread pages after', style: _title),
                        subtitle: const Text('Pages never read are removed automatically', style: _sub),
                        trailing: Text('${s.deleteAfterDays} days',
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.blue)),
                        onTap: () async {
                          final d = await pickDays(context, s.deleteAfterDays);
                          if (d != null) await controller.saveSettings(controller.settings.copyWith(deleteAfterDays: d));
                        },
                      ),
                      const Divider(height: 1, thickness: 1, color: C.divider),
                      SwitchListTile(
                        title: const Text('Remind me a day before', style: _title),
                        subtitle: const Text('A note in the record before unread pages are deleted', style: _sub),
                        value: s.remindDayBefore,
                        onChanged: (v) => controller.saveSettings(controller.settings.copyWith(remindDayBefore: v)),
                      ),
                      const Divider(height: 1, thickness: 1, color: C.divider),
                      SwitchListTile(
                        title: const Text('Keep photos after confirming', style: _title),
                        subtitle: const Text('Off: photos are deleted once their values are added to the record', style: _sub),
                        value: s.keepPhotosAfterConfirming,
                        onChanged: (v) =>
                            controller.saveSettings(controller.settings.copyWith(keepPhotosAfterConfirming: v)),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Photos are always stored encrypted on this tablet and never appear in the gallery.',
                  style: TextStyle(fontSize: 13, color: C.ink3, height: 1.45),
                ),
              ]),
            );
          },
        ),
      );
}

const _title = TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink);
const _sub = TextStyle(fontSize: 13, color: C.ink3, height: 1.35);
