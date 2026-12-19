import '../src/rust/api/midi.dart' show MidiPort;

/// Outside a browser the engine opens MIDI ports itself.
Future<List<MidiPort>> webMidiInputs() async => const [];

Future<String> webMidiOpen(String portId) async => portId;

void webMidiClose() {}
