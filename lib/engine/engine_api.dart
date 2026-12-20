import 'dart:async';
import 'dart:io' hide Directory, File, FileSystemEntity, Link;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show AnyhowException;
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show PlatformInt64Util;
import 'package:path/path.dart' as p;

import '../core/fs.dart';
import '../core/os.dart';
import '../src/rust/api/analysis.dart' as analysis;
import '../src/rust/api/audio.dart' as audio;
import '../src/rust/api/engine.dart' as rust;
import '../src/rust/api/export.dart' as xport;
import '../src/rust/api/fx_models.dart' as models;
import '../src/rust/api/instruments.dart' as inst;
import '../src/rust/api/midi.dart' as midi;
import '../src/rust/api/mixer.dart' as mixer;
import '../src/rust/api/plugins.dart' as plug;
import '../src/rust/api/project.dart' as project;
import '../src/rust/api/samples.dart' as samples;
import '../src/rust/api/transport.dart' as transport;
import '../src/rust/api/web.dart' as web;
import '../src/rust/frb_generated.dart';
import 'engine_library_io.dart' if (dart.library.js_interop) 'engine_library_web.dart';
import 'web_audio.dart';
import 'web_midi.dart';

export '../src/rust/api/audio.dart'
    show AudioDevice, AudioInputStatus, AudioStatus, RecordedFileInfo, RecordedRegion, RecordedTake, TelemetryFrame;
export '../src/rust/api/project.dart'
    show
        ArrangementSync,
        AudioClipSync,
        AutoClipSync,
        AutoLaneSync,
        AutoPointSync,
        ChannelNotes,
        ChannelParamsDto,
        ChannelSync,
        PatternClipSync,
        PatternSync,
        ProjectSync,
        TrackSync,
        ValueMapDto;
export '../src/rust/api/samples.dart' show SampleInfo;
export '../src/rust/api/export.dart' show ExportFormat, ExportJob, ExportPhase, ExportStatus, ExportStem;
export '../src/rust/api/instruments.dart'
    show
        EnvDto,
        InstrumentSync,
        KitPadDto,
        LfoDto,
        OpDto,
        OrbitDto,
        OscDto,
        Sf2Dto,
        Sf2PresetDto,
        SoundFontInfo,
        TrioDto;
export '../src/rust/api/midi.dart' show MidiEvent, MidiPort;
export '../src/rust/api/mixer.dart'
    show FxSlotDto, InsertParamsDto, MixerInsertSync, MixerSync, PitchDto, RouteDto, SpectrumDto;
export '../src/rust/api/plugins.dart'
    show
        PluginEventDto,
        PluginEventKind,
        PluginFileDto,
        PluginParam,
        PluginRefDto,
        PluginStatus,
        PluginValue,
        PluginView,
        ScannedPlugin;

/// An engine call refused with a reason (shown to the user as is).
class EngineException implements Exception {
  const EngineException(this.message);
  final String message;

  @override
  String toString() => message;
}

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

  // Audio input and recording.
  Future<List<audio.AudioDevice>> audioInputDevices();

  /// Opens an input (null = the system default). Asked while the output
  /// is not running, it opens when the output starts.
  Future<audio.AudioInputStatus> audioInputOpen(String? deviceId);
  Future<audio.AudioInputStatus> audioInputClose();
  audio.AudioInputStatus audioInputStatus();

  /// The input of mixer insert [index]: device channels [left] (−1 = none)
  /// and [right] (−1 = mono), monitoring and record arm.
  void setInsertInput(int index, int left, int right, {required bool monitor, required bool arm});

  /// Audio recording on / off and the punch range in ticks (null = record
  /// wherever playback runs).
  void setCapture({required bool audio, double? punchStart, double? punchEnd});

  /// Where takes go and how their files are named.
  void recorderConfigure(String folder, String prefix);

  /// Recordings finished since the last call.
  List<audio.RecordedTake> recorderTake();

  // Transport.
  void play();
  void pause();
  void stop();
  void setPosition(double ticks);
  void setTempo(double bpm);
  void setSignature(int numerator, int denominator);
  void setSongMode(bool on);

  /// Song mode: loop the loop range (or the whole song) instead of
  /// stopping at the end.
  void setLoop(bool on);
  void setMetronome(bool on);
  void setCountIn(bool on);
  void setRecordArmed(bool on);

  // Project.
  Future<List<String>> syncProject(project.ProjectSync sync);
  bool setChannelParams(int channelId, project.ChannelParamsDto params);
  void setCurrentPattern(int index);
  void setSwing(double swing);

  /// While [touched], the automation lane of [target] (a key such as
  /// `ch:3:vol`) stops writing its parameter, so a hand on the control
  /// wins; releasing it lets the lane take over again.
  void touchAutomation(String target, bool touched);
  void noteOn(int channelId, int key, double velocity);
  void noteOff(int channelId, int key);
  void allNotesOff();

  // Samples.
  List<samples.SampleInfo> builtinSounds();
  Future<samples.SampleInfo> loadSample(String path);
  samples.SampleInfo? sampleInfo(String id);
  Future<Float32List> samplePeaks(String id, int buckets);

  /// Frames per min/max pair of each waveform detail level, finest first.
  List<int> peakLevelSizes();

  /// One waveform detail level (min/max pairs); empty if unknown.
  Future<Float32List> samplePeakLevel(String id, int level);

  /// Renders a time-stretched variant (`fx:…`) that a sync reported
  /// missing; the next sync plays it.
  Future<void> prepareAudioVariant(String id);

  // Browser preview: straight to the output, after the master.

  /// Plays [source] (a bank id or the path of an audio file) from its
  /// start, replacing what previews now; a newer call or [previewStop]
  /// wins over one still decoding. Throws [EngineException] when the
  /// file cannot be read. Files longer than three minutes preview their
  /// beginning (id `preview:<path>`).
  // ---- analysis (offline, on a worker thread of the engine) ----

  /// Tempo, key, chords, loudness and clipping of loaded sample [sampleId].
  Future<analysis.AudioAnalysis> analyze(String sampleId);

  /// Rebuilds the clipped stretches of [sampleId] into a new WAV at
  /// [outPath], scaled to [targetPeakDb] (−1 dBFS when null).
  Future<analysis.ClipRepairReport> repairClipping(String sampleId, String outPath, {double? targetPeakDb});

  /// Notes heard in [sampleId]: [mode] 0 one voice, 1 chords, 2 drums.
  Future<List<analysis.TranscribedNote>> transcribe(String sampleId, int mode);

  /// Splits [sampleId] into stems (codes: 0 vocals, 1 drums, 2 bass,
  /// 3 other, 4 kick, 5 snare, 6 hi-hat) written into [outDir].
  Future<List<analysis.StemFile>> separate(String sampleId, String outDir, List<int> stems);

  /// 0..1 of the separation running now.
  double separationProgress();
  void separationCancel();

  // ---- amp models ----

  /// Loads the .nam model at [path] into the amp modeler [effectId] (now or
  /// when it is made). Throws [EngineException] for a file it cannot run.
  Future<models.KilnModelInfo> kilnLoad(int effectId, String path);

  /// The amp modeler [effectId] goes back to its built-in amp.
  Future<void> kilnClear(int effectId);

  /// Average level (dB per FFT bin) of a loaded sample, or of a file, in
  /// the bands between [edgesHz].
  Future<List<double>> bandLevels(String sampleId, List<double> edgesHz);
  Future<List<double>> bandLevelsFile(String path, List<double> edgesHz);

  Future<samples.SampleInfo> previewSample(String source);
  void previewStop();

  /// Linear gain, 0–2.
  void previewSetGain(double gain);

  // Instruments (fast path; false = the engine needs a full sync).
  bool setTrioParams(int channelId, inst.TrioDto params);
  bool setOrbitParams(int channelId, inst.OrbitDto params);
  bool setKitPad(int channelId, int pad, inst.KitPadDto p);
  bool setSf2Program(int channelId, int bank, int preset);
  Future<inst.SoundFontInfo> loadSoundFont(String path);
  List<inst.Sf2PresetDto> soundFontPresets(String fontId);

  // MIDI input.
  Future<List<midi.MidiPort>> midiInputs();

  /// Opens a port; returns its display name.
  Future<String> midiOpen(String portId);
  Future<void> midiClose();
  String? midiOpenPort();

  /// Channel MIDI notes play on (null = UI only).
  void midiSetTarget(int? channelId);
  Stream<midi.MidiEvent> midiEvents();

  // Mixer. The engine follows the whole mixer on [syncMixer] (it keeps
  // effects that only moved); the setters are fast paths for knob moves.
  void syncMixer(mixer.MixerSync sync);
  void setInsertParams(int index, mixer.InsertParamsDto params);

  /// false = the route does not exist in the engine yet (sync instead).
  bool setRouteLevel(int from, int to, double level);

  /// false = the slot holds another effect in the engine (sync instead).
  bool setFxSlot(int insert, mixer.FxSlotDto slot);

  /// Live readouts of an effect (gain reduction, levels…).
  Float32List fxReadouts(int insert, int slotId);

  /// Latest [frames] frames (interleaved stereo) at an analyzer slot.
  Float32List fxScope(int insert, int slotId, int frames);

  /// Spectrum (dB at [points] log-spaced frequencies, 20 Hz–20 kHz).
  Future<mixer.SpectrumDto> fxSpectrum(int insert, int slotId, {int fftSize = 8192, int points = 256, int channel = 0});
  Future<mixer.PitchDto> fxPitch(int insert, int slotId);

  // Audio export (offline render on the engine's own thread).

  /// Starts rendering [job]; throws when another export runs or the job
  /// is invalid. Progress comes from [exportStatus].
  void exportStart(xport.ExportJob job);
  xport.ExportStatus exportStatus();
  void exportCancel();

  /// ffmpeg that can write MP3, if one is installed.
  Future<String?> findFfmpeg();

  // Plugins. A plugin that plays is named by the effect or the channel it
  // is in: `fx:<effect id>`, `ch:<channel id>`. Its settings are its own:
  // the project only stores them.

  /// Whether plugins can be used here at all.
  bool get pluginsSupported;

  /// Where plugins are installed on this system.
  List<String> pluginFolders();

  /// The plugin files under [folders].
  Future<List<plug.PluginFileDto>> findPlugins(List<String> folders);

  /// What is in a plugin file. It is opened by a process of its own, so a
  /// broken plugin does no harm; throws [EngineException] then.
  Future<List<plug.ScannedPlugin>> scanPlugin(String path);

  /// Where to note which plugin is being started, so that one that takes
  /// the app down is known the next time: returns the plugin that did.
  plug.PluginRefDto? configurePlugins(String folder);

  /// Plugins not to start, and those that are installed (a project may
  /// know one by another path).
  void setKnownPlugins(List<plug.PluginRefDto> blocked, List<plug.PluginRefDto> installed);

  List<plug.PluginView> pluginViews();
  Stream<plug.PluginEventDto> pluginEvents();
  void retryPlugin(String key);

  /// The settings of every plugin that runs, for saving.
  Future<Map<String, Uint8List>> pluginStates();

  /// Settings for the plugin that [key] gets with the next sync.
  void offerPluginState(String key, plug.PluginRefDto plugin, Uint8List state);

  /// The plugin that [to] gets with the next sync starts as [from] is now.
  void copyPluginState(String from, String to);

  /// Another project: plugins start anew with the next sync.
  void forgetPluginStates();

  Future<List<plug.PluginParam>> pluginParams(String key);
  Future<List<plug.PluginValue>> pluginValues(String key, List<int> ids);

  /// [value] of a parameter as the plugin writes it.
  Future<String?> pluginValueText(String key, int param, double value);
  Future<double?> pluginParseText(String key, int param, String text);
  void setPluginParam(String key, int param, double value);

  /// Opens the plugin's own window; throws [EngineException] if it cannot.
  Future<void> openPluginWindow(String key, {required String title, required bool dark, bool activate = true});
  void closePluginWindow(String key);
}

/// Status of an export that never started.
const idleExportStatus = xport.ExportStatus(
  phase: xport.ExportPhase.idle,
  progress: 0,
  files: [],
  seconds: 0,
  peakDb: 0,
  gainDb: 0,
  clipped: false,
  silent: false,
  skippedPlugins: [],
);

// The `audio` parameter of [EngineApi.setCapture] hides the import prefix.
void _setCapture(bool on, double? start, double? end) =>
    audio.audioSetCapture(audio: on, punchStart: start, punchEnd: end);

/// The engine that was built with this app, when the app is a bundle; null when
/// it is not (`flutter test`) or when the platform has its own place for it.
///
/// The bridge would look under the working folder first. That folder is
/// whatever the app was started from (the folder of a project opened from
/// Explorer, say), so it could hold an older engine, or one that is not ours.
@visibleForTesting
String? bundledEngine({String? executable, bool? windows, bool? linux}) {
  final exe = fs.file(executable ?? Platform.resolvedExecutable);
  final sep = Platform.pathSeparator;
  final String path;
  if (windows ?? Os.isWindows) {
    path = '${exe.parent.path}${sep}mm6_engine.dll';
  } else if (linux ?? Os.isLinux) {
    path = '${exe.parent.path}${sep}lib${sep}libmm6_engine.so';
  } else {
    return null;
  }
  return fs.file(path).existsSync() ? path : null;
}

class RustEngineApi implements EngineApi {
  RustEngineApi._(this.info, this.loadError);

  @override
  final EngineInfoData? info;
  @override
  final String? loadError;

  bool get _ok => info != null;

  /// In a browser the engine cannot see the page's files: the one at [path]
  /// is handed over before [use], and taken back after it (the engine keeps
  /// what it decoded). Bank ids and paths that do not exist go as they are.
  Future<T> _withFile<T>(String path, Future<T> Function() use) async {
    if (!onWeb || !_ok || web.webFileExists(path: path)) return use();
    final f = fs.file(path);
    if (!f.existsSync()) return use();
    web.webFilePut(path: path, bytes: await f.readAsBytes());
    try {
      return await use();
    } finally {
      web.webFileRemove(path: path);
    }
  }

  /// Loads the native library. Never throws: the UI stays usable and shows
  /// the error if the engine is missing. [library] names another one (tests).
  static Future<EngineApi> load({String? library}) async {
    try {
      // A browser loads the engine from `pkg/` next to the page.
      final bundled = onWeb ? null : library ?? bundledEngine();
      await RustLib.init(externalLibrary: bundled == null ? null : openEngineLibrary(bundled));
      final i = rust.engineInfo();
      return RustEngineApi._(EngineInfoData(name: i.name, version: i.version, ppq: i.ppq), null);
    } catch (e) {
      return FakeEngineApi(info: null, loadError: e.toString(), running: false);
    }
  }

  @override
  Future<List<audio.AudioDevice>> audioDevices() => audio.audioDevices();
  @override
  Future<audio.AudioStatus> audioStart({String? deviceId, int? bufferSize}) async {
    // A browser: the page's audio context comes first (see web_audio.dart).
    await prepareWebAudio();
    return audio.audioStart(deviceId: deviceId, bufferSize: bufferSize);
  }

  @override
  Future<audio.AudioStatus> audioStop() => audio.audioStop();
  @override
  audio.AudioStatus audioStatus() => audio.audioStatus();

  @override
  Future<List<audio.AudioDevice>> audioInputDevices() => audio.audioInputDevices();
  @override
  Future<audio.AudioInputStatus> audioInputOpen(String? deviceId) => audio.audioInputOpen(deviceId: deviceId);
  @override
  Future<audio.AudioInputStatus> audioInputClose() => audio.audioInputClose();
  @override
  audio.AudioInputStatus audioInputStatus() => audio.audioInputStatus();
  @override
  void setInsertInput(int index, int left, int right, {required bool monitor, required bool arm}) {
    if (_ok) audio.audioSetInsertInput(index: index, left: left, right: right, monitor: monitor, arm: arm);
  }

  @override
  void setCapture({required bool audio, double? punchStart, double? punchEnd}) {
    if (_ok) _setCapture(audio, punchStart, punchEnd);
  }

  @override
  void recorderConfigure(String folder, String prefix) {
    if (_ok) audio.recorderConfigure(folder: folder, prefix: prefix);
  }

  @override
  List<audio.RecordedTake> recorderTake() => _ok ? audio.recorderTake() : const [];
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
  void setLoop(bool on) => transport.transportSetLoop(on_: on);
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
  void touchAutomation(String target, bool touched) {
    if (_ok) project.touchAutomation(target: target, touched: touched);
  }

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
  Future<samples.SampleInfo> loadSample(String path) => _withFile(path, () => samples.loadSample(path: path));
  @override
  samples.SampleInfo? sampleInfo(String id) => samples.sampleInfo(id: id);
  @override
  Future<Float32List> samplePeaks(String id, int buckets) => samples.samplePeaks(id: id, buckets: buckets);
  @override
  List<int> peakLevelSizes() => _ok ? samples.peakLevelSizes().toList() : FakeEngineApi.peakLevels;
  @override
  Future<Float32List> samplePeakLevel(String id, int level) => samples.samplePeakLevel(id: id, level: level);
  @override
  Future<void> prepareAudioVariant(String id) => samples.prepareAudioVariant(id: id);

  Future<T> _analysis<T>(Future<T> Function() f) async {
    if (!_ok) throw const EngineException('engine');
    try {
      return await f();
    } on AnyhowException catch (e) {
      throw EngineException(e.message);
    }
  }

  @override
  Future<analysis.AudioAnalysis> analyze(String sampleId) => _analysis(() => analysis.analyze(id: sampleId));
  @override
  Future<analysis.ClipRepairReport> repairClipping(String sampleId, String outPath, {double? targetPeakDb}) =>
      _analysis(() => analysis.repairClipping(id: sampleId, outPath: outPath, targetPeakDb: targetPeakDb));
  @override
  Future<List<analysis.TranscribedNote>> transcribe(String sampleId, int mode) =>
      _analysis(() => analysis.transcribe(id: sampleId, mode: mode));
  @override
  Future<List<analysis.StemFile>> separate(String sampleId, String outDir, List<int> stems) =>
      _analysis(() => analysis.separate(id: sampleId, outDir: outDir, stems: Uint8List.fromList(stems)));
  @override
  double separationProgress() => _ok ? analysis.separationProgress() : 0;
  @override
  void separationCancel() {
    if (_ok) analysis.separationCancel();
  }

  @override
  Future<models.KilnModelInfo> kilnLoad(int effectId, String path) =>
      _analysis(() => _withFile(path, () => models.kilnLoad(effectId: effectId, path: path)));
  @override
  Future<void> kilnClear(int effectId) async {
    if (_ok) await models.kilnClear(effectId: effectId);
  }

  @override
  Future<List<double>> bandLevels(String sampleId, List<double> edgesHz) =>
      _analysis(() async => List<double>.from(await models.bandLevels(id: sampleId, edgesHz: edgesHz)));
  @override
  Future<List<double>> bandLevelsFile(String path, List<double> edgesHz) => _analysis(
    () => _withFile(path, () async => List<double>.from(await models.bandLevelsFile(path: path, edgesHz: edgesHz))),
  );

  @override
  Future<samples.SampleInfo> previewSample(String source) async {
    try {
      return await _withFile(source, () => samples.previewSample(source: source));
    } on AnyhowException catch (e) {
      throw EngineException(e.message);
    }
  }

  @override
  void previewStop() {
    if (_ok) samples.previewStop();
  }

  @override
  void previewSetGain(double gain) {
    if (_ok) samples.previewSetGain(gain: gain);
  }

  @override
  bool setTrioParams(int channelId, inst.TrioDto params) => inst.setTrioParams(channelId: channelId, params: params);
  @override
  bool setOrbitParams(int channelId, inst.OrbitDto params) => inst.setOrbitParams(channelId: channelId, params: params);
  @override
  bool setKitPad(int channelId, int pad, inst.KitPadDto p) => inst.setKitPad(
    channelId: channelId,
    pad: pad,
    tune: p.tune,
    decay: p.decay,
    level: p.level,
    pan: p.pan,
    choke: p.choke,
  );
  @override
  bool setSf2Program(int channelId, int bank, int preset) =>
      inst.setSf2Program(channelId: channelId, bank: bank, preset: preset);
  @override
  Future<inst.SoundFontInfo> loadSoundFont(String path) => _withFile(path, () => inst.loadSoundfont(path: path));
  @override
  List<inst.Sf2PresetDto> soundFontPresets(String fontId) => inst.soundfontPresets(fontId: fontId);

  @override
  Future<List<midi.MidiPort>> midiInputs() => !_ok
      ? Future.value(const [])
      : onWeb
      ? webMidiInputs()
      : midi.midiInputs();
  @override
  Future<String> midiOpen(String portId) async {
    // A web page opens the port; the engine only keeps its id.
    if (!onWeb) return midi.midiOpen(portId: portId);
    final name = await webMidiOpen(portId);
    await midi.midiOpen(portId: portId);
    return name;
  }

  @override
  Future<void> midiClose() {
    webMidiClose();
    return _ok ? midi.midiClose() : Future.value();
  }

  @override
  String? midiOpenPort() => _ok ? midi.midiOpenPort() : null;
  @override
  void midiSetTarget(int? channelId) {
    if (_ok) midi.midiSetTarget(channelId: channelId);
  }

  Stream<midi.MidiEvent>? _midi;
  @override
  Stream<midi.MidiEvent> midiEvents() => _ok ? (_midi ??= midi.midiStream().asBroadcastStream()) : const Stream.empty();

  @override
  void syncMixer(mixer.MixerSync sync) {
    if (_ok) mixer.syncMixer(sync_: sync);
  }

  @override
  void setInsertParams(int index, mixer.InsertParamsDto params) {
    if (_ok) mixer.setInsertParams(index: index, params: params);
  }

  @override
  bool setRouteLevel(int from, int to, double level) => _ok && mixer.setRouteLevel(from: from, to: to, level: level);
  @override
  bool setFxSlot(int insert, mixer.FxSlotDto slot) => _ok && mixer.setFxSlot(insert: insert, slot: slot);
  @override
  Float32List fxReadouts(int insert, int slotId) =>
      _ok ? mixer.fxReadouts(insert: insert, slotId: slotId) : Float32List(0);
  @override
  Float32List fxScope(int insert, int slotId, int frames) =>
      _ok ? mixer.fxScope(insert: insert, slotId: slotId, frames: frames) : Float32List(0);
  @override
  Future<mixer.SpectrumDto> fxSpectrum(
    int insert,
    int slotId, {
    int fftSize = 8192,
    int points = 256,
    int channel = 0,
  }) => _ok
      ? mixer.fxSpectrum(insert: insert, slotId: slotId, fftSize: fftSize, points: points, channel: channel)
      : Future.value(FakeEngineApi.silentSpectrum(points));
  @override
  Future<mixer.PitchDto> fxPitch(int insert, int slotId) => _ok
      ? mixer.fxPitch(insert: insert, slotId: slotId)
      : Future.value(const mixer.PitchDto(hz: 0, clarity: 0, level: 0));

  @override
  void exportStart(xport.ExportJob job) {
    if (!_ok) throw const EngineException('engine not loaded');
    try {
      xport.exportStart(job: job);
    } on AnyhowException catch (e) {
      throw EngineException(e.message);
    }
  }

  @override
  xport.ExportStatus exportStatus() {
    if (!_ok) return idleExportStatus;
    final s = xport.exportStatus();
    if (onWeb && s.phase == xport.ExportPhase.done) _takeExported(s.files);
    return s;
  }

  /// In a browser the engine writes into its own memory; the files move to
  /// the page's once the export is done.
  void _takeExported(List<String> files) {
    for (final path in files) {
      final bytes = web.webFileTake(path: path);
      if (bytes == null) continue;
      final f = fs.file(path);
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(bytes);
    }
  }

  @override
  void exportCancel() {
    if (_ok) xport.exportCancel();
  }

  @override
  Future<String?> findFfmpeg() => _ok ? xport.exportFindFfmpeg() : Future.value(null);

  @override
  late final bool pluginsSupported = !onWeb && _ok && plug.pluginsSupported();
  @override
  List<String> pluginFolders() => _ok ? plug.pluginFolders() : const [];
  @override
  Future<List<plug.PluginFileDto>> findPlugins(List<String> folders) =>
      _ok ? plug.findPlugins(folders: folders) : Future.value(const []);

  static Future<T> _said<T>(Future<T> call) async {
    try {
      return await call;
    } on AnyhowException catch (e) {
      throw EngineException(e.message);
    }
  }

  @override
  Future<List<plug.ScannedPlugin>> scanPlugin(String path) => _said(plug.scanPlugin(path: path));
  @override
  plug.PluginRefDto? configurePlugins(String folder) => _ok ? plug.configurePlugins(folder: folder) : null;
  @override
  void setKnownPlugins(List<plug.PluginRefDto> blocked, List<plug.PluginRefDto> installed) {
    if (_ok) plug.setKnownPlugins(blocked: blocked, installed: installed);
  }

  @override
  List<plug.PluginView> pluginViews() => _ok ? plug.pluginViews() : const [];
  Stream<plug.PluginEventDto>? _plugins;
  @override
  Stream<plug.PluginEventDto> pluginEvents() =>
      _ok ? (_plugins ??= plug.pluginEvents().asBroadcastStream()) : const Stream.empty();
  @override
  void retryPlugin(String key) => plug.retryPlugin(key: key);
  @override
  Future<Map<String, Uint8List>> pluginStates() async =>
      _ok ? {for (final s in await plug.pluginStates()) s.key: s.state} : const {};
  @override
  void offerPluginState(String key, plug.PluginRefDto plugin, Uint8List state) {
    if (_ok) plug.offerPluginState(key: key, plugin: plugin, state: state);
  }

  @override
  void copyPluginState(String from, String to) {
    if (_ok) plug.copyPluginState(from: from, to: to);
  }

  @override
  void forgetPluginStates() {
    if (_ok) plug.forgetPluginStates();
  }

  @override
  Future<List<plug.PluginParam>> pluginParams(String key) => _said(plug.pluginParams(key: key));
  @override
  Future<List<plug.PluginValue>> pluginValues(String key, List<int> ids) =>
      _said(plug.pluginValues(key: key, ids: Uint32List.fromList(ids)));
  @override
  Future<String?> pluginValueText(String key, int param, double value) =>
      plug.pluginValueText(key: key, param: param, value: value);
  @override
  Future<double?> pluginParseText(String key, int param, String text) =>
      plug.pluginParseText(key: key, param: param, text: text);
  @override
  void setPluginParam(String key, int param, double value) {
    if (_ok) plug.setPluginParam(key: key, param: param, value: value);
  }

  @override
  Future<void> openPluginWindow(String key, {required String title, required bool dark, bool activate = true}) =>
      _said(plug.openPluginWindow(key: key, title: title, dark: dark, activate: activate));
  @override
  void closePluginWindow(String key) {
    if (_ok) plug.closePluginWindow(key: key);
  }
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

  /// A telemetry frame for tests.
  static audio.TelemetryFrame frame(
    double ticks, {
    bool playing = true,
    bool countIn = false,
    bool recording = false,
    int takesReady = 0,
    Float32List? meters,
    Float32List? inputPeaks,
    double inputLatency = -1,
    double outputLatency = -1,
    double previewPosition = -1,
  }) => audio.TelemetryFrame(
    positionTicks: ticks,
    playing: playing,
    countIn: countIn,
    cpuLoad: 0,
    voices: 0,
    meters: meters ?? Float32List(0),
    recording: recording,
    inputLatency: inputLatency,
    outputLatency: outputLatency,
    inputPeaks: inputPeaks ?? Float32List(0),
    takesReady: takesReady,
    previewPosition: previewPosition,
  );

  // Input: a two-channel test interface.
  static const fakeInput = audio.AudioDevice(
    id: 'fake:in',
    name: 'Test Input',
    isDefault: true,
    defaultSampleRate: 48000,
    channels: 2,
    bufferMin: null,
    bufferMax: null,
  );

  /// The input asked for (null = closed; '' = system default) and whether
  /// opening it fails.
  String? inputWanted;
  String? inputError;

  /// Insert → (left, right, monitor, arm) as last sent.
  final Map<int, (int, int, bool, bool)> insertInputs = {};
  ({bool audio, double? punchStart, double? punchEnd}) capture = (audio: true, punchStart: null, punchEnd: null);
  (String, String)? recorderConfig;

  /// Recordings [recorderTake] hands out next.
  final List<audio.RecordedTake> pendingTakes = [];

  audio.AudioInputStatus get _inputStatus {
    final open = inputWanted != null && running && inputError == null;
    return audio.AudioInputStatus(
      open: open,
      deviceId: open ? fakeInput.id : (inputWanted?.isEmpty ?? true ? null : inputWanted),
      deviceName: open ? fakeInput.name : null,
      sampleRate: open ? 48000 : 0,
      channels: open ? fakeInput.channels : 0,
      error: inputWanted != null ? inputError : null,
    );
  }

  @override
  Future<List<audio.AudioDevice>> audioInputDevices() async => [fakeInput];
  @override
  Future<audio.AudioInputStatus> audioInputOpen(String? deviceId) async {
    calls.add('inputOpen:${deviceId ?? ''}');
    inputWanted = deviceId ?? '';
    return _inputStatus;
  }

  @override
  Future<audio.AudioInputStatus> audioInputClose() async {
    calls.add('inputClose');
    inputWanted = null;
    return _inputStatus;
  }

  @override
  audio.AudioInputStatus audioInputStatus() => _inputStatus;
  @override
  void setInsertInput(int index, int left, int right, {required bool monitor, required bool arm}) {
    calls.add('insertInput:$index:$left:$right:$monitor:$arm');
    insertInputs[index] = (left, right, monitor, arm);
  }

  @override
  void setCapture({required bool audio, double? punchStart, double? punchEnd}) {
    calls.add('capture:$audio:$punchStart:$punchEnd');
    capture = (audio: audio, punchStart: punchStart, punchEnd: punchEnd);
  }

  @override
  void recorderConfigure(String folder, String prefix) {
    calls.add('recorderConfigure');
    recorderConfig = (folder, prefix);
  }

  @override
  List<audio.RecordedTake> recorderTake() {
    final t = [...pendingTakes];
    pendingTakes.clear();
    return t;
  }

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
  void setTempo(double bpm) {
    calls.add('tempo:$bpm');
    tempo = bpm;
  }

  /// Last tempo set (stretched variants depend on it).
  double tempo = 130;
  @override
  void setSignature(int numerator, int denominator) => calls.add('signature:$numerator/$denominator');
  @override
  void setSongMode(bool on) => calls.add('songMode:$on');
  @override
  void setLoop(bool on) => calls.add('loop:$on');
  @override
  void setMetronome(bool on) => calls.add('metronome:$on');
  @override
  void setCountIn(bool on) => calls.add('countIn:$on');
  @override
  void setRecordArmed(bool on) => calls.add('recordArmed:$on');

  /// Completes project syncs; null = at once.
  Completer<void>? syncGate;

  @override
  Future<List<String>> syncProject(project.ProjectSync sync) async {
    calls.add('sync');
    lastSync = sync;
    final gate = syncGate;
    if (gate != null) await gate.future;
    // Like the real engine: SoundFonts and audio files must be loaded, and
    // stretched variants rendered, before a sync plays them.
    return {
      for (final c in sync.channels)
        if (c.instrument.sf2 case final sf2? when !loadedFonts.contains(sf2.fontId)) sf2.fontId,
      for (final a in sync.arrangement.audioClips)
        if (sampleInfo(a.sampleId) == null)
          a.sampleId
        else if (variantId(a, tempo) case final v? when !preparedVariants.contains(v))
          v,
    }.toList()..sort();
  }

  /// The `fx:…` variant an audio clip needs at [tempo] (null = the source
  /// itself), computed like the engine does.
  static String? variantId(project.AudioClipSync a, double tempo) {
    final r = math.pow(2, a.pitch / 12).toDouble();
    final lock = a.sourceBpm > 0 ? a.sourceBpm / tempo : 1.0;
    final q = (a.ratio * lock).clamp(0.25, 4.0);
    final f = switch (a.mode) {
      1 => 1.0,
      2 => q * r,
      _ => r,
    };
    final quantized = (f.clamp(0.1, 10.0) * 1e5).round() / 1e5;
    if ((quantized - 1).abs() < 1e-5) return null;
    return 'fx:${quantized.toStringAsFixed(5)}:${a.sampleId}';
  }

  /// Variants rendered through [prepareAudioVariant].
  final Set<String> preparedVariants = {};

  /// Makes [prepareAudioVariant] fail.
  bool failVariants = false;

  /// Completes variant renders; null = at once.
  Completer<void>? variantGate;

  @override
  Future<void> prepareAudioVariant(String id) async {
    calls.add('prepare:$id');
    final gate = variantGate;
    if (gate != null) await gate.future;
    if (failVariants) throw StateError('cannot render $id');
    preparedVariants.add(id);
  }

  static const peakLevels = [32, 128, 512, 2048, 8192];

  @override
  List<int> peakLevelSizes() => peakLevels;

  @override
  Future<Float32List> samplePeakLevel(String id, int level) async {
    calls.add('peaks:$id:$level');
    final info = sampleInfo(id);
    if (info == null || level < 0 || level >= peakLevels.length) return Float32List(0);
    final per = peakLevels[level];
    final pairs = (info.frames.toInt() + per - 1) ~/ per;
    final out = Float32List(pairs * 2);
    for (var i = 0; i < pairs; i++) {
      // Hits every half second that decay, with some texture.
      final t = i * per / info.sampleRate;
      final env = 0.85 * math.exp(-(t % 0.5) / 0.12) * (0.75 + 0.25 * math.sin(t * 91).abs()) + 0.04;
      out[i * 2] = -env;
      out[i * 2 + 1] = env * 0.92;
    }
    return out;
  }

  /// SoundFont ids loaded through [loadSoundFont].
  final Set<String> loadedFonts = {};

  /// Makes [loadSoundFont] fail (a missing or broken file).
  bool failFonts = false;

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

  /// Automation lanes the user holds.
  final Set<String> touchedLanes = {};
  @override
  void touchAutomation(String target, bool touched) {
    calls.add('touch:$target:$touched');
    touched ? touchedLanes.add(target) : touchedLanes.remove(target);
  }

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
      frames: BigInt.from((44100 * loadedSeconds).round()),
      durationSecs: loadedSeconds,
      rootKey: 60,
      builtin: false,
    );
  }

  final Map<String, samples.SampleInfo> loaded = {};

  /// Length of the files [loadSample] pretends to load.
  double loadedSeconds = 1;

  final Map<int, Object> synthUpdates = {};
  final StreamController<midi.MidiEvent> midiController = StreamController.broadcast();
  List<midi.MidiPort> midiPorts = const [midi.MidiPort(id: 'fake:midi', name: 'Test Keys')];
  String? openMidiPort;
  int? midiTarget;

  /// Presets the fake SoundFont reports.
  static const fakePresets = [
    inst.Sf2PresetDto(bank: 0, preset: 0, name: 'Grand Piano'),
    inst.Sf2PresetDto(bank: 0, preset: 33, name: 'Finger Bass'),
    inst.Sf2PresetDto(bank: 128, preset: 0, name: 'Standard Kit'),
  ];

  @override
  samples.SampleInfo? sampleInfo(String id) {
    for (final b in builtins) {
      if (b.id == id) return b;
    }
    return loaded[id];
  }

  @override
  bool setTrioParams(int channelId, inst.TrioDto params) {
    calls.add('trio:$channelId');
    synthUpdates[channelId] = params;
    return true;
  }

  @override
  bool setOrbitParams(int channelId, inst.OrbitDto params) {
    calls.add('orbit:$channelId');
    synthUpdates[channelId] = params;
    return true;
  }

  @override
  bool setKitPad(int channelId, int pad, inst.KitPadDto p) {
    calls.add('pad:$channelId:$pad');
    synthUpdates[channelId] = p;
    return true;
  }

  @override
  bool setSf2Program(int channelId, int bank, int preset) {
    calls.add('program:$channelId:$bank:$preset');
    return true;
  }

  @override
  Future<inst.SoundFontInfo> loadSoundFont(String path) async {
    calls.add('font:$path');
    if (failFonts) throw StateError('not a SoundFont: $path');
    loadedFonts.add('sf2:$path');
    return inst.SoundFontInfo(id: 'sf2:$path', presets: fakePresets);
  }

  @override
  List<inst.Sf2PresetDto> soundFontPresets(String fontId) => fakePresets;

  @override
  Future<List<midi.MidiPort>> midiInputs() async => midiPorts;
  @override
  Future<String> midiOpen(String portId) async {
    calls.add('midiOpen:$portId');
    openMidiPort = portId;
    return midiPorts
        .firstWhere(
          (p) => p.id == portId,
          orElse: () => midi.MidiPort(id: portId, name: portId),
        )
        .name;
  }

  @override
  Future<void> midiClose() async {
    calls.add('midiClose');
    openMidiPort = null;
  }

  @override
  String? midiOpenPort() => openMidiPort;
  @override
  void midiSetTarget(int? channelId) {
    midiTarget = channelId;
    calls.add('midiTarget:$channelId');
  }

  @override
  Stream<midi.MidiEvent> midiEvents() => midiController.stream;

  /// Last mixer sync, and insert params / slots sent by the fast paths.
  mixer.MixerSync? lastMixer;
  final Map<int, mixer.InsertParamsDto> insertUpdates = {};
  final Map<(int, int), double> routeUpdates = {};
  final Map<(int, int), mixer.FxSlotDto> slotUpdates = {};

  /// Readouts and scope data the fake effects report.
  Float32List readouts = Float32List(8);
  Float32List scope = Float32List(0);

  /// What the fake pitch detector hears.
  mixer.PitchDto pitch = const mixer.PitchDto(hz: 0, clarity: 0, level: 0);

  /// dB per point the fake analyzer returns (null = silence).
  double Function(int point, int points)? spectrumShape;

  static mixer.SpectrumDto silentSpectrum(int points) =>
      mixer.SpectrumDto(sampleRate: 48000, db: Float32List(points)..fillRange(0, points, -160));

  bool _routeExists(int from, int to) =>
      lastMixer != null && from < lastMixer!.inserts.length && lastMixer!.inserts[from].routes.any((r) => r.to == to);

  bool _slotHolds(int insert, mixer.FxSlotDto s) =>
      lastMixer != null &&
      insert < lastMixer!.inserts.length &&
      lastMixer!.inserts[insert].slots.any((x) => x.slot == s.slot && x.id == s.id && x.kind == s.kind);

  @override
  void syncMixer(mixer.MixerSync sync) {
    calls.add('mixer');
    lastMixer = sync;
  }

  @override
  void setInsertParams(int index, mixer.InsertParamsDto params) {
    calls.add('insert:$index');
    insertUpdates[index] = params;
  }

  @override
  bool setRouteLevel(int from, int to, double level) {
    if (!_routeExists(from, to)) return false;
    calls.add('route:$from:$to');
    routeUpdates[(from, to)] = level;
    return true;
  }

  @override
  bool setFxSlot(int insert, mixer.FxSlotDto slot) {
    if (!_slotHolds(insert, slot)) return false;
    calls.add('fx:$insert:${slot.slot}');
    slotUpdates[(insert, slot.slot)] = slot;
    return true;
  }

  @override
  Float32List fxReadouts(int insert, int slotId) => readouts;
  @override
  Float32List fxScope(int insert, int slotId, int frames) => scope;
  @override
  Future<mixer.SpectrumDto> fxSpectrum(
    int insert,
    int slotId, {
    int fftSize = 8192,
    int points = 256,
    int channel = 0,
  }) {
    final shape = spectrumShape;
    if (shape == null) return Future.value(silentSpectrum(points));
    return Future.value(
      mixer.SpectrumDto(
        sampleRate: 48000,
        db: Float32List.fromList([for (var i = 0; i < points; i++) shape(i, points)]),
      ),
    );
  }

  @override
  Future<mixer.PitchDto> fxPitch(int insert, int slotId) => Future.value(pitch);

  /// Export: every job started, the status handed out next (tests move it
  /// along), what starting throws, and the ffmpeg found.
  final List<xport.ExportJob> exportJobs = [];
  xport.ExportStatus exportStatusValue = idleExportStatus;
  Object? exportStartError;
  String? ffmpeg;
  int exportCancels = 0;

  @override
  void exportStart(xport.ExportJob job) {
    calls.add('exportStart');
    if (exportStartError != null) throw exportStartError!;
    exportJobs.add(job);
    exportStatusValue = const xport.ExportStatus(
      phase: xport.ExportPhase.rendering,
      progress: 0,
      files: [],
      seconds: 0,
      peakDb: 0,
      gainDb: 0,
      clipped: false,
      silent: false,
      skippedPlugins: [],
    );
  }

  @override
  xport.ExportStatus exportStatus() => exportStatusValue;
  @override
  void exportCancel() {
    calls.add('exportCancel');
    exportCancels++;
  }

  @override
  Future<String?> findFfmpeg() => Future.value(ffmpeg);

  /// What the fake plugins are made of: files and what is in them (a file
  /// that is not here cannot be scanned), the parameters of those that
  /// run, and who asked for what.
  @override
  bool pluginsSupported = true;
  Map<String, List<plug.ScannedPlugin>> pluginFiles = {};

  /// Plugins by the name of their file, wherever on the disk it is (an
  /// empty list: it cannot be read).
  Map<String, List<plug.ScannedPlugin>> pluginsOnDisk = {};
  List<plug.PluginParam> pluginParamList = const [];
  final Map<String, Map<int, double>> pluginValueMap = {};
  List<plug.PluginView> pluginViewList = const [];
  final StreamController<plug.PluginEventDto> pluginController = StreamController.broadcast();
  Map<String, Uint8List> pluginStateMap = {};

  /// The plugin that took the app down last time.
  plug.PluginRefDto? pluginGuard;
  List<plug.PluginRefDto> blockedPlugins = const [];
  List<plug.PluginRefDto> installedPlugins = const [];

  /// Calls about plugins, apart from [calls].
  final List<String> pluginCalls = [];

  /// Why [openPluginWindow] fails (null: it does not).
  String? pluginWindowError;

  /// Puts [views] on the board and says so.
  void showPlugins(List<plug.PluginView> views) {
    final keys = {for (final v in pluginViewList) v.key, for (final v in views) v.key};
    pluginViewList = views;
    for (final k in keys) {
      pluginController.add(plug.PluginEventDto(key: k, kind: plug.PluginEventKind.view, param: 0, value: 0));
    }
  }

  @override
  List<String> pluginFolders() => const [r'C:\Plugins'];
  @override
  Future<List<plug.PluginFileDto>> findPlugins(List<String> folders) async {
    pluginCalls.add('find:${folders.join('|')}');
    return [
      for (final f in pluginFiles.keys)
        if (folders.any(f.startsWith))
          plug.PluginFileDto(
            format: 'clap',
            path: f,
            size: PlatformInt64Util.from(1000),
            modified: PlatformInt64Util.from(1),
          ),
      if (pluginsOnDisk.isNotEmpty)
        for (final folder in folders)
          for (final f in [
            folder,
            if (fs.directory(folder).existsSync())
              for (final e in fs.directory(folder).listSync(recursive: true)) e.path,
          ])
            if (pluginsOnDisk.containsKey(p.basename(f)) && fs.typeSync(f) != FileSystemEntityType.notFound)
              plug.PluginFileDto(
                format: switch (p.extension(f).toLowerCase()) {
                  '.dll' => 'vst2',
                  final x => x.substring(1),
                },
                path: f,
                size: PlatformInt64Util.from(1000),
                modified: PlatformInt64Util.from(1),
              ),
    ];
  }

  @override
  Future<List<plug.ScannedPlugin>> scanPlugin(String path) async {
    pluginCalls.add('scan:$path');
    final found = pluginFiles[path] ?? pluginsOnDisk[p.basename(path)] ?? const [];
    if (found.isEmpty) throw const EngineException('it crashed');
    return found;
  }

  @override
  plug.PluginRefDto? configurePlugins(String folder) {
    final g = pluginGuard;
    pluginGuard = null;
    return g;
  }

  @override
  void setKnownPlugins(List<plug.PluginRefDto> blocked, List<plug.PluginRefDto> installed) {
    blockedPlugins = blocked;
    installedPlugins = installed;
  }

  @override
  List<plug.PluginView> pluginViews() => pluginViewList;
  @override
  Stream<plug.PluginEventDto> pluginEvents() => pluginController.stream;
  @override
  void retryPlugin(String key) => pluginCalls.add('retry:$key');
  @override
  Future<Map<String, Uint8List>> pluginStates() async => pluginStateMap;
  @override
  void offerPluginState(String key, plug.PluginRefDto plugin, Uint8List state) =>
      pluginCalls.add('offer:$key:${plugin.id}:${state.join(',')}');
  @override
  void copyPluginState(String from, String to) => pluginCalls.add('copy:$from:$to');
  @override
  void forgetPluginStates() => pluginCalls.add('forget');

  @override
  Future<List<plug.PluginParam>> pluginParams(String key) async => pluginParamList;
  @override
  Future<List<plug.PluginValue>> pluginValues(String key, List<int> ids) async => [
    for (final p in pluginParamList)
      if (ids.contains(p.id))
        if (pluginValueMap[key]?[p.id] ?? p.defaultValue case final v)
          plug.PluginValue(id: p.id, value: v, text: pluginText(p.id, v)),
  ];

  /// How the plugins write a value of a parameter.
  String Function(int param, double value) pluginText = (_, v) => v.toStringAsFixed(2);
  @override
  Future<String?> pluginValueText(String key, int param, double value) async => pluginText(param, value);
  @override
  Future<double?> pluginParseText(String key, int param, String text) async => double.tryParse(text);
  @override
  void setPluginParam(String key, int param, double value) {
    pluginCalls.add('set:$key:$param:${value.toStringAsFixed(3)}');
    pluginValueMap.putIfAbsent(key, () => {})[param] = value;
  }

  @override
  Future<void> openPluginWindow(String key, {required String title, required bool dark, bool activate = true}) async {
    pluginCalls.add('window:$key:$title');
    if (pluginWindowError case final e?) throw EngineException(e);
  }

  @override
  void closePluginWindow(String key) => pluginCalls.add('close:$key');

  /// What [analyze] answers (a 120 BPM A minor song by default).
  analysis.AudioAnalysis analysisResult = analysis.AudioAnalysis(
    durationSec: 8,
    bpm: 120,
    bpmConfidence: 0.9,
    firstBeatSec: 0,
    keyRoot: 9,
    keyMinor: true,
    keyConfidence: 0.8,
    key2Root: 0,
    key2Minor: false,
    chords: const [
      analysis.ChordSpan(startSec: 0, endSec: 2, root: 9, quality: 2, name: 'Am'),
      analysis.ChordSpan(startSec: 2, endSec: 4, root: 5, quality: 1, name: 'F'),
      analysis.ChordSpan(startSec: 4, endSec: 6, root: 0, quality: 1, name: 'C'),
      analysis.ChordSpan(startSec: 6, endSec: 8, root: 7, quality: 1, name: 'G'),
    ],
    peakDb: -0.1,
    truePeakDb: 0.4,
    rmsDb: -14,
    lufs: -11,
    clippedSamples: BigInt.zero,
    clipRegions: const [],
  );

  /// What [transcribe] answers.
  List<analysis.TranscribedNote> transcribed = const [
    analysis.TranscribedNote(startSec: 0, lengthSec: 0.5, key: 57, velocity: 0.8),
    analysis.TranscribedNote(startSec: 0.5, lengthSec: 0.5, key: 60, velocity: 0.7),
  ];

  /// Analysis calls, in order (`analyze:<id>`, `separate:<id>:<stems>` …).
  final List<String> analysisCalls = [];

  @override
  Future<analysis.AudioAnalysis> analyze(String sampleId) async {
    analysisCalls.add('analyze:$sampleId');
    return analysisResult;
  }

  @override
  Future<analysis.ClipRepairReport> repairClipping(String sampleId, String outPath, {double? targetPeakDb}) async {
    analysisCalls.add('repair:$sampleId');
    return analysis.ClipRepairReport(
      repairedSamples: BigInt.from(120),
      regions: 3,
      gainDb: -1.2,
      newPeakDb: targetPeakDb ?? -1,
      path: outPath,
    );
  }

  @override
  Future<List<analysis.TranscribedNote>> transcribe(String sampleId, int mode) async {
    analysisCalls.add('transcribe:$sampleId:$mode');
    return transcribed;
  }

  @override
  Future<List<analysis.StemFile>> separate(String sampleId, String outDir, List<int> stems) async {
    analysisCalls.add('separate:$sampleId:${stems.join(',')}');
    const names = ['Vocals', 'Drums', 'Bass', 'Other', 'Kick', 'Snare', 'Hi-hat'];
    return [for (final k in stems) analysis.StemFile(kind: k, path: '$outDir/stem - ${names[k]}.wav', peakDb: -6)];
  }

  @override
  double separationProgress() => 0;

  @override
  void separationCancel() => analysisCalls.add('cancel');

  /// Model files that fail to load.
  final Set<String> kilnFailures = {};

  /// Amp model calls, in order (`load:<id>:<path>`, `clear:<id>`).
  final List<String> kilnCalls = [];

  /// Band levels returned by path or sample id; others are flat at -40 dB.
  final Map<String, List<double>> bands = {};

  @override
  Future<models.KilnModelInfo> kilnLoad(int effectId, String path) async {
    kilnCalls.add('load:$effectId:$path');
    if (kilnFailures.contains(path)) throw const EngineException('not a model file');
    return models.KilnModelInfo(
      name: p.basenameWithoutExtension(path),
      architecture: 'WaveNet',
      sampleRate: 48000,
      resampled: false,
      params: BigInt.from(13802),
    );
  }

  @override
  Future<void> kilnClear(int effectId) async => kilnCalls.add('clear:$effectId');

  @override
  Future<List<double>> bandLevels(String sampleId, List<double> edgesHz) async =>
      bands[sampleId] ?? List.filled(edgesHz.length - 1, -40);
  @override
  Future<List<double>> bandLevelsFile(String path, List<double> edgesHz) async =>
      bands[path] ?? List.filled(edgesHz.length - 1, -40);

  /// What was previewed, in order (`stop` for every stop).
  final List<String> previews = [];
  double previewGain = 1;

  /// Sources whose preview fails.
  final Set<String> previewFailures = {};

  @override
  Future<samples.SampleInfo> previewSample(String source) async {
    previews.add(source);
    if (previewFailures.contains(source)) throw const EngineException('cannot decode');
    final known = sampleInfo(source);
    if (known != null) return known;
    if (source.startsWith('builtin:')) throw EngineException('unknown sound: $source');
    final path = source.startsWith('file:') ? source.substring(5) : source;
    return samples.SampleInfo(
      id: 'file:$path',
      name: path.split(RegExp(r'[\\/]')).last.split('.').first,
      sampleRate: 44100,
      channels: 2,
      frames: BigInt.from((44100 * loadedSeconds).round()),
      durationSecs: loadedSeconds,
      rootKey: 60,
      builtin: false,
    );
  }

  @override
  void previewStop() => previews.add('stop');

  @override
  void previewSetGain(double gain) => previewGain = gain;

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
