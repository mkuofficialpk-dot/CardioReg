// Decodes a page with Android's own image decoder (fast, native), then runs the checks and the looks in a
// background isolate so the screen never stutters.

import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../model/look.dart';
import 'looks.dart';
import 'measure.dart';
import 'pixels.dart';

/// A decoded page: pixels (long side at most [PageProcessor.decodeSide]) plus the size of the photo as taken.
class DecodedPage {
  const DecodedPage(this.rgba, this.originalLongSide);
  final Pixels rgba;
  final int originalLongSide;
}

class PageProcessor {
  const PageProcessor();

  /// Big enough for the 2400 px look and the 1500 px check; keeps memory low on 12+ MP photos.
  static const decodeSide = 3000;

  /// JPEG quality of the look the reader receives (lab: to_jpeg quality 88).
  static const jpegQuality = 88;

  Future<DecodedPage> decode(Uint8List encoded) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(encoded);
    final desc = await ui.ImageDescriptor.encoded(buffer);
    try {
      final long = math.max(desc.width, desc.height);
      // Same factor on both sides, so the picture keeps its shape even if the decoder turns it upright.
      final (tw, th) = Px.fit(desc.width, desc.height, decodeSide);
      final codec = await desc.instantiateCodec(targetWidth: tw, targetHeight: th);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final w = image.width, h = image.height;
      image.dispose();
      codec.dispose();
      if (data == null) throw const FormatException('This page could not be decoded.');
      return DecodedPage(Pixels(w, h, 4, data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes)), long);
    } finally {
      desc.dispose();
      buffer.dispose();
    }
  }

  /// The page turned by the user's Rotate (clockwise quarter turns).
  Future<DecodedPage> turn(DecodedPage page, int quarterTurns) async {
    if (quarterTurns % 4 == 0) return page;
    final rgba = page.rgba;
    final turned = await Isolate.run(() => Px.turn(rgba, quarterTurns));
    return DecodedPage(turned, page.originalLongSide);
  }

  /// The quality check and the repeat hash (about 0.2 s on a mid-range tablet).
  Future<PageMeasure> measure(DecodedPage page) {
    final rgba = page.rgba, long = page.originalLongSide;
    return Isolate.run(() => Measure.page(rgba, originalLongSide: long));
  }

  /// The chosen look as a JPEG, ready for the vault.
  Future<Uint8List> look(DecodedPage page, Look look) {
    final rgba = page.rgba;
    return Isolate.run(() => encodeJpeg(Looks.render(rgba, look)));
  }

  /// RGBA pixels (a PDF page) to a JPEG on white, used as the page's original.
  Future<Uint8List> jpegFromRgba(Uint8List rgba, int width, int height) => Isolate.run(() {
        final out = Uint8List(rgba.length);
        for (var i = 0; i < rgba.length; i += 4) {
          final a = rgba[i + 3];
          for (var k = 0; k < 3; k++) {
            // Transparent parts of a PDF page are paper: blend onto white.
            out[i + k] = (rgba[i + k] * a + 255 * (255 - a)) ~/ 255;
          }
          out[i + 3] = 255;
        }
        return encodeJpeg(Pixels(width, height, 4, out), quality: 90);
      });

  @visibleForTesting
  static Uint8List encodeJpeg(Pixels rgba, {int quality = jpegQuality}) {
    final d = rgba.data;
    final bytes = d.offsetInBytes == 0 && d.lengthInBytes == d.buffer.lengthInBytes ? d : Uint8List.fromList(d);
    if (rgba.channels != 4) throw ArgumentError('Only RGBA pages are encoded.');
    final image = img.Image.fromBytes(
        width: rgba.width, height: rgba.height, bytes: bytes.buffer, numChannels: 4, order: img.ChannelOrder.rgba);
    return img.encodeJpg(image, quality: quality);
  }
}
