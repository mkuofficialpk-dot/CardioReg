// The gate every page passes before it may leave the tablet. A [PageReader] is only ever given a [CoveredPage], and
// the only way to get one is [CoveredPage.make]: a page whose names have not been covered can't reach an AI.

import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../model/page_cover.dart';
import '../processing/page_processor.dart';
import '../processing/pixels.dart';

class CoveredPage {
  const CoveredPage._(this.jpeg);

  /// A new picture: the covers are part of it, and nothing else of the photo's file (place, time, device) is.
  final Uint8List jpeg;

  /// Null when the page may not leave: nobody has checked it and the name was not found. Throws if it can't be painted.
  static Future<CoveredPage?> make(Uint8List look, PageCover? cover, {required bool alone, CoverPainter painter = const JpegCoverPainter()}) async {
    if (cover == null || !cover.mayLeave(alone: alone)) return null;
    return CoveredPage._(await painter.paint(look, cover.boxes));
  }
}

abstract interface class CoverPainter {
  Future<Uint8List> paint(Uint8List jpeg, List<CoverBox> boxes);
}

class JpegCoverPainter implements CoverPainter {
  const JpegCoverPainter();

  /// Long side sent to an AI, in pixels (the lab's setting).
  static const maxSide = 2000;

  @override
  Future<Uint8List> paint(Uint8List jpeg, List<CoverBox> boxes) => Isolate.run(() => paintNow(jpeg, boxes));

  static Uint8List paintNow(Uint8List jpeg, List<CoverBox> boxes) {
    var page = img.decodeJpg(jpeg);
    if (page == null) throw const FormatException('This page could not be opened.');
    // A photo that was never turned into a look may still be lying on its side.
    page = img.bakeOrientation(page).convert(numChannels: 4);
    final all = Pixels(page.width, page.height, 4, page.getBytes(order: img.ChannelOrder.rgba));
    final (w, h) = Px.fit(all.width, all.height, maxSide);
    final out = w == all.width && h == all.height ? all : Px.shrink(all, w, h);
    for (final b in boxes) {
      final left = (b.left * w / 1000).floor().clamp(0, w), right = (b.right * w / 1000).ceil().clamp(0, w);
      final top = (b.top * h / 1000).floor().clamp(0, h), bottom = (b.bottom * h / 1000).ceil().clamp(0, h);
      for (var y = top; y < bottom; y++) {
        for (var x = left; x < right; x++) {
          final i = (y * w + x) * 4;
          out.data[i] = out.data[i + 1] = out.data[i + 2] = 0;
        }
      }
    }
    return PageProcessor.encodeJpeg(out);
  }
}
