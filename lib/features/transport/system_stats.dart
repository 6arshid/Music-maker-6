import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Resident memory of this process in bytes, sampled once per second.
final memoryUsageProvider = StreamProvider<int>((ref) async* {
  yield ProcessInfo.currentRss;
  yield* Stream.periodic(const Duration(seconds: 1), (_) => ProcessInfo.currentRss);
});

/// Engine DSP load 0..1. null until the audio engine runs (stage 1).
final engineLoadProvider = Provider<double?>((ref) => null);
