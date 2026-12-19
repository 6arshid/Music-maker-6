/// Nothing to prepare: the engine opens the system's output itself.
Future<void> prepareWebAudio() async {}

/// Whether the browser lets the page play yet (always on a computer).
bool get webAudioAllowed => true;
