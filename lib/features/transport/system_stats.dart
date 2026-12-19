import 'dart:io' show ProcessInfo;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/os.dart';

/// Resident memory of this process in bytes, sampled once per second.
final memoryUsageProvider = StreamProvider<int>((ref) async* {
  // A web page cannot see its own memory.
  if (onWeb) return;
  yield ProcessInfo.currentRss;
  yield* Stream.periodic(const Duration(seconds: 1), (_) => ProcessInfo.currentRss);
});
