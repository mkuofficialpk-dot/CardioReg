// Bottom sheets and dialogs of the module (design v4 screens 7, 9, 10, 12, 21b, 30).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import '../model/capture_section.dart';
import '../model/capture_settings.dart';
import '../model/look.dart';
import 'kit/capture_theme.dart';
import 'kit/capture_tokens.dart';

Future<T?> _sheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (c) => CaptureTheme(
        child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: builder(c)),
      ),
    );

const _sheetTitle = TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.ink);
const _body = TextStyle(fontSize: 14, color: C.ink3, height: 1.45);

/// Screen 7.
Future<bool> confirmDeleteAll(BuildContext context, int pages) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => CaptureTheme(
      child: AlertDialog(
        title: Text('Delete all ${pages == 1 ? '1 page' : '$pages pages'}?'),
        content: const SizedBox(
          width: 420,
          child: Text(
              'The photos are removed from this tablet. Values already confirmed stay in the record. '
              'This can\'t be undone.',
              style: _body),
        ),
        actions: [
          TonalButton(label: 'Cancel', onPressed: () => Navigator.pop(c, false)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: C.red),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete pages'),
          ),
        ],
      ),
    ),
  );
  return r == true;
}

/// Screen 9: the default look of a section.
Future<Look?> pickLook(BuildContext context, CaptureSection section, Look current) => _sheet<Look>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Default look for ${section.title}', style: _sheetTitle),
        const SizedBox(height: 16),
        for (final l in Look.values) ...[
          _LookOption(look: l, selected: l == current, onTap: () => Navigator.pop(c, l)),
          const SizedBox(height: 10),
        ],
        const Text('The reader reads the look you choose. The untouched photo is kept only as a backup.', style: _body),
      ]),
    );

class _LookOption extends StatelessWidget {
  const _LookOption({required this.look, required this.selected, required this.onTap});
  final Look look;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: selected ? C.blueSoft : C.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(CaptureTokens.rCard),
          side: BorderSide(color: selected ? C.blue : C.border, width: selected ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(CaptureTokens.rCard),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Icon(
                  switch (look) {
                    Look.original => Icons.image_outlined,
                    Look.enhanced => Icons.auto_fix_high_outlined,
                    Look.blackWhite => Icons.contrast,
                  },
                  color: C.ink2),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(look.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
                  if (look == Look.standard)
                    const Text('Recommended', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.blue)),
                  Text(look.subtitle, style: const TextStyle(fontSize: 13, color: C.ink3)),
                ]),
              ),
              Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  color: selected ? C.blue : C.ink4),
            ]),
          ),
        ),
      );
}

/// Screen 10: tips before the first ICU photo. Returns true to open the camera; [dontShow] is set when ticked.
Future<bool> icuTips(BuildContext context, ValueChanged<bool> dontShow) async {
  var ticked = false;
  final r = await _sheet<bool>(
    context,
    (c) => StatefulBuilder(
      builder: (c, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Photographing an ICU sheet', style: _sheetTitle),
        const SizedBox(height: 12),
        const _Tip(Icons.crop_free, 'Whole grid in the frame', 'All four corners and every hour column, including the last one.'),
        const _Tip(Icons.light_mode_outlined, 'Flat, no shadow', 'Lay it on the bed table. Keep your hand and phone out of the light.'),
        const _Tip(Icons.palette_outlined, 'Keep it in colour', 'Black & white can erase faint pen marks.'),
        const SizedBox(height: 12),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Open camera')),
        const SizedBox(height: 4),
        CheckboxListTile(
          value: ticked,
          onChanged: (v) => set(() => ticked = v ?? false),
          title: const Text('Don\'t show again', style: TextStyle(fontSize: 14, color: C.ink2)),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
        ),
      ]),
    ),
  );
  if (ticked) dontShow(true);
  return r == true;
}

/// "How to photograph pages" from the Pages menu.
Future<void> photoTips(BuildContext context) => _sheet<void>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('How to photograph pages', style: _sheetTitle),
        const SizedBox(height: 12),
        const _Tip(Icons.crop_free, 'Whole page in the frame', 'All four corners, with a little space around the page.'),
        const _Tip(Icons.light_mode_outlined, 'Even light', 'No shadow of your hand or phone; tilt away from lamps to avoid glare.'),
        const _Tip(Icons.back_hand_outlined, 'Hold still', 'Wait for the scanner to focus. A blurry page is caught, and you can retake it.'),
        const _Tip(Icons.folder_outlined, 'Already have the file?', 'Add photos or PDFs instead of photographing a screen.'),
        const SizedBox(height: 12),
        FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
      ]),
    );

class _Tip extends StatelessWidget {
  const _Tip(this.icon, this.title, this.body);
  final IconData icon;
  final String title, body;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: C.ink2, size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
              const SizedBox(height: 2),
              Text(body, style: _body),
            ]),
          ),
        ]),
      );
}

enum ScannerChoice { camera, retry }

/// Screen 12: Google's scanner could not start.
Future<ScannerChoice?> scannerNotReady(BuildContext context, String details) => _sheet<ScannerChoice>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('The scanner isn\'t ready on this phone', style: _sheetTitle),
        const SizedBox(height: 8),
        const Text(
            'Google Play services may still be downloading it. You can use the phone\'s camera now; '
            'pages are still checked here.',
            style: _body),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: () => Navigator.pop(c, ScannerChoice.camera),
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Use the phone camera'),
        ),
        const SizedBox(height: 10),
        TonalButton(label: 'Try again', onPressed: () => Navigator.pop(c, ScannerChoice.retry)),
        const SizedBox(height: 6),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: C.ink3),
          onPressed: () => Clipboard.setData(ClipboardData(text: details)),
          icon: const Icon(Icons.copy_outlined, size: 18),
          label: const Text('Copy details for the developer'),
        ),
      ]),
    );

/// After each phone-camera photo: take another or finish.
Future<bool?> anotherPhoto(BuildContext context, int taken) => _sheet<bool>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(taken == 1 ? '1 page taken' : '$taken pages taken', style: _sheetTitle),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => Navigator.pop(c, true),
          icon: const Icon(Icons.add_a_photo_outlined),
          label: const Text('Take the next page'),
        ),
        const SizedBox(height: 10),
        TonalButton(label: 'Done', onPressed: () => Navigator.pop(c, false)),
      ]),
    );

/// Screens 26 and 30: choose the section to move pages to. The current section is shown, marked "You are here".
/// [title] is "Move page 3 to" or "Move 3 pages to".
Future<CaptureSection?> moveTo(
  BuildContext context, {
  required String title,
  required CaptureSection from,
  required Map<CaptureSection, int> counts,
}) =>
    _sheet<CaptureSection>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: _sheetTitle),
        const SizedBox(height: 12),
        for (final s in CaptureSection.values)
          if (s == from)
            Container(
              margin: const EdgeInsets.only(bottom: 4),
              decoration: BoxDecoration(color: C.muted, borderRadius: BorderRadius.circular(CaptureTokens.rCard)),
              child: ListTile(
                enabled: false,
                minTileHeight: 64,
                leading: _bar(s),
                title: Text(s.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
                subtitle: const Text('The page is here now', style: TextStyle(fontSize: 13, color: C.ink3)),
                trailing: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: C.nav, borderRadius: BorderRadius.circular(20)),
                  child: const Text('You are here',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
              ),
            )
          else
            ListTile(
              minTileHeight: 60,
              leading: _bar(s),
              title: Text(s.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink)),
              subtitle: Text(_already(counts[s] ?? 0), style: const TextStyle(fontSize: 13, color: C.ink3)),
              onTap: () => Navigator.pop(c, s),
            ),
      ]),
    );

Widget _bar(CaptureSection s) => Container(
    width: 4, height: 32, decoration: BoxDecoration(color: SectionStyle.of(s).color, borderRadius: BorderRadius.circular(2)));

String _already(int n) => n == 0 ? 'No pages yet' : (n == 1 ? '1 page' : '$n pages already');

/// Screen 43: how long unread pages are kept.
Future<int?> pickDays(BuildContext context, int current) => _sheet<int>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Delete unread pages after', style: _sheetTitle),
        const SizedBox(height: 8),
        for (final d in CaptureSettings.dayChoices)
          ListTile(
            minTileHeight: 56,
            contentPadding: EdgeInsets.zero,
            title: Text('$d days${d == CaptureSettings.defaults.deleteAfterDays ? ' (recommended)' : ''}',
                style: const TextStyle(fontSize: 16, color: C.ink)),
            trailing: Icon(d == current ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                color: d == current ? C.blue : C.ink4),
            onTap: () => Navigator.pop(c, d),
          ),
      ]),
    );

enum BlurChoice { readAnyway, retake }

/// Screen 21b: shown once when Read is tapped and a page is blurry. [pages] name the pages ("3" in a section,
/// "Lab reports, page 3" from the Pages list).
Future<BlurChoice?> blurryBeforeRead(BuildContext context, List<String> pages) {
  final one = pages.length == 1;
  final numbered = pages.every((p) => int.tryParse(p) != null);
  final list = numbered ? '${one ? 'Page' : 'Pages'} ${pages.join(', ')}' : pages.join('; ');
  return showDialog<BlurChoice>(
    context: context,
    builder: (c) => CaptureTheme(
      child: AlertDialog(
        title: Text(one ? '1 page looks blurry' : '${pages.length} pages look blurry'),
        content: SizedBox(
          width: 420,
          child: Text(
            '$list may not be readable. If you read anyway, values from ${one ? 'it' : 'them'} come back marked to check.',
            style: _body,
          ),
        ),
        actions: [
          TonalButton(label: 'Read anyway', onPressed: () => Navigator.pop(c, BlurChoice.readAnyway)),
          FilledButton(
            onPressed: () => Navigator.pop(c, BlurChoice.retake),
            child: Text(one && numbered ? 'Retake page ${pages.first}' : (one ? 'Retake it' : 'Retake them')),
          ),
        ],
      ),
    ),
  );
}
