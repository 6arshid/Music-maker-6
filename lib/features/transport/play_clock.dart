import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/monotonic.dart';
import '../../engine/engine_api.dart' show TelemetryFrame;
import '../../engine/engine_sync.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../automation/automation_state.dart' show tempoAt;
import '../playlist/playlist_state.dart' show snapCeil;
import 'transport_state.dart';

/// The play position for the eye, in ticks: it moves evenly, about 60 times
/// a second.
///
/// The engine reports its position that often too, but once per audio buffer
/// and out of step with the screen: a playhead drawn from the reports alone
/// moves in uneven hops. This clock runs on at the tempo between them and
/// lets every report pull it gently into place. Playheads listen to it and
/// repaint; nothing is rebuilt.
///
/// What the app works with (recording, editing at the playhead) is the
/// report itself: see [playheadProvider].
class PlayClock extends ChangeNotifier implements ValueListenable<double> {
  PlayClock({required this.now, required this.refreshRate}) {
    _ticker = Ticker(_advance, debugLabel: 'play position');
  }

  final Duration Function() now;

  /// Frames a second of the screen the app is on.
  final double Function() refreshRate;

  late final Ticker _ticker;

  /// Up to this refresh rate the position moves with every frame of the
  /// screen. A faster one would have the whole window drawn up to four times
  /// as often, for nothing anybody sees: there it moves with the reports.
  static const fastScreen = 90.0;

  /// A report further away than this (seconds) is a jump, not a drift.
  static const jump = 0.12;

  /// The part of the distance to a report that is made good in a step.
  static const pull = 0.12;

  /// Without a new position for this long (seconds) the engine is stuck: the
  /// clock waits for it. Audio buffers are much shorter.
  static const patience = 0.25;

  double _value = 0;
  bool _moving = false;
  double _rate = 0;
  ({double start, double end})? _loop;

  /// The last position the engine reported, and whether it is news.
  double? _reported;
  bool _fresh = false;

  /// When the last step was: by the ticker while it runs, else by [now].
  Duration _last = Duration.zero;
  double _waited = 0;

  @override
  double get value => _value;

  /// Whether the position moves by itself.
  bool get moving => _moving;

  /// Takes in a report: the position, whether it is [moving] at
  /// [ticksPerSecond], and the [loop] it turns around in.
  void report(double ticks, {required bool moving, double ticksPerSecond = 0, ({double start, double end})? loop}) {
    _rate = ticksPerSecond;
    _loop = loop;
    // The same position again: no audio was made since the last report.
    _fresh = ticks != _reported || _fresh && moving;
    _reported = ticks;
    if (!moving) {
      _moving = _fresh = false;
      _ticker.stop();
      _set(ticks);
    } else if (!_moving) {
      _moving = true;
      _fresh = false;
      _set(ticks);
      _begin();
    } else if (!hasListeners) {
      _set(ticks); // Nobody is watching.
    } else {
      // The window may have gone to another screen.
      if (_ticker.isActive != _everyFrame) _begin();
      if (!_ticker.isActive) _advance(now());
    }
  }

  bool get _everyFrame => refreshRate() <= fastScreen;

  void _begin() {
    _ticker.stop();
    if (!_moving || !hasListeners) return;
    _waited = 0;
    _last = now();
    if (_everyFrame) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _advance(Duration time) {
    final dt = (time - _last).inMicroseconds / Duration.microsecondsPerSecond;
    _last = time;
    var at = _value + dt * _rate;
    if (_fresh) {
      _fresh = false;
      _waited = 0;
      final off = _offset(_reported!, at);
      if (off.abs() > _rate * jump) {
        _set(_reported!);
        return;
      }
      // It may wait for the engine, but it never runs backwards.
      at = math.max(_value, at + off * pull);
    } else {
      _waited += dt;
      if (_waited > patience) return;
    }
    // Over the end of the loop and back to its start. Behind the loop the
    // song just goes on.
    final loop = _loop;
    if (loop != null && loop.end > loop.start && _value < loop.end && at >= loop.end) {
      at = loop.start + (at - loop.end) % (loop.end - loop.start);
    }
    _set(at);
  }

  /// From [at] to [report]. Around the end of a loop the two may be on
  /// different sides of the turn: the shorter way counts.
  double _offset(double report, double at) {
    final d = report - at;
    final loop = _loop;
    if (loop == null) return d;
    final length = loop.end - loop.start;
    if (length <= 0 || report < loop.start || report > loop.end) return d;
    if (d > length / 2) return d - length;
    if (d < -length / 2) return d + length;
    return d;
  }

  void _set(double v) {
    if (v == _value) return;
    _value = v;
    notifyListeners();
  }

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) _begin();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// The range the play position goes around in: the pattern, or the loop of
/// the song (its loop range, else all of it). null = it plays on to the end.
({double start, double end})? playLoop(Project p, TransportState t) {
  if (!t.songMode) return (start: 0, end: p.pattern.lengthTicks.toDouble());
  if (!t.loop) return null;
  final a = p.arrangement;
  if (a.hasLoopRange) return (start: a.loopStart.toDouble(), end: a.loopEnd.toDouble());
  final end = snapCeil(a.end, t.ticksPerBar);
  return end > 0 ? (start: 0, end: end.toDouble()) : null;
}

/// The running [PlayClock]. Watch it (a provider nobody watches rests).
final playClockProvider = Provider<PlayClock>((ref) {
  final clock = PlayClock(
    now: ref.watch(monotonicProvider),
    refreshRate: () => WidgetsBinding.instance.platformDispatcher.implicitView?.display.refreshRate ?? 60,
  );
  ref.listen<AsyncValue<TelemetryFrame>>(telemetryProvider, (_, next) {
    final f = next.value;
    if (f == null) return;
    if (!f.playing || f.countIn) {
      clock.report(f.positionTicks, moving: false);
      return;
    }
    clock.report(
      f.positionTicks,
      moving: true,
      ticksPerSecond: tempoAt(ref, f.positionTicks) / 60 * ppq,
      loop: playLoop(ref.read(projectProvider), ref.read(transportProvider)),
    );
  }, fireImmediately: true);
  ref.onDispose(clock.dispose);
  return clock;
});

/// The play position as a vertical line over a time-based editor. It
/// repaints with the clock; nothing below it does.
class PlayheadPainter extends CustomPainter {
  PlayheadPainter({
    required this.clock,
    required this.pxPerTick,
    required this.color,
    this.scrollX = 0,
    this.left = 0,
    this.width = 1.5,
  }) : super(repaint: clock);

  final PlayClock clock;
  final double pxPerTick;

  /// Pixels of the timeline that are left of the view.
  final double scrollX;

  /// Where the timeline begins in the picture.
  final double left;
  final double width;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    var x = left + clock.value * pxPerTick - scrollX;
    if (x < left - width || x > size.width) return;
    // It glides between the pixels, and stands sharp.
    if (!clock.moving) x = x.floorToDouble();
    canvas.drawRect(Rect.fromLTWH(x, 0, width, size.height), Paint()..color = color);
  }

  @override
  bool shouldRepaint(PlayheadPainter old) =>
      !identical(old.clock, clock) ||
      old.pxPerTick != pxPerTick ||
      old.scrollX != scrollX ||
      old.left != left ||
      old.width != width ||
      old.color != color;
}
