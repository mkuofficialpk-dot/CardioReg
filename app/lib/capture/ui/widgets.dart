// Building blocks shared by the module's screens (design version 4).

import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../model/quality.dart';
import '../model/writing.dart';
import '../session/capture_controller.dart';
import 'kit/capture_theme.dart';
import 'kit/capture_tokens.dart';

/// The bar at the top of a screen: the way back, the title with a smaller line under it, and a menu.
class CaptureBar extends StatelessWidget implements PreferredSizeWidget {
  const CaptureBar({super.key, required this.title, this.sub, this.leading, this.actions});
  final String title;
  final String? sub;
  final Widget? leading;
  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) => AppBar(
        toolbarHeight: 64,
        backgroundColor: C.bg,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 4,
        leading: leading,
        actions: actions == null ? null : [...actions!, const SizedBox(width: 4)],
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: C.ink, letterSpacing: -.2, height: 1.25)),
          if (sub != null)
            Text(sub!,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: C.ink4, height: 1.35),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
        ]),
      );
}

/// The coloured bar showing how the pages are spread over the sections.
class SectionBar extends StatelessWidget {
  const SectionBar({super.key, required this.counts});
  final Map<CaptureSection, int> counts;

  @override
  Widget build(BuildContext context) {
    final filled = [for (final s in CaptureSection.values) if ((counts[s] ?? 0) > 0) s];
    Widget bar(Color c) => DecoratedBox(
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)), child: const SizedBox(height: 8, width: double.infinity));
    return filled.isEmpty
        ? bar(C.track)
        : Row(spacing: 4, children: [for (final s in filled) Expanded(flex: counts[s]!, child: bar(sectionColor(s)))]);
  }
}

/// The thin tab at the left of a section's row.
class SectionTab extends StatelessWidget {
  const SectionTab(this.color, {super.key, this.height = 44});
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) =>
      Container(width: 4.5, height: height, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)));
}

/// A line of quiet information at the top of a list: an icon and words, no box.
class QuietNote extends StatelessWidget {
  const QuietNote(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 19, color: C.ink3)),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14, color: C.ink2, height: 1.4))),
        ]),
      );
}

/// A page picture from the vault, decoded small (thumbnails stay in memory only).
class PageThumb extends StatefulWidget {
  const PageThumb({super.key, required this.controller, required this.pageId, this.width = 360, this.fit = BoxFit.cover});
  final CaptureController controller;
  final String pageId;
  final int width;
  final BoxFit fit;

  @override
  State<PageThumb> createState() => _PageThumbState();
}

class _PageThumbState extends State<PageThumb> {
  Future<Uint8List?>? _bytes;
  int _version = -1;

  void _load() {
    final v = widget.controller.lookVersion(widget.pageId);
    if (v != _version || _bytes == null) {
      _version = v;
      _bytes = widget.controller.lookBytes(widget.pageId);
    }
  }

  @override
  Widget build(BuildContext context) {
    _load();
    return FutureBuilder<Uint8List?>(
      future: _bytes,
      builder: (context, snap) {
        final b = snap.data;
        if (b == null) return const ColoredBox(color: C.muted);
        return Image.memory(b,
            key: ValueKey('${widget.pageId}-$_version'),
            cacheWidth: widget.width,
            fit: widget.fit,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => const ColoredBox(color: C.muted));
      },
    );
  }
}

/// Dot and one word under a page: Checking, Sharp, Blurry, New, Read …
class PageStatus extends StatelessWidget {
  const PageStatus(this.page, {super.key, this.read = false, this.isNew = false});
  final CapturePage page;

  /// The page has been read, or was added after its section was read.
  final bool read, isNew;

  @override
  Widget build(BuildContext context) {
    final q = page.quality;
    final (Color color, String word) = q.isPending
        ? (C.ink4, 'Checking')
        : q.issues.isNotEmpty
            ? (CaptureTokens.toCheck, QualityIssue.values.firstWhere(q.issues.contains).word)
            : isNew
                ? (C.blue, 'New')
                : (CaptureTokens.confirmed, read ? 'Read' : 'Sharp');
    return DotWord(word, color);
  }
}

/// The small pen on a handwritten page. Printed pages have no mark.
class HandwrittenMark extends StatelessWidget {
  const HandwrittenMark({super.key});

  @override
  Widget build(BuildContext context) =>
      const Icon(Icons.edit_outlined, size: 16, color: C.ink3, semanticLabel: 'Handwritten');
}

/// How a grid of pages is laid out: page-shaped cells (3 : 4) with a line under each.
SliverGridDelegate pageGrid(double width, {required int columns, double line = 34, double gap = 14}) => SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisSpacing: gap,
      crossAxisSpacing: gap,
      mainAxisExtent: (width - gap * (columns - 1)) / columns * 4 / 3 + line,
    );

/// A page lying on the ground: white, a hairline and a soft shadow; a thick outline when it is selected or has a problem.
class PageSheet extends StatelessWidget {
  const PageSheet({
    super.key,
    required this.controller,
    required this.page,
    this.selected,
    this.onTap,
    this.onLongPress,
    this.width = 360,
  });
  final CaptureController controller;
  final CapturePage page;

  /// Null when not choosing pages.
  final bool? selected;
  final VoidCallback? onTap, onLongPress;
  final int width;

  @override
  Widget build(BuildContext context) {
    final warn = !page.quality.isPending && page.quality.issues.isNotEmpty;
    final radius = BorderRadius.circular(CaptureTokens.rPage);
    final (Color line, double thick) = selected == true
        ? (C.blue, 3)
        : warn
            ? (CaptureTokens.warnOutline, 2.5)
            : (const Color(0x14101828), 1);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: radius,
        boxShadow: const [BoxShadow(color: Color(0x14101828), offset: Offset(0, 4), blurRadius: 10)],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          onLongPress: onLongPress,
          child: Stack(fit: StackFit.expand, children: [
            ClipRRect(borderRadius: radius, child: PageThumb(controller: controller, pageId: page.id, width: width)),
            // Outside the picture, so the outline never covers what is written at the edge.
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: line, width: thick, strokeAlign: BorderSide.strokeAlignOutside),
                ),
              ),
            ),
            if (selected != null) Positioned(top: 8, right: 8, child: SelectMark(selected!)),
          ]),
        ),
      ),
    );
  }
}

/// The circle in a page's corner while choosing pages.
class SelectMark extends StatelessWidget {
  const SelectMark(this.on, {super.key});
  final bool on;

  @override
  Widget build(BuildContext context) => Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? C.blue : const Color(0xF2FFFFFF),
          border: on ? null : Border.all(color: C.ink4, width: 2),
        ),
        child: on ? const Icon(Icons.check, size: 18, color: Colors.white) : null,
      );
}

/// One page in a section grid: the page, and under it its number, its status and the handle to drag it.
class PageCard extends StatelessWidget {
  const PageCard({
    super.key,
    required this.controller,
    required this.page,
    required this.number,
    this.selected,
    this.onTap,
    this.onLongPress,
    this.handle,
  });

  final CaptureController controller;
  final CapturePage page;
  final int number;

  /// Null when not in selection mode.
  final bool? selected;
  final VoidCallback? onTap, onLongPress;

  /// The drag handle (already wrapped in a Draggable by the grid), or null.
  final Widget? handle;

  @override
  Widget build(BuildContext context) {
    final read = controller.isRead(page);
    return Semantics(
      label: 'Page $number',
      selected: selected == true,
      button: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: PageSheet(controller: controller, page: page, selected: selected, onTap: onTap, onLongPress: onLongPress)),
        SizedBox(
          height: 34,
          child: Row(children: [
            const SizedBox(width: 3),
            Text('$number', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: C.ink2)),
            if (controller.writingOf(page) == Writing.handwritten) ...const [SizedBox(width: 6), HandwrittenMark()],
            const SizedBox(width: 6),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: PageStatus(page, read: read, isNew: !read && controller.resultOf(page.section) != null),
              ),
            ),
            handle ?? const SizedBox(width: 3),
          ]),
        ),
      ]),
    );
  }
}

/// Amber notice with one main action and one quiet choice ("Retake page 3" / "Keep it").
class IssueBanner extends StatelessWidget {
  const IssueBanner({
    super.key,
    required this.title,
    required this.body,
    required this.action,
    required this.onAction,
    required this.keep,
    required this.onKeep,
  });

  final String title, body, action, keep;
  final VoidCallback onAction, onKeep;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: CaptureTokens.noticeFill,
          borderRadius: BorderRadius.circular(CaptureTokens.rBox),
          border: Border.all(color: CaptureTokens.noticeBorder),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(text: '$title ', style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: body),
            ]),
            style: const TextStyle(fontSize: 14, color: CaptureTokens.noticeInk, height: 1.45),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: CaptureTokens.toCheck, minimumSize: const Size(0, 50)),
                onPressed: onAction,
                child: Text(action, textAlign: TextAlign.center),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: const Color(0xFF93370D)),
              onPressed: onKeep,
              child: Text(keep),
            ),
          ]),
        ]),
      );
}

/// Camera, Photos and Files. [large] puts Camera on its own line as the main action (empty section).
class SourceButtons extends StatelessWidget {
  const SourceButtons({super.key, required this.onCamera, required this.onPhotos, required this.onFiles, this.large = false});
  final VoidCallback? onCamera, onPhotos, onFiles;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final photos = Expanded(child: SoftButton(slim: true, label: 'Photos', icon: Icons.photo_library_outlined, onPressed: onPhotos));
    final files = Expanded(child: SoftButton(slim: true, label: 'Files', icon: Icons.folder_outlined, onPressed: onFiles));
    if (large) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [
        FilledButton.icon(onPressed: onCamera, icon: const Icon(Icons.photo_camera_outlined, size: 20), label: const Text('Camera')),
        Row(spacing: 10, children: [photos, files]),
      ]);
    }
    return Row(spacing: 8, children: [
      Expanded(child: SoftButton(slim: true, label: 'Camera', icon: Icons.photo_camera_outlined, onPressed: onCamera)),
      photos,
      files,
    ]);
  }
}

/// The side margin of a screen's content: wider when there is room, as on the tablet.
double sideOf(double width) => width >= BottomActions.wideFrom ? 32 : 16;
