import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../engine/engine_api.dart';

/// Waveform peaks of audio files, fetched from the engine's multi-level
/// peak pyramid on demand. Each level holds (min, max) pairs, one pair per
/// [levelSizes] frames. Painters listen to the cache and repaint when a
/// level arrives.
class WaveformCache extends ChangeNotifier {
  WaveformCache(this.engine) : levelSizes = List.unmodifiable(engine.peakLevelSizes());

  final EngineApi engine;

  /// Frames per (min, max) pair of each level, finest first.
  final List<int> levelSizes;

  final Map<String, List<Float32List?>> _levels = {};
  final Set<String> _pending = {};
  final Map<String, SampleInfo> _info = {};
  bool _disposed = false;

  /// File details (rate, length) of a loaded sample, null when unknown.
  SampleInfo? info(String id) {
    final known = _info[id];
    if (known != null) return known;
    final i = engine.sampleInfo(id);
    if (i != null) _info[id] = i;
    return i;
  }

  /// The level to draw [framesPerPixel] frames per pixel: the coarsest
  /// level that still has at least one pair per pixel.
  int levelFor(double framesPerPixel) {
    var want = 0;
    for (var i = 0; i < levelSizes.length; i++) {
      if (levelSizes[i] <= framesPerPixel) want = i;
    }
    return want;
  }

  /// Peaks of [id] for drawing at [framesPerPixel]: the wanted level once
  /// it is loaded (it is requested on the first call), the nearest loaded
  /// level until then, null while nothing is loaded.
  (int level, Float32List pairs)? peaks(String id, double framesPerPixel) {
    if (levelSizes.isEmpty) return null;
    final want = levelFor(framesPerPixel);
    final list = _levels[id];
    final got = list?[want];
    if (got != null) return (want, got);
    _request(id, want);
    if (list == null) return null;
    for (var d = 1; d < levelSizes.length; d++) {
      for (final i in [want + d, want - d]) {
        if (i >= 0 && i < list.length && list[i] != null) return (i, list[i]!);
      }
    }
    return null;
  }

  void _request(String id, int level) {
    if (!_pending.add('$id#$level')) return;
    engine.samplePeakLevel(id, level).then((data) {
      if (_disposed) return;
      if (data.isEmpty) {
        // Not loaded yet: ask again on a later paint.
        _pending.remove('$id#$level');
        return;
      }
      (_levels[id] ??= List.filled(levelSizes.length, null))[level] = data;
      notifyListeners();
    }, onError: (Object _) {});
  }

  /// Forgets everything about [id] (the file was reloaded).
  void evict(String id) {
    _levels.remove(id);
    _info.remove(id);
    _pending.removeWhere((k) => k.startsWith('$id#'));
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

final waveformCacheProvider = Provider<WaveformCache>((ref) {
  final cache = WaveformCache(ref.watch(engineApiProvider));
  ref.onDispose(cache.dispose);
  return cache;
});
