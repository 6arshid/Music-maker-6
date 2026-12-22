import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:edner_records_6/services/import/draft.dart';

/// Small project files of other programs, made here for tests.

const names = DraftNames(pattern: _pattern, track: _track, parameter: _parameter);
String _pattern(int n) => 'Pattern $n';
String _track(int n) => 'Track $n';
String _parameter(Object _, String target) => target;

/// A silent WAV file of [seconds].
Uint8List wavOf(double seconds, {int rate = 8000}) {
  final size = (seconds * rate).round() * 2;
  return (BytesBuilder()
        ..add(ascii.encode('RIFF'))
        ..add(_le(36 + size, 4))
        ..add(ascii.encode('WAVEfmt '))
        ..add(_le(16, 4))
        ..add(_le(1, 2))
        ..add(_le(1, 2))
        ..add(_le(rate, 4))
        ..add(_le(rate * 2, 4))
        ..add(_le(2, 2))
        ..add(_le(16, 2))
        ..add(ascii.encode('data'))
        ..add(_le(size, 4))
        ..add(Uint8List(size)))
      .takeBytes();
}

Uint8List _le(int v, int bytes) => Uint8List.fromList([for (var i = 0; i < bytes; i++) (v >> 8 * i) & 0xFF]);

/// Writes an FL Studio project event by event.
class FlpFile {
  FlpFile({this.version = '21.0.3.3517', bool licensed = true, double tempo = 120}) {
    bytes(0xC7, ascii.encode('$version\x00'));
    number(0x1C, licensed ? 1 : 0);
    number(0x9C, (tempo * 1000).round());
  }

  final String version;
  final _out = BytesBuilder();

  void number(int id, int value) => _out
    ..addByte(id)
    ..add(_le(value, id < 64 ? 1 : (id < 128 ? 2 : 4)));

  void bytes(int id, List<int> data) {
    _out.addByte(id);
    var n = data.length;
    do {
      _out.addByte((n & 0x7F) | (n > 0x7F ? 0x80 : 0));
      n >>= 7;
    } while (n > 0);
    _out.add(data);
  }

  /// Two bytes a letter since version 11.5, one before.
  void text(int id, String s) {
    final old = double.parse(version.split('.').take(2).join('.')) < 11.5;
    bytes(id, [
      for (final c in [...s.codeUnits, 0]) ..._le(c, old ? 1 : 2),
    ]);
  }

  /// What a preset says about one plugin: an instrument, or an effect.
  void preset(String plugin, String name, {required bool instrument, List<int> state = const []}) {
    text(0xC9, plugin);
    bytes(0xD4, i32([0, 0, 0, 0, instrument ? 0x10 : 0, 0]));
    text(0xCB, name);
    bytes(0xD5, state);
  }

  /// [volume] and [pan] as their knobs stand (0..12800).
  void channel(
    int id, {
    int type = 0,
    String name = '',
    String plugin = '',
    String sample = '',
    int insert = 0,
    int volume = 10000,
    int pan = 6400,
  }) {
    number(0x40, id);
    number(0x15, type);
    if (plugin.isNotEmpty) text(0xC9, plugin);
    text(0xCB, name);
    if (sample.isNotEmpty) text(0xC4, sample);
    number(0x00, 1);
    number(0x16, insert);
    bytes(0xDB, i32([pan, volume, 0, 0, 0, 0]));
  }

  /// Notes are (start, length, key, channel) in ticks of 96 to a beat.
  void pattern(int id, String name, List<(int, int, int, int)> notes) {
    number(0x41, id);
    text(0xC1, name);
    bytes(0xE0, [
      for (final (start, length, key, channel) in notes) ...[
        ..._le(start, 4), ..._le(0x4000, 2), ..._le(channel, 2), ..._le(length, 4), //
        ..._le(key, 2), 0, 0, 120, 0, 64, 64, 64, 100, 128, 128,
      ],
    ]);
  }

  /// Clips are (start, length, item, row); patterns count from 20480. With
  /// [offsets] each may start later (milliseconds for sounds).
  void playlist(List<(int, int, int, int)> clips, {Map<int, double> offsets = const {}, int size = 60}) {
    number(0x63, 0);
    final out = BytesBuilder();
    for (final (i, (start, length, item, row)) in clips.indexed) {
      final r = ByteData(size)
        ..setUint32(0, start, Endian.little)
        ..setUint16(4, 20480, Endian.little)
        ..setUint16(6, item, Endian.little)
        ..setUint32(8, length, Endian.little)
        ..setUint16(12, 499 - row, Endian.little);
      if (item > 20480) {
        r
          ..setUint32(24, 0xFFFFFFFF, Endian.little)
          ..setUint32(28, 0xFFFFFFFF, Endian.little);
      } else {
        r.setFloat32(24, offsets[i] ?? 0, Endian.little);
      }
      out.add(r.buffer.asUint8List());
    }
    bytes(0xE9, out.takeBytes());
  }

  /// Mixer inserts in order, the master first; the last one FL adds by
  /// itself is added here too. [slots]: (plugin name, settings).
  void mixer(
    List<({String name, Set<int> to, List<(String, List<int>)> slots})> inserts,
    List<(int, int, int)> values,
  ) {
    for (final x in [
      ...inserts,
      (name: '', to: const {0}, slots: const <(String, List<int>)>[]),
    ]) {
      bytes(0xEC, i32([0, 0x0C, 0]));
      if (x.name.isNotEmpty) text(0xCC, x.name);
      for (final (k, (plugin, state)) in x.slots.indexed) {
        text(0xC9, plugin);
        bytes(0xD5, state);
        number(0x62, k);
      }
      bytes(0xEB, [for (var i = 0; i <= inserts.length; i++) x.to.contains(i) ? 1 : 0]);
      number(0x93, 0xFFFFFFFF);
    }
    bytes(0xE1, [
      for (final (id, target, value) in values) ...[..._le(0, 4), id, 31, ..._le(target, 2), ..._le(value, 4)],
    ]);
  }

  Uint8List take() {
    final data = _out.takeBytes();
    return (BytesBuilder()
          ..add(ascii.encode('FLhd'))
          ..add(_le(6, 4))
          ..add(_le(0, 2))
          ..add(_le(1, 2))
          ..add(_le(96, 2))
          ..add(ascii.encode('FLdt'))
          ..add(_le(data.length, 4))
          ..add(data))
        .takeBytes();
  }
}

Uint8List i32(List<int> values) => Uint8List.fromList([for (final v in values) ..._le(v & 0xFFFFFFFF, 4)]);

/// An LMMS project: a bass with a note, a beat, a sound and the volume of
/// the bass moving.
Uint8List lmmsFile({bool packed = false}) {
  final text = utf8.encode('''
<?xml version="1.0"?>
<!DOCTYPE lmms-project>
<lmms-project version="20" type="song">
  <head bpm="100" timesig_numerator="3" timesig_denominator="4" mastervol="100" masterpitch="0"/>
  <song>
    <trackcontainer type="song">
      <track type="0" name="Bass" muted="0" solo="0">
        <instrumenttrack pan="-50" mixch="1" basenote="57" pitch="0">
          <vol id="77" value="64"/>
          <instrument name="tripleoscillator"><tripleoscillator wavetype0="2" vol0="50"/></instrument>
          <fxchain numofeffects="1" enabled="1">
            <effect name="reverbsc" on="1" wet="0.4"><reverbsccontrols/></effect>
          </fxchain>
        </instrumenttrack>
        <midiclip pos="192" len="144" name="line" steps="16">
          <note pos="0" len="48" key="45" vol="100" pan="0"/>
          <note pos="48" len="24" key="52" vol="50" pan="100"/>
        </midiclip>
      </track>
      <track type="1" name="Beat 1">
        <patterntrack>
          <trackcontainer type="patternstore">
            <track type="0" name="Kick">
              <instrumenttrack vol="100" pan="0" mixch="0" basenote="57">
                <instrument name="audiofileprocessor"><audiofileprocessor src="factorysample:drums/kick01.ogg"/></instrument>
              </instrumenttrack>
              <midiclip pos="0" len="144" steps="12"><note pos="0" len="-192" key="57" vol="100"/><note pos="48" len="-192" key="57" vol="100"/></midiclip>
            </track>
          </trackcontainer>
        </patterntrack>
        <patternclip pos="0" len="288" muted="0"/>
      </track>
      <track type="2" name="Voice">
        <sampletrack vol="50" pan="0" mixch="0"/>
        <sampleclip pos="144" len="96" src="voice.wav" off="-48"/>
      </track>
      <track type="5" name="Automation">
        <automationclip pos="0" len="192" prog="1" name="vol">
          <time pos="0" value="100"/><time pos="192" value="0"/>
          <object id="77"/>
        </automationclip>
      </track>
    </trackcontainer>
    <mixer>
      <mixerchannel num="0" name="Master" volume="1"/>
      <mixerchannel num="1" name="Low" volume="0.5"><send channel="0" amount="1"/></mixerchannel>
    </mixer>
  </song>
</lmms-project>
''');
  return packed ? Uint8List.fromList([0, 0, 0, 0, ...zlib.encode(text)]) : text;
}

/// A REAPER project: a folder with a part for a VST3 synth in it, and a
/// sound that plays at half speed.
Uint8List reaperFile() => utf8.encode(r'''
<REAPER_PROJECT 0.1 "7.0/win64" 1700000000
  TEMPO 150 4 4
  MASTER_VOLUME 0.5 0 -1 -1 1
  MARKER 1 3.2 "Verse one" 0
  <TRACK {1}
    NAME Band
    VOLPAN 1 0 -1 -1 1
    ISBUS 1 1
    <FXCHAIN
      BYPASS 0 0 0
      <VST "VST: ReaEQ (Cockos)" reaeq.dll 0 "" 1919247985<56535472656571726561657100000000> ""
      >
    >
  >
  <TRACK {2}
    NAME Lead
    VOLPAN 0.5 -0.25 -1 -1 1
    MUTESOLO 0 0 0
    ISBUS 2 -1
    <FXCHAIN
      BYPASS 0 0 0
      <VST "VST3i: Thing (Maker)" Thing.vst3 0 "" 123{00112233445566778899AABBCCDDEEFF} ""
      >
    >
    <ITEM
      POSITION 1.6
      LENGTH 1.6
      LOOP 1
      NAME "riff"
      <SOURCE MIDI
        HASDATA 1 960 QN
        E 0 90 3c 64
        E 480 80 3c 00
        E 0 90 40 7f
        E 480 80 40 00
        E 960 b0 7b 00
      >
    >
  >
  <TRACK {4}
    NAME Cues
    VOLPAN 1 0 -1 -1 1
    <ITEM
      POSITION 0
      LENGTH 1.6
      <SOURCE MIDI
        HASDATA 1 960 QN
        E 0 90 3c 64
        E 480 80 3c 00
      >
    >
  >
  <TRACK {3}
    NAME Sound
    VOLPAN 1 0 -1 -1 1
    <ITEM
      POSITION 0
      LENGTH 3.2
      LOOP 0
      FADEIN 1 0.1 0
      VOLPAN 0.5 0 1 -1
      SOFFS 0.25
      PLAYRATE 0.5 1 2 -1 0 0.0025
      NAME tone.wav
      <SOURCE WAVE
        FILE "tone.wav"
      >
    >
  >
>
''');

/// A Live set: a synth playing a looped part, a sound that was warped, a
/// return and a moving level.
Uint8List abletonFile({bool session = false}) {
  String v(String name, Object value) => '<$name Value="$value"/>';
  String m(String name, Object value, [int? id]) =>
      '<$name><Manual Value="$value"/>${id == null ? '' : '<AutomationTarget Id="$id"/>'}</$name>';
  String mixer(double volume, double pan, {int? id, double? send}) =>
      '<Mixer>${m('Volume', volume, id)}${m('Pan', pan)}${m('Speaker', 'true')}'
      '${send == null ? '' : '<Sends><TrackSendHolder Id="0">${m('Send', send)}</TrackSendHolder></Sends>'}</Mixer>';
  final midi =
      '''
<MidiClip Id="1" Time="4">${v('CurrentStart', 4)}${v('CurrentEnd', 12)}
  <Loop>${v('LoopStart', 0)}${v('LoopEnd', 4)}${v('StartRelative', 0)}${v('LoopOn', 'true')}</Loop>${v('Name', 'Part')}
  <Notes><KeyTracks><KeyTrack Id="0"><Notes>
    <MidiNoteEvent Time="0" Duration="1" Velocity="127" IsEnabled="true"/>
    <MidiNoteEvent Time="2" Duration="1" Velocity="64" IsEnabled="false"/>
  </Notes>${v('MidiKey', 60)}</KeyTrack></KeyTracks></Notes></MidiClip>''';
  final clips = session
      ? '<MainSequencer><ClipSlotList><ClipSlot Id="0"><ClipSlot><Value>$midi</Value></ClipSlot></ClipSlot></ClipSlotList></MainSequencer>'
      : '<MainSequencer><ClipTimeable><ArrangerAutomation><Events>$midi</Events></ArrangerAutomation></ClipTimeable></MainSequencer>';
  final text =
      '''
<?xml version="1.0" encoding="UTF-8"?>
<Ableton MajorVersion="5" Creator="Ableton Live 11.0"><LiveSet>
<Tracks>
  <MidiTrack Id="10"><Name>${v('EffectiveName', 'Keys')}</Name>
    <AutomationEnvelopes><Envelopes>
      <AutomationEnvelope Id="0"><EnvelopeTarget>${v('PointeeId', 500)}</EnvelopeTarget>
        <Automation><Events><FloatEvent Id="0" Time="-63072000" Value="1"/><FloatEvent Id="1" Time="8" Value="0"/></Events></Automation>
      </AutomationEnvelope>
    </Envelopes></AutomationEnvelopes>
    <DeviceChain>
      <AudioOutputRouting>${v('Target', 'AudioOut/Master')}</AudioOutputRouting>
      ${mixer(0.5, 0.2, id: 500, send: 0.25)}
      $clips
      <DeviceChain><Devices>
        <Operator Id="0">${m('On', 'true')}</Operator>
        <Overdrive Id="1">${m('On', 'false')}</Overdrive>
      </Devices></DeviceChain>
    </DeviceChain></MidiTrack>
  <AudioTrack Id="11"><Name>${v('EffectiveName', 'Loop')}</Name>
    <DeviceChain>
      <AudioOutputRouting>${v('Target', 'AudioOut/Master')}</AudioOutputRouting>
      ${mixer(1, 0)}
      <MainSequencer><Sample><ArrangerAutomation><Events>${session ? '' : '''
        <AudioClip Id="2" Time="0">${v('CurrentStart', 0)}${v('CurrentEnd', 8)}
          <Loop>${v('LoopStart', 0)}${v('LoopEnd', 8)}${v('StartRelative', 0)}${v('LoopOn', 'false')}</Loop>${v('Name', 'Loop')}
          <SampleRef><FileRef>${v('RelativePath', 'loop.wav')}${v('Name', 'loop.wav')}</FileRef></SampleRef>
          ${v('IsWarped', 'true')}${v('WarpMode', 4)}${v('SampleVolume', 0.5)}${v('PitchCoarse', 0)}
          <WarpMarkers><WarpMarker Id="0" SecTime="0" BeatTime="0"/><WarpMarker Id="1" SecTime="8" BeatTime="8"/></WarpMarkers>
        </AudioClip>'''}</Events></ArrangerAutomation></Sample></MainSequencer>
    </DeviceChain></AudioTrack>
  <ReturnTrack Id="12"><Name>${v('EffectiveName', 'Room')}</Name>
    <DeviceChain><AudioOutputRouting>${v('Target', 'AudioOut/Master')}</AudioOutputRouting>${mixer(1, 0)}
      <DeviceChain><Devices><Reverb Id="0">${m('On', 'true')}</Reverb></Devices></DeviceChain></DeviceChain></ReturnTrack>
</Tracks>
<MasterTrack><DeviceChain><Mixer>${m('Tempo', 90)}${m('TimeSignature', 201)}${m('Volume', 1)}${m('Pan', 0)}</Mixer></DeviceChain></MasterTrack>
<Scenes><Scene Id="0">${v('Name', 'Intro')}</Scene></Scenes>
</LiveSet></Ableton>''';
  return Uint8List.fromList(gzip.encode(utf8.encode(text)));
}

/// A ZIP file of [files].
Uint8List zipOf(Map<String, List<int>> files) {
  final archive = Archive();
  for (final MapEntry(:key, :value) in files.entries) {
    archive.addFile(ArchiveFile.bytes(key, Uint8List.fromList(value)));
  }
  return ZipEncoder().encodeBytes(archive);
}

List<int> _f32(List<double> values) => Float32List.fromList(values).buffer.asUint8List();
List<int> _f64(double v) => Float64List.fromList([v]).buffer.asUint8List();

/// A part of an FL Studio Mobile song: [tag], its size, [data].
List<int> _chunk(String tag, List<int> data) => [...ascii.encode(tag), ..._le(data.length, 4), ...data];

/// An FL Studio Mobile song in 3/4: a kick on a drum pad, a bass on a
/// synth that goes through a bus and gets quieter, and the sound
/// `voice.wav`.
Uint8List mobileFile() {
  List<int> rack(double level, {int bus = -1, int to = -1, List<int> more = const []}) => _chunk('RACK', [
    ..._chunk('RHED', i32([0, 0, bus, to])),
    ..._chunk('RPRM', _f32([level, 0.5])),
    ...more,
  ]);
  List<int> module(int type, int id, List<double> values, [String preset = 'Default']) => _chunk('RMOd', [
    ...i32([type, id]),
    ..._chunk('PRMS', _f32(values)),
    ..._chunk('DESC', [...Uint8List(256), ...utf8.encode('$preset\x00')]),
  ]);
  List<int> channel(int kind, String name, List<int> tracks) => _chunk('CHNL', [
    ...i32([kind]),
    ..._chunk('CHHD', utf8.encode('$name\x00')),
    ...tracks,
  ]);
  List<int> track(int kind, List<int> clips, {int module = 0, int parameter = 0, String name = ''}) => _chunk('TRKH', [
    ..._chunk('DESc', [
      ...i32([kind, module, parameter, 0, 0, 0, 0]),
      ...utf8.encode('$name\x00'),
    ]),
    ...clips,
  ]);
  List<int> clip(int start, double beats, List<int> more, {double own = 0}) => _chunk('CLIP', [
    ...i32([start]),
    ..._chunk('CLHd', [
      ..._f64(0),
      ..._f64(beats),
      ..._f64(0),
      ...i32([0]),
      ..._f64(own),
    ]),
    ...more,
  ]);
  List<int> events(List<(int, double, int, int, int)> list) => _chunk('EVN2', [
    ..._le(18, 2),
    for (final (at, length, key, velocity, value) in list) ...[
      ...i32([at]), ..._f64(length), ..._le(key & 0xFFFF, 2), velocity, 0, ..._le(value, 2), //
    ],
  ]);
  return Uint8List.fromList([
    ...ascii.encode('10LF'),
    ..._chunk('HEAD', [...Uint8List(0x108), ..._f64(90)]),
    ..._chunk('TDIV', [3, 4]),
    ...rack(0.853),
    ...rack(
      0.853,
      more: _chunk('RSMP', [
        ..._chunk('SMPl', [
          ..._chunk('MAIN', [
            ...i32([0]),
            ..._f64(2),
            ...utf8.encode('Boom\x00'),
          ]),
          ..._chunk('PTH1', [0, 0, ...utf8.encode('@R@/Drum Samples/Kicks/Kick 1.wav\x00')]),
        ]),
      ]),
    ),
    ...rack(
      0.853,
      to: 7,
      more: [
        ...module(0x00, 11, [1, 0.5], 'Deep Bass'),
        ...module(0x0C, 12, [1, 0.5, 0.5, 0.5]),
      ],
    ),
    ...rack(0.5, bus: 7),
    ...rack(0.853),
    ...channel(0, 'Master', const []),
    ...channel(
      1,
      'Drums',
      track(3, clip(0, 3, events([(0, 0.5, 2, 255, 0), (128, 0.5, 2, 128, 0), (0, 1, 9, 255, 0)]))),
    ),
    ...channel(1, 'Bass', [
      ...track(0, clip(384, 3, events([(0, 2, 36, 255, 0)]))),
      ...track(1, clip(0, 3, events([(0, 0, 0, 0, 65535), (384, 0, -1, 0, 0)])), name: 'Volume'),
      ...track(1, clip(0, 3, events([(0, 0, 0, 0, 65535), (384, 0, -1, 0, 0)])), module: 11, parameter: 9, name: 'LFO'),
    ]),
    ...channel(0x80, 'Bus', const []),
    ...channel(
      2,
      'Voice',
      track(2, clip(128, 2, _chunk('CLSm', _chunk('PTH1', [0, 0, ...utf8.encode('voice.wav\x00')])), own: 2)),
    ),
  ]);
}

/// A DAWproject song: a VST3 synth with a looped part on an insert with an
/// equalizer and a send, a stretched sound, the volume of the synth moving,
/// and the tempo going up in the fifth beat.
Uint8List dawProjectFile({bool arranged = true}) => zipOf({
  'metadata.xml': utf8.encode('<MetaData/>'),
  'audio/loop.wav': wavOf(1),
  'plugins/lead.vstpreset': [1, 2, 3, 4],
  'project.xml': utf8.encode('''
<?xml version="1.0" encoding="UTF-8"?>
<Project version="1.0">
  <Application name="Test" version="1"/>
  <Transport>
    <Tempo unit="bpm" value="100" id="t0" name="Tempo"/>
    <TimeSignature numerator="3" denominator="4" id="t1"/>
  </Transport>
  <Structure>
    <Track contentType="notes" id="tr1" name="Lead" color="#a2eabf">
      <Channel audioChannels="2" destination="m" role="regular" solo="false" id="c1">
        <Devices>
          <Vst3Plugin deviceID="ABCDEF019182FAEB4D65416253796E74" deviceName="Big Synth" deviceRole="instrument" name="Big Synth" id="d1">
            <Enabled value="true" id="d1e"/>
            <State path="plugins/lead.vstpreset"/>
          </Vst3Plugin>
          <Equalizer deviceName="EQ" deviceRole="audioFX" name="EQ" id="d2">
            <Enabled value="true" id="d2e"/>
            <Band type="highPass"><Freq unit="hertz" value="90" id="f1"/><Enabled value="true" id="f2"/></Band>
            <Band type="bell"><Freq unit="hertz" value="2000" id="f3"/><Gain unit="decibel" value="-4" id="f4"/><Q unit="linear" value="2" id="f5"/></Band>
          </Equalizer>
        </Devices>
        <Pan max="1" min="0" unit="normalized" value="0.25" id="p1"/>
        <Sends><Send destination="c3" type="post"><Volume unit="linear" value="0.5" id="s1"/></Send></Sends>
        <Volume max="2" min="0" unit="linear" value="0.5" id="v1"/>
      </Channel>
    </Track>
    <Track contentType="audio" id="tr2" name="Loop">
      <Channel audioChannels="2" destination="m" role="regular" id="c2"><Volume unit="decibel" value="0" id="v2"/></Channel>
    </Track>
    <Track contentType="audio" id="tr3" name="Room">
      <Channel audioChannels="2" destination="m" role="effect" id="c3"><Volume unit="linear" value="1" id="v3"/></Channel>
    </Track>
    <Track contentType="audio notes" id="tr4" name="Master"><Channel role="master" id="m"><Volume unit="linear" value="1" id="v4"/></Channel></Track>
  </Structure>
${arranged ? _arrangement : ''}
  <Scenes>
    <Scene id="sc1" name="One"><Lanes id="sl1"><ClipSlot hasStop="true" track="tr1" time="0" id="cs1"><Clip time="0" duration="3" playStart="0" name="A"><Notes id="n2"><Note time="0" duration="1" key="50" vel="1" channel="0"/></Notes></Clip></ClipSlot></Lanes></Scene>
    <Scene id="sc2" name="Two"><Lanes id="sl2"><ClipSlot hasStop="true" track="tr1" time="0" id="cs2"><Clip time="0" duration="3" playStart="0" name="B"><Notes id="n3"><Note time="1" duration="1" key="52" vel="1" channel="0"/></Notes></Clip></ClipSlot></Lanes></Scene>
  </Scenes>
</Project>
'''),
});

const _arrangement = '''
  <Arrangement id="a">
    <Lanes timeUnit="beats" id="l0">
      <Lanes track="tr1" id="l1">
        <Clips id="k1">
          <Clip time="3" duration="8" contentTimeUnit="beats" playStart="0" loopStart="0" loopEnd="4" name="Riff">
            <Notes id="n1"><Note time="0" duration="1" key="60" vel="1" channel="0"/><Note time="2" duration="0.5" key="64" vel="0.5" channel="0"/></Notes>
          </Clip>
        </Clips>
        <Points unit="linear" id="pt"><Target parameter="v1"/><RealPoint time="0" value="0" interpolation="linear"/><RealPoint time="4" value="0.5" interpolation="linear"/></Points>
      </Lanes>
      <Lanes track="tr2" id="l2">
        <Clips id="k2">
          <Clip time="0" duration="3" playStart="0" fadeInTime="0.5" fadeOutTime="0" fadeTimeUnit="beats" name="Loop">
            <Warps contentTimeUnit="seconds" timeUnit="beats" id="w1">
              <Audio algorithm="stretch" channels="1" duration="1" sampleRate="8000" id="au"><File path="audio/loop.wav"/></Audio>
              <Warp time="0" contentTime="0"/><Warp time="3" contentTime="1"/>
            </Warps>
          </Clip>
        </Clips>
      </Lanes>
    </Lanes>
    <Markers timeUnit="beats" id="mk"><Marker time="3" name="Verse"/></Markers>
    <TempoAutomation timeUnit="beats" unit="bpm" id="ta"><Target parameter="t0"/><RealPoint time="0" value="100" interpolation="hold"/><RealPoint time="4" value="140" interpolation="hold"/></TempoAutomation>
  </Arrangement>''';
