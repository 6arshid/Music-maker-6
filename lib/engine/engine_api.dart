import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../src/rust/api/audio.dart' as audio;
import '../src/rust/api/engine.dart' as rust;
import '../src/rust/api/project.dart' as project;
import '../src/rust/api/samples.dart' as samples;
import '../src/rust/api/transport.dart' as transport;
import '../src/rust/frb_generated.dart';

export '../src/rust/api/audio.dart' show AudioDevice, AudioStatus, TelemetryFrame;
export '../src/rust/api/project.dart'
    show ChannelNotes, ChannelParamsDto, ChannelSync, InsertSync, NoteSync, PatternSync, ProjectSync;
export '../src/rust/api/samples.dart' show SampleInfo;

/// Facts about the native engine as the UI needs them.
class EngineInfoData {
  const EngineInfoData({required this.name, required this.version, required this.ppq});
  final String name;
  final String version;
  final int ppq;
}

/// Seam between the UI and the Rust engine, so widgets and tests do not
/// depend on the native library being loaded. Every call is cheap; the
/// engine applies them on the audio thread through a lock-free queue.
abstract interface class EngineApi {
  /// null when the native library could not be loaded.
  EngineInfoData? get info;
  String? get loadError;

  // Device.
  Future<List<audio.AudioDevice>> audioDevices();
  Future<audio.AudioStatus> audioStart({String? deviceId, int? bufferSize});
  Future<audio.AudioStatus> audioStop();
  audio.AudioStatus audioStatus();
  Stream<audio.TelemetryFrame> telemetry();

  // Transport.
  void play();
  void pause();
  void stop();
  void setPosition(double ticks);
  void setTempo(double bpm);
  void setSignature(int numerator, int denominator);
  void setSongMode(bool on);
  void setMetronome(bool on);
  void setCountIn(bool on);
  void setRecordArmed(bool on);

  // Project.
  Future<List<String>> syncProject(project.ProjectSync sync);
  bool setChannelParams(int channelId, project.ChannelParamsDto params);
  void setCurrentPattern(int index);
  void setSwing(double swing);
  void noteOn(int channelId, int key, double velocity);
  void noteOff(int channelId, int key);
  void allNotesOff();

  // Samples.
  List<samples.SampleInfo> builtinSounds();
  Future<samples.SampleInfo> loadSample(String path);
  samples.SampleInfo? sampleInfo(String id);
  Future<Float32List> samplePeaks(String id, int buckets);
}

class RustEngineApi implements EngineApi {
  RustEngineApi._(this.info, this.loadError);

  @override
  final EngineInfoData? info;
  @override
  final String? loadError;

  bool get _ok => info != null;

  /// Loads the native library. Never throws: the UI stays usable and shows
  /// the error if the engine is missing.
  static Future<EngineApi> load() async {
    try {
      await RustLib.init();
      final i = rust.engineInfo();
      return RustEngineApi._(EngineInfoData(name: i.name, version: i.version, ppq: i.ppq), null);
    } catch (e) {
      return FakeEngineApi(info: null, loadError: e.toString(), running: false);
    }
  }

  @override
  Future<List<audio.AudioDevice>> audioDevices() => audio.audioDevices();
  @override
  Future<audio.AudioStatus> audioStart({String? deviceId, int? bufferSize}) =>
      audio.audioStart(deviceId: deviceId, bufferSize: bufferSize);
  @override
  Future<audio.AudioStatus> audioStop() => audio.audioStop();
  @override
  audio.AudioStatus audioStatus() => audio.audioStatus();
  @override
  Stream<audio.TelemetryFrame> telemetry() => _ok ? audio.telemetryStream() : const Stream.empty();

  @override
  void play() => transport.transportPlay();
  @override
  void pause() => transport.transportPause();
  @override
  void stop() => transport.transportStop();
  @override
  void setPosition(double ticks) => transport.transportSetPosition(ticks: ticks);
  @override
  void setTempo(double bpm) => transport.transportSetTempo(bpm: bpm);
  @override
  void setSignature(int numerator, int denominator) =>
      transport.transportSetSignature(numerator: numerator, denominator: denominator);
  @override
  void setSongMode(bool on) => transport.transportSetSongMode(on_: on);
  @override
  void setMetronome(bool on) => transport.transportSetMetronome(on_: on);
  @override
  void setCountIn(bool on) => transport.transportSetCountIn(on_: on);
  @override
  void setRecordArmed(bool on) => transport.transportSetRecordArmed(on_: on);

  @override
  Future<List<String>> syncProject(project.ProjectSync sync) => project.syncProject(project: sync);
  @override
  bool setChannelParams(int channelId, project.ChannelParamsDto params) =>
      project.setChannelParams(channelId: channelId, params: params);
  @override
  void setCurrentPattern(int index) => project.setCurrentPattern(index: index);
  @override
  void setSwing(double swing) => project.setSwing(swing: swing);
  @override
  void noteOn(int channelId, int key, double velocity) =>
      project.noteOn(channelId: channelId, key: key, velocity: velocity);
  @override
  void noteOff(int channelId, int key) => project.noteOff(channelId: channelId, key: key);
  @override
  void allNotesOff() => project.allNotesOff();

  @override
  List<samples.SampleInfo> builtinSounds() => samples.builtinSounds();
  @override
  Future<samples.SampleInfo> loadSample(String path) => samples.loadSample(path: path);
  @override
  samples.SampleInfo? sampleInfo(String id) => samples.sampleInfo(id: id);
  @override
  Future<Float32List> samplePeaks(String id, int buckets) => samples.samplePeaks(id: id, buckets: buckets);
}

/// In-memory engine for tests, the design board, and for running the UI
/// when the native library is missing. Records every call in [calls].
class FakeEngineApi implements EngineApi {
  FakeEngineApi({
    this.info = const EngineInfoData(name: 'mm6_engine', version: '0.1.0', ppq: 960),
    this.loadError,
    this.running = true,
  });

  @override
  final EngineInfoData? info;
  @override
  final String? loadError;
  bool running;

  final List<String> calls = [];
  project.ProjectSync? lastSync;
  final Map<int, project.ChannelParamsDto> paramUpdates = {};
  final StreamController<audio.TelemetryFrame> telemetryController = StreamController.broadcast();

  static final List<samples.SampleInfo> builtins = [
    for (final (id, name, root) in const [
      ('builtin:kick', 'Kick', 60),
      ('builtin:kick_punch', 'Kick Punch', 60),
      ('builtin:snare', 'Snare', 60),
      ('builtin:clap', 'Clap', 60),
      ('builtin:rim', 'Rim', 60),
      ('builtin:hat_closed', 'Hat Closed', 60),
      ('builtin:hat_open', 'Hat Open', 60),
      ('builtin:shaker', 'Shaker', 60),
      ('builtin:tom_low', 'Tom Low', 60),
      ('builtin:tom_mid', 'Tom Mid', 60),
      ('builtin:tom_high', 'Tom High', 60),
      ('builtin:cowbell', 'Cowbell', 60),
      ('builtin:crash', 'Crash', 60),
      ('builtin:sub_bass', 'Sub Bass', 36),
      ('builtin:pluck', 'Pluck', 60),
    ])
      samples.SampleInfo(
        id: id,
        name: name,
        sampleRate: 48000,
        channels: 1,
        frames: BigInt.from(24000),
        durationSecs: 0.5,
        rootKey: root,
        builtin: true,
      ),
  ];

  audio.AudioStatus get _status => audio.AudioStatus(
    running: running,
    deviceId: running ? 'fake:out' : null,
    deviceName: running ? 'Test Output' : null,
    sampleRate: running ? 48000 : 0,
    channels: running ? 2 : 0,
    bufferSize: null,
    error: null,
  );

  @override
  Future<List<audio.AudioDevice>> audioDevices() async => [
    const audio.AudioDevice(
      id: 'fake:out',
      name: 'Test Output',
      isDefault: true,
      defaultSampleRate: 48000,
      channels: 2,
      bufferMin: 32,
      bufferMax: 4096,
    ),
  ];
  @override
  Future<audio.AudioStatus> audioStart({String? deviceId, int? bufferSize}) async {
    calls.add('audioStart');
    running = true;
    return _status;
  }

  @override
  Future<audio.AudioStatus> audioStop() async {
    calls.add('audioStop');
    running = false;
    return _status;
  }

  @override
  audio.AudioStatus audioStatus() => _status;
  @override
  Stream<audio.TelemetryFrame> telemetry() => telemetryController.stream;

  @override
  void play() => calls.add('play');
  @override
  void pause() => calls.add('pause');
  @override
  void stop() => calls.add('stop');
  @override
  void setPosition(double ticks) => calls.add('position:$ticks');
  @override
  void setTempo(double bpm) => calls.add('tempo:$bpm');
  @override
  void setSignature(int numerator, int denominator) => calls.add('signature:$numerator/$denominator');
  @override
  void setSongMode(bool on) => calls.add('songMode:$on');
  @override
  void setMetronome(bool on) => calls.add('metronome:$on');
  @override
  void setCountIn(bool on) => calls.add('countIn:$on');
  @override
  void setRecordArmed(bool on) => calls.add('recordArmed:$on');

  @override
  Future<List<String>> syncProject(project.ProjectSync sync) async {
    calls.add('sync');
    lastSync = sync;
    return const [];
  }

  @override
  bool setChannelParams(int channelId, project.ChannelParamsDto params) {
    calls.add('params:$channelId');
    paramUpdates[channelId] = params;
    return true;
  }

  @override
  void setCurrentPattern(int index) => calls.add('pattern:$index');
  @override
  void setSwing(double swing) => calls.add('swing:$swing');
  @override
  void noteOn(int channelId, int key, double velocity) => calls.add('noteOn:$channelId:$key');
  @override
  void noteOff(int channelId, int key) => calls.add('noteOff:$channelId:$key');
  @override
  void allNotesOff() => calls.add('allNotesOff');

  @override
  List<samples.SampleInfo> builtinSounds() => builtins;
  @override
  Future<samples.SampleInfo> loadSample(String path) async {
    calls.add('load:$path');
    final name = path.split(RegExp(r'[\\/]')).last.split('.').first;
    return loaded['file:$path'] = samples.SampleInfo(
      id: 'file:$path',
      name: name,
      sampleRate: 44100,
      channels: 2,
      frames: BigInt.from(44100),
      durationSecs: 1,
      rootKey: 60,
      builtin: false,
    );
  }

  final Map<String, samples.SampleInfo> loaded = {};

  @override
  samples.SampleInfo? sampleInfo(String id) {
    for (final b in builtins) {
      if (b.id == id) return b;
    }
    return loaded[id];
  }

  @override
  Future<Float32List> samplePeaks(String id, int buckets) async {
    final out = Float32List(buckets * 2);
    for (var i = 0; i < buckets; i++) {
      final env = 1 - i / buckets;
      out[i * 2] = -0.8 * env;
      out[i * 2 + 1] = 0.8 * env;
    }
    return out;
  }
}

final engineApiProvider = Provider<EngineApi>(
  (ref) => FakeEngineApi(info: null, loadError: 'not initialised', running: false),
);
