// Covering the patient's name and numbers before a page may leave the tablet. All people here are made up.

import 'dart:typed_data';

import 'package:cardioreg/capture/model/case_facts.dart';
import 'package:cardioreg/capture/model/page_cover.dart';
import 'package:cardioreg/capture/model/page_text.dart';
import 'package:cardioreg/capture/processing/identity_finder.dart';
import 'package:cardioreg/capture/processing/page_processor.dart';
import 'package:cardioreg/capture/processing/pixels.dart';
import 'package:cardioreg/capture/reading/covered_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Lines of print: every letter is 10 wide, every line 20 high and 50 below the last. "@400" jumps to that place.
PageText typed(List<String> lines) {
  final words = <PageWord>[];
  for (final (i, line) in lines.indexed) {
    var x = 20.0;
    for (final w in line.split(' ')) {
      if (w.startsWith('@')) {
        x = double.parse(w.substring(1));
        continue;
      }
      words.add(PageWord(w, left: x, top: 100 + i * 50, right: x + w.length * 10, bottom: 120 + i * 50));
      x += w.length * 10 + 10;
    }
  }
  return PageText(words);
}

void main() {
  const facts = CaseFacts(names: ['Gulzar Ahmad Testwala', 'Rahim Testwala'], numbers: ['MR-240871', '0300 1234567']);

  /// The words of [lines] that can still be read under the covers.
  (String, PageCover) seen(List<String> lines, [CaseFacts f = CaseFacts.none]) {
    final text = typed(lines), cover = IdentityFinder.find(text, f);
    bool hidden(PageWord w) => cover.boxes.any((b) => b.contains(w.left + 1, w.middle) && b.contains(w.right - 1, w.middle));
    return ([for (final r in text.rows) r.where((w) => !hidden(w)).map((w) => w.text).join(' ')].join(' | '), cover);
  }

  group('what is found', () {
    test('a printed form: everything beside the labels, up to the next label', () {
      final (left, cover) = seen(['Name: Gulzar Ahmad @500 Age: 62 Sex: M', "Father's Name: Rahim @500 Ward: CSU", 'MR No: 240871 @500 Date: 05/12/2026', 'Hb 11.8 g/dL']);
      expect(left, "Name: Age: 62 Sex: M | Father's Name: Ward: CSU | MR No: Date: 05/12/2026 | Hb 11.8 g/dL");
      expect(cover.nameFound, isTrue);
    });

    test('handwriting beside the label is covered although nothing was recognised there', () {
      final (_, cover) = seen(['Name @500 Age @700 Bed']);
      final b = cover.boxes.single;
      expect((b.left, b.right), (62, 497));
      expect(b.top, lessThan(100), reason: 'handwriting is taller than the label');
      expect(cover.nameFound, isTrue);
    });

    test('other ways to write it', () {
      expect(seen(['Patient: Gulzar Ahmad']).$1, 'Patient:');
      expect(seen(['Patient Name : Gulzar Ahmad']).$1, 'Patient Name');
      expect(seen(['Name:Gulzar Ahmad @500 Age 60']).$1, 'Age 60');
      expect(seen(['Gulzar S/O Rahim Testwala']).$1, 'Gulzar S/O', reason: 'without the record, a bare name can\'t be known');
      expect(seen(['Mr. Gulzar Ahmad was admitted with chest pain']).$1, 'Mr. admitted with chest pain');
      expect(seen(['CNIC 17301-1234567-1', 'Contact No 0300-1234567', 'Address: House 4 Street 2']).$1, 'CNIC | Contact No | Address:');
    });

    test('numbers by their shape, wherever they are', () {
      expect(seen(['call 0300-1234567 or +92 300 1234567', '17301 - 1234567 - 1 seen', 'dated 05-12-2026 TLC 11200']).$1,
          'call or | seen | dated 05-12-2026 TLC 11200');
    });

    test('what the record knows, also with one letter misread', () {
      final (left, cover) = seen(['Seen today Gulzer Ahmad TESTWALA on 240871 stable', 'Dr. Ahmad Surgeon'], facts);
      expect(left, 'Seen today on stable | Dr. Surgeon');
      expect(cover.nameFound, isTrue);
    });

    test('MR on an echo report is a valve, and other names are not the patient\'s', () {
      expect(seen(['MR moderate', 'MR: mild jet', 'Test Name Result', 'Consultant Name: Prof Example']).$1,
          'MR moderate | MR: mild jet | Test Name Result | Consultant Name: Prof Example');
    });

    test('a surgeon who shares one name is not proof that the patient was found', () {
      expect(seen(['Surgeon Ahmad'], facts).$2.nameFound, isFalse);
      expect(seen(['Hb 11.8', 'TLC 8.4'], facts).$2.nameFound, isFalse);
    });

    test('a table heading with the name below it is not proof either', () {
      expect(seen(['Name Age Sex', 'Gulzar 62 M']).$2.nameFound, isFalse);
    });
  });

  group('the gate', () {
    final white = PageProcessor.encodeJpeg(Pixels(400, 200, 4, Uint8List.fromList(List.filled(400 * 200 * 4, 255))));
    const box = [CoverBox(100, 100, 500, 400)];

    test('a page nobody checked, or without a name found, does not leave', () async {
      expect(await CoveredPage.make(white, null, alone: true), isNull);
      expect(await CoveredPage.make(white, const PageCover([]), alone: true), isNull);
      expect(await CoveredPage.make(white, const PageCover(box, nameFound: true), alone: false), isNull);
      expect(await CoveredPage.make(white, const PageCover(box, nameFound: true), alone: true), isNotNull);
      expect(await CoveredPage.make(white, const PageCover([], checked: true), alone: false), isNotNull);
    });

    test('the covers are part of the picture that leaves', () async {
      final sent = (await CoveredPage.make(white, const PageCover(box, checked: true), alone: false))!;
      final page = img.decodeJpg(sent.jpeg)!;
      expect((page.width, page.height), (400, 200));
      expect(page.getPixel(120, 50).r, lessThan(10));
      expect(page.getPixel(195, 75).r, lessThan(10));
      expect(page.getPixel(20, 50).r, greaterThan(245));
      expect(page.getPixel(120, 100).r, greaterThan(245));
    });

    test('what is stored comes back the same; a damaged one has to be looked at again', () {
      const c = PageCover(box, nameFound: true, checked: true);
      final back = PageCover.fromJson(c.toJson())!;
      expect(back.boxes, box);
      expect((back.nameFound, back.checked), (true, true));
      expect(PageCover.fromJson({'boxes': [[1, 2, 3]], 'checked': true}), isNull);
      expect(PageCover.fromJson({}), isNull);
    });
  });
}
