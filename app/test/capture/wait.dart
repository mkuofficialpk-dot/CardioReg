import 'package:flutter_test/flutter_test.dart';

/// Waits until [done] is true, however busy the computer is; fails with [what] if that never happens.
/// Use this instead of a fixed delay, which is a guess about how fast the computer is.
Future<void> waitUntil(bool Function() done, String what) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > const Duration(seconds: 20)) fail('Timed out waiting for: $what');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  await Future<void>.delayed(Duration.zero); // let listeners finish reacting
}
