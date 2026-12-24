// Bottom sheets and dialogs of the module (design v4 screens 7, 9, 10, 12, 21b, 30).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import '../model/capture_section.dart';
import '../model/capture_settings.dart';
import '../model/look.dart';
import 'copy.dart';
import 'kit/capture_theme.dart';
import 'kit/capture_tokens.dart';
import 'widgets.dart';

const _body = TextStyle(fontSize: 14.5, color: C.ink3, height: 1.45);

/// A question with two answers. Null when closed without an answer.
Future<bool?> ask(BuildContext context,
        {required String title, required String text, required String no, required String yes, bool danger = false}) =>
    showDialog<bool>(
      context: context,
      builder: (c) => CaptureTheme(
        child: Builder(
          builder: (c) => AlertDialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
            contentPadding: const EdgeInsets.fromLTRB(22, 8, 22, 18),
            actionsPadding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
            title: Text(title),
            content: SizedBox(width: 420, child: Text(text, style: _body)),
            actions: [
              SoftButton(small: true, label: no, onPressed: () => Navigator.pop(c, false)),
              FilledButton(
                style: FilledButton.styleFrom(
                    minimumSize: const Size(64, 48), padding: const EdgeInsets.symmetric(horizontal: 20), backgroundColor: danger ? C.red : null),
                onPressed: () => Navigator.pop(c, true),
                child: Text(yes),
              ),
            ],
          ),
        ),
      ),
    );

/// Screen 7.
Future<bool> confirmDeleteAll(BuildContext context, int pages) async =>
    await ask(
      context,
      title: 'Delete all ${pages == 1 ? '1 page' : '$pages pages'}?',
      text: 'The photos are removed from this tablet. Values already confirmed stay in the record. This can\'t be undone.',
      no: 'Cancel',
      yes: 'Delete pages',
      danger: true,
    ) ??
    false;

/// Screen 9: the default look of a section.
Future<Look?> pickLook(BuildContext context, CaptureSection section, Look current) => kitSheet<Look>(
      context,
      builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KitSheetTitle('Default look for ${section.title}'),
        for (final l in Look.values) ...[
          _LookOption(look: l, selected: l == current, onTap: () => Navigator.pop(c, l)),
          const SizedBox(height: 10),
        ],
        const Text(Copy.lookFooter, style: TextStyle(fontSize: 13, color: C.ink4, height: 1.45)),
      ]),
    );

class _LookOption extends StatelessWidget {
  const _LookOption({required this.look, required this.selected, required this.onTap});
  final Look look;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        child: Material(
          color: selected ? C.blueSoft : C.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: selected ? C.blue : C.border, width: selected ? 2 : 1),
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                SizedBox(width: 48, height: 64, child: CustomPaint(painter: _LookPage(look))),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(look.title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: C.ink)),
                      if (look == Look.standard)
                        const Text('Recommended', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: C.blue)),
                    ]),
                    const SizedBox(height: 2),
                    Text(look.subtitle, style: const TextStyle(fontSize: 13.5, color: C.ink3, height: 1.35)),
                  ]),
                ),
                const SizedBox(width: 8),
                Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: selected ? C.blue : C.ink4),
              ]),
            ),
          ),
        ),
      );
}

/// A small drawn page as each look would show it.
class _LookPage extends CustomPainter {
  const _LookPage(this.look);
  final Look look;

  @override
  void paint(Canvas canvas, Size size) {
    final (Color paper, Color print, Color pen) = switch (look) {
      Look.original => (const Color(0xFFDEDACF), const Color(0xFF6B6A63), const Color(0xFF6E7796)),
      Look.enhanced => (Colors.white, const Color(0xFF5B6478), const Color(0xFF3F56B5)),
      Look.blackWhite => (Colors.white, Colors.black, const Color(0xFF8A8A8A)),
    };
    final box = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(5));
    canvas
      ..drawRRect(box, Paint()..color = paper)
      ..drawRRect(
          box,
          Paint()
            ..color = C.borderStrong
            ..style = PaintingStyle.stroke);
    void bar(double x, double y, double w, double h, Color c) => canvas.drawRect(Rect.fromLTWH(x, y, w, h), Paint()..color = c);
    bar(6, 6, 18, 3, print);
    for (var i = 0; i < 9; i++) {
      final y = 15.0 + i * 5;
      bar(6, y, i.isEven ? 16 : 12, 1.8, print);
      bar(29, y, 6.0 + (i * 5) % 8, 1.8, pen);
    }
  }

  @override
  bool shouldRepaint(_LookPage old) => old.look != look;
}

/// Screen 10: tips before the first ICU photo. Returns true to open the camera; [dontShow] is set when ticked.
Future<bool> icuTips(BuildContext context, ValueChanged<bool> dontShow) async {
  var ticked = false;
  final r = await kitSheet<bool>(
    context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const KitSheetTitle('Photographing an ICU sheet'),
        const _Tip(Icons.crop_free, 'Whole grid in the frame', 'All four corners and every hour column, including the last one.'),
        const _Tip(Icons.light_mode_outlined, 'Flat, no shadow', 'Lay it on the bed table. Keep your hand and phone out of the light.'),
        const _Tip(Icons.palette_outlined, 'Keep it in colour', 'Black & white can erase faint pen marks.'),
        const SizedBox(height: 12),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Open camera')),
        const SizedBox(height: 4),
        Center(
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: () => set(() => ticked = !ticked),
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: MergeSemantics(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Checkbox(value: ticked, onChanged: (v) => set(() => ticked = v ?? false)),
                  const Text('Don\'t show again', style: TextStyle(fontSize: 14.5, color: C.ink3)),
                ]),
              ),
            ),
          ),
        ),
      ]),
    ),
  );
  if (ticked) dontShow(true);
  return r == true;
}

/// "How to photograph pages" from the Pages menu.
Future<void> photoTips(BuildContext context) => kitSheet<void>(
      context,
      builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const KitSheetTitle('How to photograph pages'),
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
              Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: C.ink)),
              const SizedBox(height: 2),
              Text(body, style: _body),
            ]),
          ),
        ]),
      );
}

enum ScannerChoice { camera, retry }

/// Screen 12: Google's scanner could not start.
Future<ScannerChoice?> scannerNotReady(BuildContext context, String details) => kitSheet<ScannerChoice>(
      context,
      builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const KitSheetTitle('The scanner isn\'t ready on this phone'),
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
        SoftButton(label: 'Try again', onPressed: () => Navigator.pop(c, ScannerChoice.retry)),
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
Future<bool?> anotherPhoto(BuildContext context, int taken) => kitSheet<bool>(
      context,
      builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KitSheetTitle(taken == 1 ? '1 page taken' : '$taken pages taken'),
        FilledButton.icon(
          onPressed: () => Navigator.pop(c, true),
          icon: const Icon(Icons.add_a_photo_outlined),
          label: const Text('Take the next page'),
        ),
        const SizedBox(height: 10),
        SoftButton(label: 'Done', onPressed: () => Navigator.pop(c, false)),
      ]),
    );

/// Screens 26 and 30: choose the section to move pages to. The current section is shown, marked "You are here".
/// [title] is "Move page 3 to" or "Move 3 pages to". [counts] adds how many pages each section already has.
Future<CaptureSection?> moveTo(
  BuildContext context, {
  required String title,
  required CaptureSection from,
  Map<CaptureSection, int>? counts,
}) =>
    kitSheet<CaptureSection>(
      context,
      builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KitSheetTitle(title),
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Column(children: [
            for (final s in CaptureSection.values) ...[
              if (s != CaptureSection.values.first) const Divider(height: 1, thickness: 1, color: C.divider),
              _MoveRow(
                section: s,
                here: s == from,
                detail: s == from ? 'The page is here now' : (counts == null ? null : _already(counts[s] ?? 0)),
                onTap: () => Navigator.pop(c, s),
              ),
            ],
          ]),
        ),
      ]),
    );

class _MoveRow extends StatelessWidget {
  const _MoveRow({required this.section, required this.here, required this.detail, required this.onTap});
  final CaptureSection section;
  final bool here;
  final String? detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: here ? C.muted : C.surface,
        child: InkWell(
          onTap: here ? null : onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(children: [
                SectionTab(sectionColor(section), height: detail == null ? 26 : 40),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(section.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: here ? C.ink3 : C.ink)),
                    if (detail != null) Text(detail!, style: const TextStyle(fontSize: 13.5, color: C.ink4, height: 1.4)),
                  ]),
                ),
                if (here)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: const ShapeDecoration(color: C.ink, shape: StadiumBorder()),
                    child: const Text('You are here', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white)),
                  ),
              ]),
            ),
          ),
        ),
      );
}

String _already(int n) => n == 0 ? 'No pages yet' : (n == 1 ? '1 page' : '$n pages already');

/// Screen 43: how long unread pages are kept.
Future<int?> pickDays(BuildContext context, int current) => kitSheet<int>(
      context,
      builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const KitSheetTitle('Delete unread pages after'),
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
Future<BlurChoice?> blurryBeforeRead(BuildContext context, List<String> pages) async {
  final one = pages.length == 1;
  final numbered = pages.every((p) => int.tryParse(p) != null);
  final list = numbered ? '${one ? 'Page' : 'Pages'} ${pages.join(', ')}' : pages.join('; ');
  final retake = await ask(
    context,
    title: one ? '1 page looks blurry' : '${pages.length} pages look blurry',
    text: '$list may not be readable. If you read ${one ? 'it' : 'them'} anyway, ${one ? 'its' : 'their'} values come back marked to check.',
    no: 'Read anyway',
    yes: one && numbered ? 'Retake page ${pages.first}' : (one ? 'Retake it' : 'Retake them'),
  );
  return switch (retake) { null => null, true => BlurChoice.retake, false => BlurChoice.readAnyway };
}
