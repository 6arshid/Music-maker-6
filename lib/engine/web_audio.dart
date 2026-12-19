/// The browser's side of the sound (web build only).
///
/// Only the page's own thread may make an `AudioContext`, so the app makes
/// it here, before the engine opens its output: the engine renders at the
/// context's rate into a ring in its memory, and an audio worklet
/// (`web/mm6_audio.js`) plays from that ring. Browsers start a context
/// silent until the user touches the page; the first click or key press
/// lets it play.
library;

export 'web_audio_io.dart' if (dart.library.js_interop) 'web_audio_web.dart';
