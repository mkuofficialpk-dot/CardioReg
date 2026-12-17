// The Pages list: every section of the patient's file, how many pages each has, and Read all.
// Design v4 screens 3-7.

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../session/capture_controller.dart';
import 'copy.dart';
import 'kit/capture_theme.dart';
import 'kit/capture_tokens.dart';
import 'section_screen.dart';
import 'privacy_screen.dart';
import 'sheets.dart';
import 'widgets.dart';

class PagesScreen extends StatefulWidget {
  const PagesScreen({super.key, required this.controller, required this.patientLabel});
  final CaptureController controller;
  final String patientLabel;

  @override
  State<PagesScreen> createState() => _PagesScreenState();
}

class _PagesScreenState extends State<PagesScreen> {
  CaptureController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_showMessage);
  }

  @override
  void dispose() {
    c.removeListener(_showMessage);
    super.dispose();
  }

  void _showMessage() {
    final m = c.message;
    if (m == null || !mounted || ModalRoute.of(context)?.isCurrent != true) return;
    c.message = null;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  void _openSection(CaptureSection s) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => SectionScreen(controller: c, section: s)));

  Future<void> _deleteAll() async {
    if (await confirmDeleteAll(context, c.total)) await c.deleteAll();
  }

  @override
  Widget build(BuildContext context) => CaptureTheme(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final total = c.total;
            return Scaffold(
              backgroundColor: C.bg,
              appBar: AppBar(
                backgroundColor: C.bg,
                surfaceTintColor: Colors.transparent,
                titleSpacing: 0,
                title: TitleWithSub(
                    'Pages', '${widget.patientLabel}, ${total == 0 ? 'no pages yet' : Copy.pages(total)}'),
                actions: [
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    icon: const Icon(Icons.more_vert),
                    onSelected: (v) {
                      if (v == 'tips') photoTips(context);
                      if (v == 'privacy') {
                        Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => PrivacyScreen(controller: c)));
                      }
                      if (v == 'delete') _deleteAll();
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'tips',
                        height: 52,
                        child: ListTile(
                            leading: Icon(Icons.help_outline), title: Text('How to photograph pages'), contentPadding: EdgeInsets.zero),
                      ),
                      const PopupMenuItem(
                        value: 'privacy',
                        height: 52,
                        child: ListTile(
                            leading: Icon(Icons.lock_outline), title: Text('Privacy'), contentPadding: EdgeInsets.zero),
                      ),
                      if (total > 0)
                        const PopupMenuItem(
                          value: 'delete',
                          height: 52,
                          child: ListTile(
                            leading: Icon(Icons.delete_outline, color: C.red),
                            title: Text('Delete all pages', style: TextStyle(color: C.red)),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              body: c.loading
                  ? const Center(child: CircularProgressIndicator())
                  : SafeArea(bottom: false, child: _list()),
              bottomNavigationBar: c.loading ? null : _bottom(total),
            );
          },
        ),
      );

  Widget _list() {
    final counts = {for (final s in CaptureSection.values) s: c.pagesIn(s).length};
    final total = c.total;
    final read = c.pages.where((p) => p.state == PageState.read).length;
    final retake = c.retakeCount;
    final summary = total == 0
        ? 'Start with any section'
        : [
            if (retake > 0) '$retake to retake',
            read == 0 ? 'none read yet' : '$read read',
          ].join(', ');
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
      if (c.leftAt != null) ...[
        _LeftNote(at: c.leftAt!, pages: c.unreadCount, days: c.settings.deleteAfterDays),
        const SizedBox(height: 12),
      ],
      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Text(Copy.pages(total), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: C.ink)),
        const SizedBox(width: 10),
        Expanded(child: Text(summary, style: const TextStyle(fontSize: 14, color: C.ink3))),
      ]),
      const SizedBox(height: 12),
      SectionBar(counts: counts),
      const SizedBox(height: 16),
      ClipRRect(
        borderRadius: BorderRadius.circular(CaptureTokens.rCard),
        child: Column(children: [
          for (final s in CaptureSection.values) ...[
            _SectionRow(controller: c, section: s, onTap: () => _openSection(s)),
            if (s != CaptureSection.values.last) const Divider(height: 1, thickness: 1, color: C.divider),
          ],
        ]),
      ),
    ]);
  }

  Widget _bottom(int total) => BottomActions(children: [
        FilledButton(
          onPressed: total == 0 ? null : _readAll,
          child: Text(total == 0 ? 'Add pages to read them' : 'Read all ${Copy.pages(total)}'),
        ),
        if (total > 0) ...[
          const SizedBox(height: 8),
          const Text(Copy.readHint, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.ink3)),
        ],
      ]);

  void _readAll() {
    // Reading is connected in the next phase of the module.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Pages are saved. Reading is added in the next update.')));
  }
}

/// "You left 7 pages here yesterday at 6:40 pm. Unread pages are deleted after 7 days." (screen 5)
class _LeftNote extends StatelessWidget {
  const _LeftNote({required this.at, required this.pages, required this.days});
  final DateTime at;
  final int pages, days;

  static String when(DateTime at, DateTime now) {
    final local = at.toLocal(), today = DateTime(now.year, now.month, now.day);
    final day = DateTime(local.year, local.month, local.day);
    final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final time = '$h:${local.minute.toString().padLeft(2, '0')} ${local.hour < 12 ? 'am' : 'pm'}';
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'today at $time';
    if (diff == 1) return 'yesterday at $time';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return 'on ${local.day} ${months[local.month - 1]} at $time';
  }

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.history, size: 18, color: C.ink3)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'You left ${Copy.pages(pages)} here ${when(at, DateTime.now())}. '
            'Unread pages are deleted after $days days.',
            style: const TextStyle(fontSize: 14, color: C.ink2, height: 1.4),
          ),
        ),
      ]);
}

class _SectionRow extends StatelessWidget {
  const _SectionRow({required this.controller, required this.section, required this.onTap});
  final CaptureController controller;
  final CaptureSection section;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pages = controller.pagesIn(section);
    final dark = section.readFirst;
    final retake = pages.where(CaptureController.needsRetake).length;
    final checking = pages.any((p) => p.quality.isPending);
    final String sub;
    var warn = false;
    if (pages.isEmpty) {
      sub = 'No pages yet';
    } else if (retake > 0) {
      sub = '${Copy.pages(pages.length)}, ${retake == 1 ? 'retake suggested' : '$retake to retake'}';
      warn = true;
    } else if (checking) {
      sub = '${Copy.pages(pages.length)}, checking';
    } else if (dark) {
      sub = '${Copy.pages(pages.length)}, read first, most carefully';
    } else {
      sub = Copy.pages(pages.length);
    }
    final ink = dark ? Colors.white : C.ink;
    final subInk = warn ? (dark ? C.amber : CaptureTokens.warnAction) : (dark ? C.navInk : C.ink3);
    return Material(
      color: dark ? C.nav : C.surface,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            child: Row(children: [
              Container(
                width: 4,
                height: 40,
                decoration: BoxDecoration(
                  color: dark ? C.blue : SectionStyle.of(section).color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(section.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ink)),
                  const SizedBox(height: 2),
                  Text(sub,
                      style: TextStyle(fontSize: 13, color: subInk, fontWeight: warn ? FontWeight.w600 : FontWeight.w400)),
                ]),
              ),
              if (pages.isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: PageThumb(controller: controller, pageId: pages.first.id, width: 120),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, color: dark ? C.navInk : C.ink4),
              ] else
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Icon(Icons.add, color: dark ? Colors.white : C.blue),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
