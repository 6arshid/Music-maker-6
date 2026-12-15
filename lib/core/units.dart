/// Number formatting for value readouts. Decimals and units are chosen on the
/// value as it will print, so float round-off (a log knob gives 999.9999 Hz,
/// an automation lane 9.99999 ms) never shows as "1000 Hz" instead of
/// "1.00 kHz", or "10.00 ms" instead of "10.0 ms".
library;

/// The value [v] prints as with [places] decimals.
double roundedTo(double v, int places) => double.parse(v.toStringAsFixed(places));

/// [v] with the decimals [places] gives for its size (|v|), picked on the
/// rounded value. Zero never prints with a minus sign.
String fixedBy(double v, int Function(double size) places) {
  if (!v.isFinite) return '$v';
  final r = roundedTo(v, places(v.abs()));
  final t = r.toStringAsFixed(places(r.abs()));
  return t.startsWith('-') && double.parse(t) == 0 ? t.substring(1) : t;
}

/// A printed number with "+" in front when it is above zero.
String plusSigned(String number) => (double.tryParse(number) ?? 0) > 0 ? '+$number' : number;
