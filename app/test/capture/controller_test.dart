import 'dart:io';
import 'dart:typed_data';

import 'package:cardioreg/capture/model/capture_page.dart';
import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/model/look.dart';
import 'package:cardioreg/capture/model/quality.dart';
import 'package:cardioreg/capture/processing/measure.dart';
import 'package:cardioreg/capture/processing/page_processor.dart';
import 'package:cardioreg/capture/processing/pixels.dart';
import 'package:cardioreg/capture/session/capture_controller.dart';
import 'package:cardioreg/capture/sources/sources.dart';
import 'package:cardioreg/capture/store/capture_repository.dart';
import 'package:cardioreg/capture/store/page_vault.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemKeys implements VaultKeyStore {
  List<int>? key;
  @override
  Future<List<int>?> read() async => key;
  @override
  Future<void> write(List<int> k) async => key = k;
}

/// Stands in for the image work: byte 0 of a "photo" decides its sharpness, byte 1 its hash.
class _FakeProcessor extends PageProcessor {
  const _FakeProcessor();

  @override
  Future<DecodedPage> decode(Uint8List encoded) async =>
      DecodedPage(Pixels(1, 1, 4, Uint8List.fromList([encoded[0], encoded[1], 0, 255])), 3000);

  @override
  Future<PageMeasure> measure(DecodedPage page) async => PageMeasure(
        QualityReport.judge(
            sharpness: page.rgba.data[0].toDouble(), brightness: 180, contrast: 50, glare: 0, longSidePx: 3000),
        page.rgba.data[1].toRadixString(16).padLeft(64, '0'),
      );

  @override
  Future<Uint8List> look(DecodedPage page, Look look) async => Uint8List.fromList([look.index]);
}

IncomingPage _photo(int sharpness, int hash) => IncomingPage(Uint8List.fromList([sharpness, hash]), PageSource.scanner);

Future<void> _settle(CaptureController c) async {
  for (var i = 0; i < 50 && c.pages.any((p) => p.quality.isPending); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  await Future<void>.delayed(const Duration(milliseconds: 20));
}

void main() {
  late Directory dir;
  late MemoryCaptureRepository repo;
  late PageVault vault;
  late CaptureController c;
  const icu = CaptureSection.icu, labs = CaptureSection.labs;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('controller_test');
    repo = MemoryCaptureRepository();
    vault = await PageVault.open(dir, _MemKeys());
    c = CaptureController(caseId: 'case-1', repository: repo, vault: vault, processor: const _FakeProcessor());
    await c.load();
  });

  tearDown(() async {
    c.dispose();
    await dir.delete(recursive: true);
  });

  test('pages are saved encrypted, checked, and a repeat is caught', () async {
    await c.addPages(icu, Stream.fromIterable([_photo(200, 1), _photo(10, 2), _photo(200, 1)]));
    await _settle(c);
    final pages = c.pagesIn(icu);
    expect([for (final p in pages) p.position], [0, 1, 2]);
    expect(pages[0].quality.isSharp, isTrue);
    expect(pages[1].quality.issues, contains(QualityIssue.blurry));
    expect(pages[2].quality.issues, contains(QualityIssue.repeat));
    expect(c.retakeCount, 1);
    expect(await vault.has(pages[0].originalFile), isTrue);
    expect(await vault.has(pages[0].lookFile), isTrue);
    expect(c.justAdded, hasLength(3));
  });

  test('a new visit finds the same pages', () async {
    await c.addPages(labs, Stream.fromIterable([_photo(200, 3)]));
    await _settle(c);
    final again = CaptureController(caseId: 'case-1', repository: repo, vault: vault, processor: const _FakeProcessor());
    await again.load();
    expect(again.pagesIn(labs), hasLength(1));
    again.dispose();
  });

  test('keep it removes the warning for that page only', () async {
    await c.addPages(icu, Stream.fromIterable([_photo(10, 4)]));
    await _settle(c);
    final id = c.pagesIn(icu).single.id;
    await c.keepAsIs(id, QualityIssue.blurry);
    expect(c.page(id)!.quality.issues, isEmpty);
    expect(c.retakeCount, 0);
  });

  test('delete, undo, and delete for good', () async {
    await c.addPages(icu, Stream.fromIterable([_photo(200, 5), _photo(200, 6), _photo(200, 7)]));
    await _settle(c);
    final ids = [for (final p in c.pagesIn(icu)) p.id];
    var removed = await c.remove({ids[1]});
    expect([for (final p in c.pagesIn(icu)) p.id], [ids[0], ids[2]]);
    await c.undoRemove(removed);
    expect([for (final p in c.pagesIn(icu)) p.id], ids);
    removed = await c.remove({ids[1]});
    await c.commitRemove(removed);
    expect(await vault.has(removed.single.originalFile), isFalse);
  });

  test('move to another section and undo puts pages back in place', () async {
    await c.addPages(icu, Stream.fromIterable([_photo(200, 8), _photo(200, 9)]));
    await c.addPages(labs, Stream.fromIterable([_photo(200, 10)]));
    await _settle(c);
    final first = c.pagesIn(icu).first.id;
    final before = await c.move({first}, labs);
    expect(c.pagesIn(labs).last.id, first);
    expect(c.pagesIn(icu), hasLength(1));
    await c.undoMove(before);
    expect(c.pagesIn(icu).first.id, first);
    expect(c.pagesIn(labs), hasLength(1));
  });

  test('changing the default look remakes pages that follow it', () async {
    await c.addPages(labs, Stream.fromIterable([_photo(200, 11)]));
    await _settle(c);
    await c.setDefaultLook(labs, Look.blackWhite);
    await _settle(c);
    final p = c.pagesIn(labs).single;
    expect(p.look, Look.blackWhite);
    expect(await vault.get(p.lookFile), [Look.blackWhite.index]);
  });

  test('a page look chosen by the user stays when the section default changes; undo restores it', () async {
    await c.addPages(labs, Stream.fromIterable([_photo(200, 14), _photo(200, 15)]));
    await _settle(c);
    final first = c.pagesIn(labs).first.id;
    final before = await c.setPageLook(first, Look.original);
    await _settle(c);
    expect(c.page(first)!.lookSet, isTrue);
    await c.setDefaultLook(labs, Look.blackWhite);
    await _settle(c);
    expect(c.page(first)!.look, Look.original);
    expect(c.pagesIn(labs).last.look, Look.blackWhite);
    await c.restorePageLook(first, before!);
    expect(c.page(first)!.lookSet, isFalse);
  });

  test('rotate keeps the photo and remakes the look', () async {
    await c.addPages(icu, Stream.fromIterable([_photo(200, 16)]));
    await _settle(c);
    final p = c.pagesIn(icu).single;
    final photo = await vault.get(p.originalFile);
    await c.rotatePage(p.id);
    await c.rotatePage(p.id);
    await _settle(c);
    expect(c.page(p.id)!.quarterTurns, 2);
    expect(await vault.get(p.originalFile), photo);
  });

  test('delete all removes pages, photos and the session', () async {
    await c.addPages(icu, Stream.fromIterable([_photo(200, 12)]));
    await _settle(c);
    final p = c.pagesIn(icu).single;
    await c.deleteAll();
    expect(c.total, 0);
    expect(c.session, isNull);
    expect(await vault.has(p.originalFile), isFalse);
    expect(await repo.allSessions(), isEmpty);
  });

  test('a page whose photo cannot be checked is marked, the others carry on', () async {
    await c.addPages(icu, Stream.fromIterable([IncomingPage(Uint8List(1), PageSource.photo), _photo(200, 13)]));
    await _settle(c);
    final pages = c.pagesIn(icu);
    expect(pages[0].quality.issues, contains(QualityIssue.unchecked));
    expect(pages[1].quality.isSharp, isTrue);
    expect(pages[1].state, PageState.added);
  });
}
