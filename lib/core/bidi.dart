import 'package:flutter/widgets.dart' show TextDirection;

/// The direction of [text] from its first strong character (Arabic-script
/// or Hebrew letters: right-to-left; Latin, Greek, Cyrillic and other
/// letters: left-to-right). Null when it has none (empty, digits, marks).
TextDirection? detectTextDirection(String text) {
  for (final r in text.runes) {
    if (_rtl(r)) return TextDirection.rtl;
    if (_ltr(r)) return TextDirection.ltr;
  }
  return null;
}

/// [text] isolated in its own direction, so that mixed with other text (a
/// Latin name in a Persian sentence) it keeps its place and order.
String ownDirection(String text) => '\u2068$text\u2069';

bool _rtl(int r) =>
    (r >= 0x0590 && r <= 0x05FF) || // Hebrew
    (r >= 0x0600 && r <= 0x06FF && !_arabicDigitOrMark(r)) || // Arabic, Persian
    (r >= 0x0700 && r <= 0x08FF) || // Syriac, Thaana, NKo, Arabic supplements
    (r >= 0xFB1D && r <= 0xFDFF) || // Hebrew and Arabic presentation forms
    (r >= 0xFE70 && r <= 0xFEFF && r != 0xFEFF);

/// Arabic-Indic and Persian digits and combining marks are weak.
bool _arabicDigitOrMark(int r) =>
    (r >= 0x0660 && r <= 0x0669) ||
    (r >= 0x06F0 && r <= 0x06F9) ||
    (r >= 0x064B && r <= 0x065F) ||
    r == 0x0670 ||
    (r >= 0x06D6 && r <= 0x06ED);

bool _ltr(int r) =>
    (r >= 0x41 && r <= 0x5A) ||
    (r >= 0x61 && r <= 0x7A) ||
    (r >= 0xC0 && r <= 0x24F && r != 0xD7 && r != 0xF7) || // Latin-1 letters, Latin Extended
    (r >= 0x370 && r <= 0x58F) || // Greek, Cyrillic, Armenian
    (r >= 0x0900 && r <= 0x1FFF) || // Indic, Southeast Asian, Georgian, Latin Extended Additional, Greek Extended
    (r >= 0x3040 && r <= 0x9FFF) || // Kana, CJK
    (r >= 0xAC00 && r <= 0xD7AF); // Hangul
