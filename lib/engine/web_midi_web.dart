import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../src/rust/api/midi.dart';

/// In a browser the page reaches MIDI keyboards (Web MIDI: Chrome, Edge,
/// Firefox after asking; not Safari) and hands each message to the engine,
/// which treats it as if it had read the port itself.

web.MIDIAccess? _access;
web.MIDIInput? _open;

Future<web.MIDIAccess?> _midi() async {
  if (_access case final a?) return a;
  if (!web.window.navigator.has('requestMIDIAccess')) return null;
  try {
    return _access = await web.window.navigator.requestMIDIAccess().toDart;
  } on Object {
    // Refused, or no MIDI here.
    return null;
  }
}

List<web.MIDIInput> _inputs(web.MIDIAccess access) {
  final found = <web.MIDIInput>[];
  access.inputs.callMethod<JSAny?>(
    'forEach'.toJS,
    ((web.MIDIInput input, JSAny? _, JSAny? _) {
      found.add(input);
    }).toJS,
  );
  return found;
}

String _name(web.MIDIInput input) {
  final name = input.name;
  return name == null || name.isEmpty ? input.id : name;
}

Future<List<MidiPort>> webMidiInputs() async {
  final access = await _midi();
  if (access == null) return const [];
  return [for (final i in _inputs(access)) MidiPort(id: i.id, name: _name(i))];
}

/// Listens to [portId] only; its name, or the id when it is gone.
Future<String> webMidiOpen(String portId) async {
  webMidiClose();
  final access = await _midi();
  final input = access == null ? null : _inputs(access).where((i) => i.id == portId).firstOrNull;
  if (input == null) return portId;
  input.onmidimessage = ((web.MIDIMessageEvent e) {
    final data = e.data;
    if (data != null) midiFeed(bytes: data.toDart);
  }).toJS;
  _open = input;
  return _name(input);
}

void webMidiClose() {
  _open?.onmidimessage = null;
  _open = null;
}
