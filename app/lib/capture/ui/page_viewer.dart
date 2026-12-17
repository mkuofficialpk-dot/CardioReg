// A page full-screen, pinch to zoom, swipe to the next page. (The look switch and tools come with screen 25.)

import 'package:flutter/material.dart';

import '../model/capture_page.dart';
import '../session/capture_controller.dart';
import 'widgets.dart';

class PageViewer extends StatefulWidget {
  const PageViewer({super.key, required this.controller, required this.pages, required this.initial});
  final CaptureController controller;
  final List<CapturePage> pages;
  final int initial;

  @override
  State<PageViewer> createState() => _PageViewerState();
}

class _PageViewerState extends State<PageViewer> {
  late final PageController _pager = PageController(initialPage: widget.initial);
  late int _index = widget.initial;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('Page ${_index + 1} of ${widget.pages.length}'),
        ),
        body: PageView.builder(
          controller: _pager,
          itemCount: widget.pages.length,
          onPageChanged: (i) => setState(() => _index = i),
          itemBuilder: (_, i) => InteractiveViewer(
            maxScale: 6,
            child: Center(
              child: PageThumb(
                controller: widget.controller,
                pageId: widget.pages[i].id,
                width: 1600,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
      );
}
