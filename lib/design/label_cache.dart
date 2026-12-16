import 'package:flutter/painting.dart';
import 'package:intl/intl.dart' show Bidi;

/// Labels that have been laid out: painters are rebuilt with every scroll
/// and edit, but the names, numbers and keys they write rarely change.
final Map<(String, Color?, double?, String?, FontWeight?, double), TextPainter> _labels = {};

/// More than a screen full of different labels.
const int _most = 2000;

/// [text] on one line, ready to paint, shortened with "…" where it is wider
/// than [maxWidth]. It belongs to the cache: do not change or dispose it.
TextPainter labelPainter(String text, TextStyle style, {double maxWidth = double.infinity}) {
  final whole = _laidOut(text, style, double.infinity);
  if (whole.width <= maxWidth) return whole;
  // In steps, so that zooming does not lay out every label in every frame.
  return _laidOut(text, style, (maxWidth / 4).floor() * 4.0);
}

TextPainter _laidOut(String text, TextStyle style, double maxWidth) {
  final key = (text, style.color, style.fontSize, style.fontFamily, style.fontWeight, maxWidth);
  final cached = _labels[key];
  if (cached != null) return cached;
  // The oldest go, without being disposed: somebody may be about to paint
  // them.
  if (_labels.length >= _most) _labels.keys.take(_most ~/ 4).toList().forEach(_labels.remove);
  return _labels[key] = TextPainter(
    text: TextSpan(text: text, style: style),
    // The end of a name is cut off, not its beginning.
    textDirection: Bidi.startsWithRtl(text) ? TextDirection.rtl : TextDirection.ltr,
    maxLines: 1,
    ellipsis: maxWidth.isFinite ? '…' : null,
  )..layout(maxWidth: maxWidth);
}
