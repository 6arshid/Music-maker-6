import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Time that only moves forward, also when the clock of the computer is set:
/// for measuring how long ago something happened. Tests replace it with
/// their own clock, so their results do not depend on how fast they run.
final monotonicProvider = Provider<Duration Function()>((ref) {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
});
