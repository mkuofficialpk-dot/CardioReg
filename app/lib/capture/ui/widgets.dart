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

/// App bar title with a smaller line under it ("Pages" / "Arif Rehman, 7 pages").
class TitleWithSub extends StatelessWidget {
  const TitleWithSub(this.title, this.sub, {super.key});
  final String title;
  final String? sub;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.ink)),
        if (sub != null)
          Text(sub!, style: const TextStyle(fontSize: 13, color: C.ink3), maxLines: 1, overflow: TextOverflow.ellipsis),
      ]);
}

/// The coloured bar showing how the pages are spread over the sections.
class SectionBar extends StatelessWidget {
  const SectionBar({super.key, required this.counts});
  final Map<CaptureSection, int> counts;

  @override
  Widget build(BuildContext context) {
    final filled = [for (final s in CaptureSection.values) if ((counts[s] ?? 0) > 0) s];
    return SizedBox(
      height: 6,
      child: filled.isEmpty
          ? Container(decoration: BoxDecoration(color: C.track, borderRadius: BorderRadius.circular(3)))
          : Row(children: [
              for (var i = 0; i < filled.length; i++) ...[
                if (i > 0) const SizedBox(width: 3),
                Expanded(
                  flex: counts[filled[i]]!,
                  child: Container(
                    decoration: BoxDecoration(
                        color: SectionStyle.of(filled[i]).color, borderRadius: BorderRadius.circular(3)),
                  ),
                ),
              ],
            ]),
    );
  }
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

/// Dot and one word under a page: Checking, Sharp, Blurry, Repeat …
class PageStatus extends StatelessWidget {
  const PageStatus(this.page, {super.key, this.read = false});
  final CapturePage page;

  /// The page has been read.
  final bool read;

  @override
  Widget build(BuildContext context) {
    final q = page.quality;
    final (Color dot, Color ink, String word) = q.isPending
        ? (C.ink4, C.ink3, 'Checking')
        : q.issues.isEmpty
            ? (C.green, C.greenInk, read ? 'Read' : 'Sharp')
            : (CaptureTokens.warnAction, CaptureTokens.warnAction, _mainIssue(q).word);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
      const SizedBox(width: 5),
      Text(word, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ink)),
    ]);
  }

  static QualityIssue _mainIssue(QualityReport q) {
    for (final i in QualityIssue.values) {
      if (q.issues.contains(i)) return i;
    }
    return q.issues.first;
  }
}

/// The small pen on a handwritten page. Printed pages have no mark.
class HandwrittenMark extends StatelessWidget {
  const HandwrittenMark({super.key});

  @override
  Widget build(BuildContext context) =>
      const Icon(Icons.edit_outlined, size: 16, color: C.ink3, semanticLabel: 'Handwritten');
}

/// One page in a section grid.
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
    final warn = !page.quality.isPending && page.quality.issues.isNotEmpty;
    final isSelected = selected == true;
    final border = isSelected
        ? const BorderSide(color: C.blue, width: 2)
        : warn
            ? const BorderSide(color: CaptureTokens.toCheckBorder, width: 2)
            : const BorderSide(color: C.border);
    return Semantics(
      label: 'Page $number',
      selected: isSelected,
      button: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Material(
            color: C.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CaptureTokens.rCard), side: border),
            child: InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              child: Stack(fit: StackFit.expand, children: [
                Padding(padding: const EdgeInsets.all(6), child: PageThumb(controller: controller, pageId: page.id)),
                if (selected != null)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Icon(isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                        color: isSelected ? C.blue : C.ink4, size: 26),
                  ),
              ]),
            ),
          ),
        ),
        SizedBox(
          height: 36,
          child: Row(children: [
            const SizedBox(width: 4),
            Text('$number', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink2)),
            if (controller.writingOf(page) == Writing.handwritten) ...const [SizedBox(width: 6), HandwrittenMark()],
            const Spacer(),
            PageStatus(page, read: controller.isRead(page)),
            if (handle != null) handle! else const SizedBox(width: 8),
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
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
        decoration: BoxDecoration(
          color: CaptureTokens.toCheckFill,
          borderRadius: BorderRadius.circular(CaptureTokens.rCard),
          border: Border.all(color: C.amberChip),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(text: '$title ', style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: body),
            ]),
            style: const TextStyle(fontSize: 14, color: CaptureTokens.toCheckInk, height: 1.4),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: CaptureTokens.warnAction, minimumSize: const Size(0, 48)),
                onPressed: onAction,
                child: Text(action),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: CaptureTokens.warnAction),
              onPressed: onKeep,
              child: Text(keep),
            ),
          ]),
        ]),
      );
}

/// Camera, Photos and Files. [large] puts Camera on its own line (empty section).
class SourceButtons extends StatelessWidget {
  const SourceButtons({super.key, required this.onCamera, required this.onPhotos, required this.onFiles, this.large = false});
  final VoidCallback? onCamera, onPhotos, onFiles;
  final bool large;

  @override
  Widget build(BuildContext context) {
    if (large) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FilledButton.icon(onPressed: onCamera, icon: const Icon(Icons.photo_camera_outlined), label: const Text('Camera')),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TonalButton(label: 'Photos', icon: Icons.photo_library_outlined, onPressed: onPhotos)),
          const SizedBox(width: 10),
          Expanded(child: TonalButton(label: 'Files', icon: Icons.folder_outlined, onPressed: onFiles)),
        ]),
      ]);
    }
    return Row(children: [
      Expanded(child: TonalButton(label: 'Camera', icon: Icons.photo_camera_outlined, onPressed: onCamera)),
      const SizedBox(width: 8),
      Expanded(child: TonalButton(label: 'Photos', icon: Icons.photo_library_outlined, onPressed: onPhotos)),
      const SizedBox(width: 8),
      Expanded(child: TonalButton(label: 'Files', icon: Icons.folder_outlined, onPressed: onFiles)),
    ]);
  }
}

/// The bottom area of a screen: actions on a surface with a top border, above the system bar.
class BottomActions extends StatelessWidget {
  const BottomActions({super.key, required this.children});
  final List<Widget> children;

  /// From this width the buttons move to the right, as on the tablet's section pane (design v4 tablet).
  static const wideFrom = 640.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, cons) {
        final wide = cons.maxWidth >= wideFrom;
        return Container(
          decoration: const BoxDecoration(color: C.bg),
          padding: EdgeInsets.fromLTRB(wide ? 24 : 16, 10, wide ? 24 : 16, 12),
          child: SafeArea(
            top: false,
            // heightFactor 1: as tall as the buttons, never the whole screen.
            child: Align(
              alignment: wide ? Alignment.centerRight : Alignment.center,
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 400 : 560),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
              ),
            ),
          ),
        );
      });
}
