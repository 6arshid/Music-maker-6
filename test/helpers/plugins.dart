import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/plugins/plugin_library.dart';
import 'package:edner_records_6/model/plugin.dart';

/// Plugins that do not exist, for tests.
const room = PluginRef(format: 'clap', path: r'C:\Plugins\Room.clap', id: 'test.room');
const keys = PluginRef(format: 'clap', path: r'C:\Plugins\Keys.clap', id: 'test.keys');
const roomUse = PluginUse(ref: room, name: 'Room', vendor: 'Test House');
const keysUse = PluginUse(ref: keys, name: 'Keys', vendor: 'Test House');

ScannedPlugin scanned(PluginRef ref, String name, {bool instrument = false, String vendor = 'Test House'}) =>
    ScannedPlugin(
      id: ref.id,
      name: name,
      vendor: vendor,
      version: '1.0',
      instrument: instrument,
      effect: !instrument,
      features: const [],
    );

/// What a computer with both of them has.
Map<String, List<ScannedPlugin>> get twoFiles => {
  room.path: [scanned(room, 'Room')],
  keys.path: [scanned(keys, 'Keys', instrument: true)],
};

InstalledPlugin installed(PluginRef ref, String name, {bool instrument = false, String vendor = 'Test House'}) =>
    InstalledPlugin(ref: ref, name: name, vendor: vendor, instrument: instrument, effect: !instrument);

PluginView view(
  String key, {
  PluginRef ref = room,
  String name = 'Room',
  PluginStatus status = PluginStatus.ready,
  String message = '',
  int latency = 0,
  bool hasWindow = false,
}) => PluginView(
  key: key,
  plugin: ref.toDto(),
  name: name,
  status: status,
  message: message,
  latency: latency,
  hasWindow: hasWindow,
  windowOpen: false,
);

PluginParam param(
  int id,
  String name, {
  String group = '',
  double min = 0,
  double max = 1,
  double def = 0,
  bool stepped = false,
  bool hidden = false,
  bool readOnly = false,
  bool automatable = true,
}) => PluginParam(
  id: id,
  name: name,
  group: group,
  min: min,
  max: max,
  defaultValue: def,
  stepped: stepped,
  hidden: hidden,
  readOnly: readOnly,
  automatable: automatable,
);

PluginEventDto event(String key, PluginEventKind kind, {int param = 0, double value = 0}) =>
    PluginEventDto(key: key, kind: kind, param: param, value: value);
