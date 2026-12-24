// The parts of the two full-screen page views (a section's page viewer, and the preview while sorting).

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../model/capture_page.dart';
import '../session/capture_controller.dart';
import 'kit/capture_tokens.dart';
import 'widgets.dart';

class ViewerBar extends StatelessWidget implements PreferredSizeWidget {
  const ViewerBar({super.key, required this.title, required this.action, this.leading});
  final String title;
  final Widget action;
  final Widget? leading;

  /// The round button at the right.
  static final actionStyle =
      FilledButton.styleFrom(minimumSize: const Size(0, 48), padding: const EdgeInsets.symmetric(horizontal: 18), iconSize: 20);

  @override
  Size get preferredSize => const Size.fromHeight(68);

  @override
  Widget build(BuildContext context) => AppBar(
        toolbarHeight: 68,
        backgroundColor: CaptureTokens.viewer,
        foregroundColor: Colors.white,
        // The theme's dark icons would vanish here.
        iconTheme: const IconThemeData(color: Colors.white),
        surfaceTintColor: Colors.transparent,
        titleSpacing: 4,
        leading: leading ??
            BackButton(style: IconButton.styleFrom(foregroundColor: Colors.white), onPressed: () => Navigator.of(context).maybePop()),
        title: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
        actions: [action, const SizedBox(width: 14)],
      );
}

/// Pages side by side: swipe for the next, pinch to zoom.
class PagePager extends StatelessWidget {
  const PagePager({super.key, required this.controller, required this.pager, required this.pages, required this.onPage});
  final CaptureController controller;
  final PageController pager;
  final List<CapturePage> pages;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) => PageView.builder(
        controller: pager,
        itemCount: pages.length,
        onPageChanged: onPage,
        itemBuilder: (_, i) => InteractiveViewer(
          maxScale: 6,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
            child: Center(child: PageThumb(controller: controller, pageId: pages[i].id, width: 1600, fit: BoxFit.contain)),
          ),
        ),
      );
}

class ZoomHint extends StatelessWidget {
  const ZoomHint(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.zoom_in, size: 18, color: C.navInk),
          const SizedBox(width: 8),
          Flexible(child: Text(text, style: const TextStyle(fontSize: 13.5, color: C.navInk))),
        ]),
      );
}
