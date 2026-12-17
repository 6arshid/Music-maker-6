import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bidi.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/hint.dart';
import '../../design/knob.dart';
import '../../design/ltr_editor.dart';
import '../../engine/audio_device.dart';
import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../automation/auto_control.dart';
import 'plugin_library.dart';
import 'plugin_state.dart';

/// Everything about one plugin that the app can show itself: how it is
/// doing and all its parameters. Most plugins have a window of their own
/// on top of this.
class PluginPanel extends ConsumerWidget {
  const PluginPanel({super.key, required this.pluginKey});

  /// The engine's key of the plugin (`fx:…`, `ch:…`).
  final String pluginKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final use = ref.watch(projectProvider.select((p) => p.pluginUse(pluginKey)));
    if (use == null) return const SizedBox.shrink();
    final view = ref.watch(pluginViewsProvider.select((m) => m[pluginKey]));
    final status = view?.status ?? PluginStatus.loading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PluginHeader(pluginKey: pluginKey, use: use, view: view),
        Expanded(
          child: status == PluginStatus.ready
              ? _ParamGrid(key: ValueKey((pluginKey, use.ref)), pluginKey: pluginKey)
              : _Trouble(pluginKey: pluginKey, use: use, status: status, why: view?.message ?? ''),
        ),
      ],
    );
  }
}

class _PluginHeader extends ConsumerWidget {
  const _PluginHeader({required this.pluginKey, required this.use, required this.view});
  final String pluginKey;
  final PluginUse use;
  final PluginView? view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final v = view;
    final rate = ref.watch(audioDeviceProvider.select((a) => a.status?.sampleRate)) ?? 0;
    final latency = v?.latency ?? 0;
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: Sp.x3),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.hairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              [use.name, if (use.vendor.isNotEmpty) use.vendor].map(ownDirection).join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.sm.copyWith(color: c.text2),
            ),
          ),
          if (latency > 0) ...[
            const SizedBox(width: Sp.x2),
            Hint(
              message: l.plugLatencyHint,
              child: Text(
                rate > 0
                    ? l.plugLatencyMs(s.uiDigits('$latency'), s.uiDigits((latency * 1000 / rate).toStringAsFixed(1)))
                    : l.plugLatency(s.uiDigits('$latency')),
                style: t.xs.copyWith(color: c.text3),
              ),
            ),
          ],
          if (v != null && v.status == PluginStatus.ready && v.hasWindow) ...[
            const SizedBox(width: Sp.x2),
            Mm6Button(
              label: l.plugOpenWindow,
              hint: l.plugOpenWindowHint,
              dense: true,
              selected: v.windowOpen,
              onPressed: () => ref.read(pluginLinkProvider).show(pluginKey),
            ),
          ],
        ],
      ),
    );
  }
}

/// A plugin that does not run: why, and what can be done.
class _Trouble extends ConsumerWidget {
  const _Trouble({required this.pluginKey, required this.use, required this.status, required this.why});
  final String pluginKey;
  final PluginUse use;
  final PluginStatus status;
  final String why;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final engine = ref.read(engineApiProvider);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Sp.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(switch (status) {
            PluginStatus.loading || PluginStatus.ready => l.plugLoading,
            PluginStatus.missing => l.plugMissing,
            PluginStatus.blocked => l.plugBlocked,
            PluginStatus.failed => l.plugFailed(ownDirection(why)),
          }, style: t.body.copyWith(color: status == PluginStatus.loading ? c.text3 : c.text1)),
          if (status == PluginStatus.missing) ...[
            const SizedBox(height: Sp.x2),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(use.ref.path, style: t.mono(11).copyWith(color: c.text3)),
            ),
          ],
          if (status != PluginStatus.loading) ...[
            const SizedBox(height: Sp.x3),
            if (status == PluginStatus.blocked)
              Mm6Button(
                label: l.plugStartAnyway,
                onPressed: () => ref.read(pluginLibraryProvider.notifier).unblock(use.ref),
              )
            else
              Mm6Button(label: l.plugTryAgain, onPressed: () => engine.retryPlugin(pluginKey)),
          ],
        ],
      ),
    );
  }
}

// ---- parameters -----------------------------------------------------------------

/// The value of a parameter as it is shown.
typedef _Shown = ({double value, String text});

/// A row of the grid: the name of a group, or some parameters.
typedef _GridRow = ({String? title, List<PluginParam> params});

const double _cellWidth = 84;
const double _cellHeight = 82;
const double _titleHeight = 26;

/// All the parameters, by group. Only those in view are asked for their
/// values: there can be thousands.
class _ParamGrid extends ConsumerStatefulWidget {
  const _ParamGrid({super.key, required this.pluginKey});
  final String pluginKey;

  @override
  ConsumerState<_ParamGrid> createState() => _ParamGridState();
}

class _ParamGridState extends ConsumerState<_ParamGrid> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final Map<int, ValueNotifier<_Shown?>> _values = {};

  /// Parameters in view, by how many cells show them.
  final Map<int, int> _inView = {};
  late final EngineApi _engine = ref.read(engineApiProvider);
  late final StreamSubscription<PluginEventDto> _events;
  Timer? _poll;
  bool _reading = false;

  /// What the user turned last: a reading that was on its way then is old.
  final Map<int, int> _turns = {};
  final Set<int> _writing = {};

  String get _key => widget.pluginKey;

  @override
  void initState() {
    super.initState();
    _events = _engine.pluginEvents().listen((e) {
      if (e.key != _key) return;
      if (e.kind == PluginEventKind.value || e.kind == PluginEventKind.manyValues) unawaited(_read());
    });
    // Automation and MIDI turn parameters without a word.
    _poll = Timer.periodic(const Duration(milliseconds: 200), (_) => unawaited(_read()));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _events.cancel();
    _search.dispose();
    _scroll.dispose();
    for (final v in _values.values) {
      v.dispose();
    }
    super.dispose();
  }

  ValueNotifier<_Shown?> _valueOf(int id) => _values.putIfAbsent(id, () => ValueNotifier(null));

  void _enter(int id) {
    _inView[id] = (_inView[id] ?? 0) + 1;
    if (_valueOf(id).value == null) scheduleMicrotask(() => unawaited(_read()));
  }

  void _leave(int id) {
    final n = (_inView[id] ?? 1) - 1;
    n <= 0 ? _inView.remove(id) : _inView[id] = n;
  }

  Future<void> _read() async {
    if (_reading || !mounted || _inView.isEmpty) return;
    _reading = true;
    final turns = Map.of(_turns);
    try {
      for (final v in await _engine.pluginValues(_key, _inView.keys.toList())) {
        if (!mounted) return;
        if (_turns[v.id] == turns[v.id]) _valueOf(v.id).value = (value: v.value, text: v.text);
      }
    } on EngineException {
      // The plugin is gone; so is this, soon.
    } finally {
      _reading = false;
    }
  }

  void _set(PluginParam p, double value) {
    final v = value.clamp(p.min, p.max).toDouble();
    final now = _valueOf(p.id);
    if (now.value?.value == v) return;
    _turns[p.id] = (_turns[p.id] ?? 0) + 1;
    now.value = (value: v, text: now.value?.text ?? '');
    _engine.setPluginParam(_key, p.id, v);
    ref.read(pluginEditsProvider.notifier).add();
    unawaited(_write(p.id));
  }

  /// The text for a value that was set, from the plugin. While one is on
  /// its way the next waits, so a drag does not pile up questions.
  Future<void> _write(int id) async {
    if (!_writing.add(id)) return;
    try {
      while (mounted) {
        final asked = _valueOf(id).value?.value;
        if (asked == null) return;
        final text = await _engine.pluginValueText(_key, id, asked);
        if (!mounted) return;
        final now = _valueOf(id);
        if (now.value?.value == asked) {
          if (text != null) now.value = (value: asked, text: text);
          return;
        }
      }
    } finally {
      _writing.remove(id);
    }
  }

  /// Asks for a value in the plugin's own words.
  Future<void> _type(PluginParam p) async {
    final l = L10n.of(context);
    final typed = await showTextInputDialog(
      context,
      title: p.name,
      initial: _valueOf(p.id).value?.text ?? '',
      okLabel: l.dialogOk,
      cancelLabel: l.dialogCancel,
      textDirection: TextDirection.ltr,
    );
    if (typed == null || !mounted) return;
    final v = await _engine.pluginParseText(_key, p.id, typed.trim());
    if (v != null && mounted) _set(p, v);
  }

  List<_GridRow> _rows(List<PluginParam> params, int columns) {
    final groups = <String, List<PluginParam>>{};
    final wanted = _search.text.trim().toLowerCase();
    for (final p in params) {
      if (!_shows(p)) continue;
      if (wanted.isNotEmpty && !'${p.group}/${p.name}'.toLowerCase().contains(wanted)) continue;
      groups.putIfAbsent(p.group, () => []).add(p);
    }
    return [
      for (final g in groups.entries) ...[
        if (g.key.isNotEmpty) (title: g.key.split('/').where((x) => x.isNotEmpty).join(' › '), params: const []),
        for (var i = 0; i < g.value.length; i += columns)
          (title: null, params: g.value.sublist(i, math.min(i + columns, g.value.length))),
      ],
    ];
  }

  static bool _shows(PluginParam p) => !p.hidden && p.max > p.min;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    Widget note(String text) => Padding(
      padding: const EdgeInsets.all(Sp.x4),
      child: Text(text, style: t.body.copyWith(color: c.text3)),
    );
    final params = ref.watch(pluginParamsProvider.select((m) => m[_key]));
    if (params == null) return note(l.plugLoading);
    final shown = params.where(_shows).length;
    if (shown == 0) return note(l.plugNoParams);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (shown > 12)
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.x3, Sp.x2, Sp.x3, 0),
            child: Mm6TextField(
              controller: _search,
              hintText: l.plugSearch,
              semanticLabel: l.plugSearch,
              onChanged: (_) => setState(() {}),
            ),
          ),
        Expanded(
          // Plugins name their parameters themselves; the panel keeps the
          // hardware layout, like our own effects.
          child: LayoutBuilder(
            builder: (context, box) {
              final columns = math.max(1, (box.maxWidth - 2 * Sp.x2) ~/ _cellWidth);
              final rows = _rows(params, columns);
              if (rows.isEmpty) return note(l.plugNoMatch);
              return LtrEditor(
                child: ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(Sp.x2),
                  itemCount: rows.length,
                  itemExtentBuilder: (i, _) =>
                      i >= rows.length ? null : (rows[i].title == null ? _cellHeight : _titleHeight),
                  itemBuilder: (context, i) => _row(context, rows[i]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, _GridRow row) {
    if (row.title case final title?) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(Sp.x1, Sp.x2, Sp.x1, 0),
        child: Semantics(
          header: true,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.type.label.copyWith(color: context.colors.text2, fontSize: 10),
          ),
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final p in row.params) _ParamCell(key: ValueKey(p.id), grid: this, param: p, value: _valueOf(p.id)),
      ],
    );
  }
}

class _ParamCell extends ConsumerStatefulWidget {
  const _ParamCell({super.key, required this.grid, required this.param, required this.value});
  final _ParamGridState grid;
  final PluginParam param;
  final ValueListenable<_Shown?> value;

  @override
  ConsumerState<_ParamCell> createState() => _ParamCellState();
}

class _ParamCellState extends ConsumerState<_ParamCell> {
  /// A choice with more steps than this is a knob.
  static const _mostChoices = 32;

  List<String>? _choices;

  PluginParam get _p => widget.param;
  int get _steps => (_p.max - _p.min).round();
  bool get _isChoice => _p.stepped && !_p.readOnly && _steps >= 1 && _steps <= _mostChoices;

  @override
  void initState() {
    super.initState();
    widget.grid._enter(_p.id);
    if (_isChoice && _steps > 1) unawaited(_loadChoices());
  }

  @override
  void didUpdateWidget(_ParamCell old) {
    super.didUpdateWidget(old);
    if (old.param == _p) return;
    widget.grid
      .._leave(old.param.id)
      .._enter(_p.id);
    _choices = null;
    if (_isChoice && _steps > 1) unawaited(_loadChoices());
  }

  @override
  void dispose() {
    widget.grid._leave(_p.id);
    super.dispose();
  }

  Future<void> _loadChoices() async {
    final p = _p;
    final grid = widget.grid;
    final texts = <String>[];
    for (var i = 0; i <= _steps; i++) {
      texts.add(await grid._engine.pluginValueText(grid._key, p.id, p.min + i) ?? '${i + 1}');
      if (!mounted || _p != p) return;
    }
    setState(() => _choices = texts);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: _cellWidth,
    height: _cellHeight,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: Sp.x1),
      child: ValueListenableBuilder(valueListenable: widget.value, builder: (context, v, _) => _cell(context, v)),
    ),
  );

  Widget _cell(BuildContext context, _Shown? shown) {
    final s = ref.watch(settingsProvider);
    final map = _p.range.map;
    final text = s.uiDigits(shown?.text ?? '');
    if (_p.readOnly) return _readout(context, text);

    void set(double n) => widget.grid._set(_p, map.value(n));
    final norm = map.norm(shown?.value ?? _p.defaultValue);
    Widget control(double at, {bool automated = false, ValueChanged<double>? changed, ValueChanged<double>? ended}) =>
        _isChoice
        ? _choice(context, s, map, at, text, changed ?? set, ended)
        : _knob(context, s, map, at, text, automated, changed ?? set, ended);
    if (!_p.automatable) return control(norm);
    final link = ref.read(pluginLinkProvider);
    return AutoControl(
      target: pluginTarget(widget.grid._key, _p.id),
      name: link.paramName(widget.grid._key, _p),
      value: norm,
      prepare: () => link.know(widget.grid._key, _p),
      onChanged: set,
      onType: _isChoice ? null : () => unawaited(widget.grid._type(_p)),
      builder: (context, b) => control(b.value, automated: b.automated, changed: b.onChanged, ended: b.onChangeEnd),
    );
  }

  Widget _label(BuildContext context) => ExcludeSemantics(
    child: Text(
      _p.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.type.label.copyWith(color: context.colors.text3, fontSize: 10),
    ),
  );

  Widget _readout(BuildContext context, String text) => Semantics(
    label: _p.name,
    value: text,
    child: Column(
      children: [
        SizedBox(
          height: 36,
          child: Center(
            child: ExcludeSemantics(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: context.type.mono(11).copyWith(color: context.colors.text1),
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        _label(context),
      ],
    ),
  );

  Widget _choice(
    BuildContext context,
    AppSettings s,
    ValueMap map,
    double norm,
    String text,
    ValueChanged<double> changed,
    ValueChanged<double>? ended,
  ) {
    final at = (map.value(norm) - _p.min).round().clamp(0, _steps);
    void pick(int i) {
      changed(map.norm(_p.min + i));
      ended?.call(map.norm(_p.min + i));
    }

    return Column(
      children: [
        SizedBox(
          height: 38,
          child: Center(
            child: _steps == 1
                ? Mm6Button(
                    label: text.isEmpty ? ' ' : text,
                    semanticLabel: '${_p.name}: $text',
                    dense: true,
                    selected: at == 1,
                    onPressed: () => pick(1 - at),
                  )
                : Mm6Dropdown<int>(
                    width: _cellWidth - 6,
                    height: 22,
                    value: at,
                    semanticLabel: _p.name,
                    hint: _p.name,
                    options: [
                      for (var i = 0; i <= _steps; i++) (i, s.uiDigits(_choices?[i] ?? (i == at ? text : '${i + 1}'))),
                    ],
                    onChanged: pick,
                  ),
          ),
        ),
        const SizedBox(height: 2),
        _label(context),
      ],
    );
  }

  Widget _knob(
    BuildContext context,
    AppSettings s,
    ValueMap map,
    double norm,
    String text,
    bool automated,
    ValueChanged<double> changed,
    ValueChanged<double>? ended,
  ) => Column(
    children: [
      Mm6Knob(
        value: norm,
        automated: automated,
        defaultValue: map.norm(_p.defaultValue),
        size: 36,
        bipolar: _p.min < 0 && (_p.min + _p.max).abs() < 1e-9 * (_p.max - _p.min),
        label: _p.name,
        showLabel: false,
        // Other values are the plugin's to write; it is asked for them once
        // they are set.
        valueText: (n) => text.isNotEmpty && (n - norm).abs() < 1e-9 ? text : s.uiDigits(_plain(map.value(n))),
        onType: () => unawaited(widget.grid._type(_p)),
        onChanged: changed,
        onChangeEnd: ended,
      ),
      const SizedBox(height: 2),
      _label(context),
      ExcludeSemantics(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.type.mono(10).copyWith(color: context.colors.text2),
        ),
      ),
    ],
  );

  String _plain(double v) {
    final span = _p.max - _p.min;
    final places = _p.stepped || span >= 1000
        ? 0
        : span >= 20
        ? 1
        : 2;
    return v.toStringAsFixed(places);
  }
}
