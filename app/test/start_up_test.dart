import 'dart:io';

import 'package:cardioreg/app/services.dart';
import 'package:cardioreg/app/start_up.dart';
import 'package:cardioreg/data/store.dart';
import 'package:cardioreg/features/unlock/start_problem_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data/records.dart';

void main() {
  Future<AppServices> open() async => AppServices.local(Store.on(await openPlain()));

  test('a failing extra does not stop the app, or the extras after it', () async {
    final ran = <int>[];
    final s = await startWith(open: open, extras: [
      (_) async => ran.add(1),
      (_) async => throw StateError('backup settings broken'),
      (_) async => ran.add(3),
    ]);
    expect(s.services, isNotNull);
    expect(ran, [1, 3]);
  });

  test('records that do not open stop it, with the reason', () async {
    final s = await startWith(open: () async => throw const DatabaseKeyMissing(), extras: [(_) async => fail('must not run')]);
    expect(s.services, isNull);
    expect(s.problem, isA<DatabaseKeyMissing>());
  });

  group('the key of the records', () {
    late Directory dir;
    late String path;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('key');
      path = '${dir.path}/cardioreg.db';
    });
    tearDown(() => dir.delete(recursive: true));

    test('is made once on a new device and then stays the same', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final key = await Store.keyFor(path);
      File(path).writeAsStringSync('records');
      expect(await Store.keyFor(path), key);
    });
    test('is never replaced while records are there', () async {
      FlutterSecureStorage.setMockInitialValues({});
      File(path).writeAsStringSync('records');
      await expectLater(Store.keyFor(path), throwsA(isA<DatabaseKeyMissing>()));
      expect(await const FlutterSecureStorage().read(key: 'db_key'), isNull);
    });
    test('starting again keeps the old file', () async {
      File(path).writeAsStringSync('records');
      File('$path-wal').writeAsStringSync('last changes');
      await Store.setFileAside(path);
      expect(File(path).existsSync(), isFalse);
      final kept = [for (final f in dir.listSync()) File(f.path).readAsStringSync()];
      expect(kept, unorderedEquals(['records', 'last changes']));
    });
  });

  testWidgets('start again is offered only when the key is gone, and asks first', (t) async {
    var emptied = 0, retried = 0;
    Widget screen(Object problem) => MaterialApp(
          home: StartProblemScreen(
            key: UniqueKey(),
            problem: problem,
            onStarted: (_) {},
            retry: () async {
              retried++;
              return Started.failed(problem);
            },
            empty: () async {
              emptied++;
              return Started.failed(problem);
            },
          ),
        );
    await t.pumpWidget(screen(StateError('disk')));
    expect(find.text('Start again from a backup'), findsNothing);
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(retried, 1);

    await t.pumpWidget(screen(const DatabaseKeyMissing()));
    await t.tap(find.text('Start again from a backup'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(emptied, 0);
    await t.tap(find.text('Start again from a backup'));
    await t.pumpAndSettle();
    await t.tap(find.text('Start again'));
    await t.pumpAndSettle();
    expect(emptied, 1);
  });
}
