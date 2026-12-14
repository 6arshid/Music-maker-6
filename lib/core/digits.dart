/// Persian digit handling. Persian UI shows Persian digits everywhere; the
/// time and tempo displays may optionally keep Latin digits (settings).
abstract final class Digits {
  static const _persian = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];

  /// Replaces ASCII digits 0–9 with Persian digits. Other characters stay.
  static String toPersian(String input) {
    final out = StringBuffer();
    for (final unit in input.codeUnits) {
      if (unit >= 0x30 && unit <= 0x39) {
        out.write(_persian[unit - 0x30]);
      } else {
        out.writeCharCode(unit);
      }
    }
    return out.toString();
  }

  /// Replaces Persian (U+06F0–U+06F9) and Arabic-Indic (U+0660–U+0669)
  /// digits with ASCII digits, e.g. for parsing typed numbers.
  static String toLatin(String input) {
    final out = StringBuffer();
    for (final rune in input.runes) {
      if (rune >= 0x06F0 && rune <= 0x06F9) {
        out.writeCharCode(0x30 + rune - 0x06F0);
      } else if (rune >= 0x0660 && rune <= 0x0669) {
        out.writeCharCode(0x30 + rune - 0x0660);
      } else {
        out.writeCharCode(rune);
      }
    }
    return out.toString();
  }

  /// Localises [input] for the given language code.
  static String localize(String input, String languageCode) => languageCode == 'fa' ? toPersian(input) : input;
}
