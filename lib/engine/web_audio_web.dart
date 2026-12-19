import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../src/rust/api/web.dart' as engine;

Future<void>? _prepared;
web.AudioContext? _context;

/// Makes the page's audio context and the worklet that plays the engine;
/// once, the first time the engine's output is opened.
Future<void> prepareWebAudio() => _prepared ??= _prepare().catchError((Object e) {
  _prepared = null;
  throw e;
});

/// Whether the browser lets the page play yet.
bool get webAudioAllowed => _context?.state == 'running';

Future<void> _prepare() async {
  final context = web.AudioContext(web.AudioContextOptions(latencyHint: 'interactive'.toJS));
  await context.audioWorklet.addModule('mm6_audio.js').toDart;
  engine.webAudioSetRate(rate: context.sampleRate.round());
  final ring = engine.webAudioRing();
  final bindgen = globalContext['wasm_bindgen']! as JSObject;
  final memory = bindgen.callMethod<JSObject>('mm6_memory'.toJS);
  final options = JSObject()
    ..['memory'] = memory
    ..['head'] = ring[0].toJS
    ..['data'] = ring[1].toJS
    ..['frames'] = ring[2].toJS
    ..['channels'] = ring[3].toJS;
  final node = web.AudioWorkletNode(
    context,
    'mm6-output',
    web.AudioWorkletNodeOptions(
      numberOfInputs: 0,
      numberOfOutputs: 1,
      outputChannelCount: [ring[3].toJS].toJS,
      processorOptions: options,
    ),
  );
  node.connect(context.destination);
  _context = context;
  _resumeOnGesture(context);
}

/// Browsers keep a new context silent until the user acts on the page.
void _resumeOnGesture(web.AudioContext context) {
  if (context.state == 'running') return;
  const kinds = ['pointerdown', 'keydown', 'touchend'];
  late final JSFunction listener;
  listener = ((web.Event _) {
    context.resume().toDart.then((_) {
      if (context.state != 'running') return;
      for (final k in kinds) {
        web.document.removeEventListener(k, listener, true.toJS);
      }
    });
  }).toJS;
  for (final k in kinds) {
    web.document.addEventListener(k, listener, true.toJS);
  }
}
