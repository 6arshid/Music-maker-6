import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Brightness, Locale, PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/monotonic.dart';
import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../automation/automation_state.dart';
import '../transport/transport_state.dart';
import '../workspace/windows_state.dart';

/// What the engine says about the plugins of the project, by key.
final pluginViewsProvider = NotifierProvider<PluginViews, Map<String, PluginView>>(PluginViews.new);

class PluginViews extends Notifier<Map<String, PluginView>> {
  @override
  Map<String, PluginView> build() => _read(ref.watch(engineApiProvider));

  static Map<String, PluginView> _read(EngineApi engine) =>
      Map.unmodifiable({for (final v in engine.pluginViews()) v.key: v});

  void refresh() => state = _read(ref.read(engineApiProvider));
}

/// The parameters of every plugin that runs, by key.
final pluginParamsProvider = NotifierProvider<PluginParams, Map<String, List<PluginParam>>>(PluginParams.new);

class PluginParams extends Notifier<Map<String, List<PluginParam>>> {
  @override
  Map<String, List<PluginParam>> build() => const {};

  void set(String key, List<PluginParam>? list) => state = Map.unmodifiable({
    for (final e in state.entries)
      if (e.key != key) e.key: e.value,
    key: ?list,
  });
}

/// Counts what was changed in plugins. Their settings are not part of the
/// project while they run, and so not of its history.
final pluginEditsProvider = NotifierProvider<PluginEdits, int>(PluginEdits.new);

class PluginEdits extends Notifier<int> {
  @override
  int build() => 0;

  void add() => state++;
}

extension PluginHealth on PluginView {
  /// It does not run, and will not by itself.
  bool get broken => status != PluginStatus.loading && status != PluginStatus.ready;
}

extension PluginParamPosition on PluginParam {
  /// What automation has to know about it.
  PluginParamRange get range => PluginParamRange(name, min, max, stepped: stepped);
}

/// A project to be written, and the plugins in it that did not say what
/// their settings are now.
typedef ProjectToSave = ({Project project, List<String> silent});

/// [p] with the settings its plugins have now.
Future<ProjectToSave> withPluginSettings(Ref ref, Project p) async {
  final plugins = p.plugins;
  if (plugins.isEmpty) return (project: p, silent: const <String>[]);
  final engine = ref.read(engineApiProvider);
  final views = {for (final v in engine.pluginViews()) v.key: v};
  Map<String, Uint8List> states;
  try {
    states = await engine.pluginStates();
  } on Object {
    states = const {};
  }
  return (
    project: p.withPluginStates(states),
    silent: [
      for (final e in plugins.entries)
        if (views[e.key]?.status == PluginStatus.ready && !states.containsKey(e.key)) e.value.name,
    ],
  );
}

/// Follows the plugins: keeps their views and parameters, records and
/// touches automation when the user turns something in a plugin's own
/// window, and opens windows.
class PluginLink {
  PluginLink(this.ref) {
    _events = _engine.pluginEvents().listen(_on);
  }

  final Ref ref;
  late final StreamSubscription<PluginEventDto> _events;
  late final Duration Function() _clock = ref.read(monotonicProvider);

  /// Many plugins say that they changed while they take their settings.
  static const _settling = Duration(seconds: 2);
  final Map<String, Duration> _readyAt = {};

  /// Plugins to be shown as soon as they run.
  final Set<String> _wanted = {};
  final Set<String> _held = {};
  bool _disposed = false;

  EngineApi get _engine => ref.read(engineApiProvider);
  AutomationController get _auto => ref.read(automationProvider);
  L10n get _l => lookupL10n(Locale(ref.read(settingsProvider).languageCode));

  void dispose() {
    _disposed = true;
    _events.cancel();
  }

  void _on(PluginEventDto e) {
    switch (e.kind) {
      case PluginEventKind.view:
        _viewChanged(e.key);
      case PluginEventKind.params:
        unawaited(_loadParams(e.key));
      case PluginEventKind.manyValues:
        break;
      case PluginEventKind.dirty:
        if (_countsAsEdit(e.key)) ref.read(pluginEditsProvider.notifier).add();
      case PluginEventKind.gestureBegin:
        _held.add('${e.key}:${e.param}');
      case PluginEventKind.value:
        _turned(e.key, e.param, e.value);
      case PluginEventKind.gestureEnd:
        _held.remove('${e.key}:${e.param}');
        _auto.release(pluginTarget(e.key, e.param));
      case PluginEventKind.playPause:
        ref.read(transportProvider.notifier).togglePlayStop();
    }
  }

  void _viewChanged(String key) {
    final before = ref.read(pluginViewsProvider)[key]?.status;
    ref.read(pluginViewsProvider.notifier).refresh();
    final view = ref.read(pluginViewsProvider)[key];
    final status = view?.status;
    if (status == PluginStatus.ready && (before != status || !ref.read(pluginParamsProvider).containsKey(key))) {
      _readyAt[key] = _clock();
      unawaited(_loadParams(key));
    }
    if (status != PluginStatus.ready && ref.read(pluginParamsProvider).containsKey(key)) {
      ref.read(pluginParamsProvider.notifier).set(key, null);
    }
    if (view == null) {
      _wanted.remove(key);
      _readyAt.remove(key);
    } else if (status != PluginStatus.loading && _wanted.remove(key)) {
      unawaited(show(key));
    }
  }

  Future<void> _loadParams(String key) async {
    try {
      final list = await _engine.pluginParams(key);
      if (_disposed || ref.read(pluginViewsProvider)[key]?.status != PluginStatus.ready) return;
      ref.read(pluginParamsProvider.notifier).set(key, List.unmodifiable(list));
    } on Object {
      // Gone in the meantime.
    }
  }

  /// Whether a plugin that says it changed was changed by the user: not
  /// while it takes its settings, nor when its automation plays.
  bool _countsAsEdit(String key) {
    final ready = _readyAt[key];
    if (ready == null || _clock() - ready < _settling) return false;
    if (ref.read(projectProvider).pluginUse(key) == null) return false;
    final t = ref.read(transportProvider);
    if (!t.playing || !t.songMode || _held.isNotEmpty) return true;
    return !ref.read(automationLanesProvider).keys.any((x) => pluginOfTarget(x)?.key == key);
  }

  /// The user turns a parameter in the plugin's own window.
  void _turned(String key, int param, double value) {
    if (!_held.contains('$key:$param')) return;
    final target = pluginTarget(key, param);
    if (!_auto.recordingAutomation && !ref.read(automationLanesProvider).containsKey(target)) return;
    final p = ref.read(pluginParamsProvider)[key]?.where((x) => x.id == param).firstOrNull;
    if (p == null || !p.automatable || p.max <= p.min) return;
    know(key, p);
    _auto.moved(target, paramName(key, p), p.range.map.norm(value), held: true);
  }

  /// What a clip or a link of the parameter is called.
  String paramName(String key, PluginParam p) {
    final use = ref.read(projectProvider).pluginUse(key);
    return use == null ? p.name : '${use.name} · ${p.name}';
  }

  /// Makes the parameter one that automation knows.
  void know(String key, PluginParam p) => ref.read(projectProvider.notifier).knowPluginParam(key, p.id, p.range);

  /// Opens the plugin's own window, or that with its parameters when it has
  /// none; a plugin that is starting is shown when it runs.
  Future<void> show(String key) async {
    final view = ref.read(pluginViewsProvider)[key];
    if (view == null || view.status == PluginStatus.loading) {
      _wanted.add(key);
      return;
    }
    if (view.status != PluginStatus.ready || !view.hasWindow) return showPanel(key);
    final name = ref.read(projectProvider).pluginUse(key)?.name ?? view.name;
    try {
      await _engine.openPluginWindow(key, title: _title(key, name), dark: _dark);
    } on EngineException catch (e) {
      if (_disposed) return;
      ref.read(appNoticeProvider.notifier).warn(_l.plugWindowFailed(name, e.message));
      showPanel(key);
    }
  }

  /// Opens the window with the plugin's parameters.
  void showPanel(String key) {
    final id = int.tryParse(key.substring(key.indexOf(':') + 1));
    if (id == null || ref.read(projectProvider).pluginUse(key) == null) return;
    final windows = ref.read(windowsProvider.notifier);
    key.startsWith('fx:')
        ? windows.open(WindowKind.effect, id, size: pluginFxWindow, min: pluginFxWindowMin)
        : windows.open(WindowKind.channel, id, size: pluginChannelWindow, min: pluginChannelWindowMin);
  }

  String _title(String key, String name) {
    final p = ref.read(projectProvider);
    final id = int.parse(key.substring(key.indexOf(':') + 1));
    if (p.channelById(id) case final c? when key.startsWith('ch:')) {
      return c.name == name ? name : '$name — ${c.name}';
    }
    return name;
  }

  bool get _dark => switch (ref.read(settingsProvider).theme) {
    ThemePref.dark => true,
    ThemePref.light => false,
    ThemePref.system => PlatformDispatcher.instance.platformBrightness == Brightness.dark,
  };
}

final pluginLinkProvider = Provider<PluginLink>((ref) {
  final link = PluginLink(ref);
  ref.onDispose(link.dispose);
  return link;
});
