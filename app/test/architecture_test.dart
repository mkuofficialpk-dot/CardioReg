// The layers, checked by reading the imports:  screens -> domain <- data.
// Screens ask the repositories; only app/ puts the real ones together.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every file of lib/ with the lib/ paths and packages it imports or exports.
final Map<String, List<String>> _imports = {
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
    if (f.path.endsWith('.dart'))
      f.path.replaceAll(r'\', '/'): [
        for (final m in RegExp(r"^(?:import|export) '([^']+)'", multiLine: true).allMatches(f.readAsStringSync()))
          if (m[1]!.contains(':')) m[1]! else Uri.parse(f.path.replaceAll(r'\', '/')).resolve(m[1]!).path,
      ],
};

bool _isScreen(String f) => f.startsWith('lib/screens/') || f.startsWith('lib/widgets/') || f.startsWith('lib/features/') || f.contains('/ui/');

/// Files where [from] imports something that [forbidden] matches, as "file -> import".
List<String> _breaks(bool Function(String) from, bool Function(String) forbidden) => [
      for (final MapEntry(key: file, value: list) in _imports.entries)
        if (from(file))
          for (final i in list)
            if (forbidden(i)) '$file -> $i',
    ];

void main() {
  test('no screen opens the database', () {
    final found = _breaks((f) => _isScreen(f) || f == 'lib/main.dart',
        (i) => i == 'lib/data/store.dart' || i == 'lib/data/local_repositories.dart' || i.contains('sqflite'));
    // Needs only the name of one error.
    expect(found, ['lib/features/unlock/start_problem_screen.dart -> lib/data/store.dart']);
  });

  test('the domain knows nothing of screens, storage or the network', () {
    const allowed = {'package:flutter/foundation.dart', 'lib/fields.dart'};
    expect(_breaks((f) => f.startsWith('lib/domain/'), (i) => !allowed.contains(i) && !i.startsWith('lib/domain/') && !i.startsWith('dart:')), isEmpty);
    expect(_breaks((f) => f.startsWith('lib/domain/'), (i) => const {'dart:io', 'dart:ui'}.contains(i)), isEmpty);
  });

  test('data never reaches up to the screens', () {
    expect(_breaks((f) => f.startsWith('lib/data/'), (i) => _isScreen(i) || i.startsWith('lib/app/') || i == 'package:flutter/material.dart'), isEmpty);
  });

  test('a view model has no widgets in it', () {
    expect(_breaks((f) => f.endsWith('_model.dart') && f.startsWith('lib/features/'),
        (i) => const {'package:flutter/material.dart', 'package:flutter/widgets.dart', 'package:flutter/cupertino.dart'}.contains(i)), isEmpty);
  });

  test('only the AI module talks to the internet', () {
    expect(_breaks((f) => !f.startsWith('lib/ai/'), (i) => i.startsWith('package:http/') || i.startsWith('package:dio/')), isEmpty);
  });
}
