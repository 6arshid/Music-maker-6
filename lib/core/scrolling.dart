import 'dart:math' as math;

/// The scroll offset that shows [from, to) in a view of [extent], as close
/// to [scroll] as it gets and with a little [air] around; what is longer
/// than the view shows its start.
double scrollInto(double from, double to, double scroll, double extent, {double air = 24}) {
  final a = math.min(air, extent / 8);
  if (from - a < scroll || to - from + 2 * a > extent) return math.max(0.0, from - a);
  return to + a > scroll + extent ? to + a - extent : scroll;
}

/// The x in a view of [width] that stays in place while a key or a button
/// zooms: that of tick [at] if it is in view; else the start, if that is in
/// view; else the middle.
double zoomAnchor({required int? at, required double pxPerTick, required double scrollX, required double width}) {
  if (at != null) {
    final x = at * pxPerTick - scrollX;
    if (x >= 0 && x <= width) return x;
  }
  return scrollX <= 0 ? 0 : width / 2;
}
