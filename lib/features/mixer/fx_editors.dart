import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dropdown.dart';
import '../../design/icon.dart';
import '../../design/knob.dart';
import '../../design/ltr_editor.dart';
import '../../design/pressable.dart';
import '../../l10n/app_localizations.dart';
import '../../model/eq_response.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../automation/auto_control.dart';
import 'fx_displays.dart';
import 'kiln_editor.dart';
import 'mixer_state.dart';

/// Parameters that do nothing with the current settings are hidden.
bool fxParamHidden(EffectSlot fx, int index) {
  switch (fx.kind) {
    case FxKind.relay:
      final sync = fx.on(RelayP.sync);
      if (index == RelayP.divL || index == RelayP.divR) return !sync;
      if (index == RelayP.timeL || index == RelayP.timeR) return sync;
    case FxKind.sweep:
      final sync = fx.on(SweepP.lfoSync);
      if (index == SweepP.lfoRate) return sync;
      if (index == SweepP.lfoDiv) return !sync;
    case FxKind.kiln:
      // Drive shapes the built-in amp only.
      if (index == KilnP.drive) return fx.file != null;
    case FxKind.tide:
      final tempo = fx.i(TideP.source) == 1;
      if (index == TideP.rate || index == TideP.shape) return !tempo;
      if (index == TideP.threshold || index == TideP.keyHpf || index == TideP.hold || index == TideP.release) {
        return tempo;
      }
  }
  return false;
}

/// A parameter value as text, in the UI's digits.
String fxValueText(BuildContext context, AppSettings s, FxParamSpec p, double v) {
  final l = L10n.of(context);
  return s.uiDigits(p.valueText(v, persian: context.type.isPersian, on: l.fxOn, off: l.fxOff));
}

/// The editor for one effect, by kind.
class FxEditor extends ConsumerWidget {
  const FxEditor({super.key, required this.effectId});
  final int effectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final at = ref.watch(projectProvider.select((p) => p.mixer.locate(effectId)));
    final kind = ref.watch(projectProvider.select((p) => p.mixer.effect(effectId)?.kind));
    if (at == null || kind == null) return const SizedBox.shrink();
    final insert = at.$1;
    final body = switch (kind) {
      FxKind.contour => ContourEditor(insert: insert, effectId: effectId),
      FxKind.press => DynamicsEditor(insert: insert, effectId: effectId, graph: FxGraph.compressor),
      FxKind.sluice => DynamicsEditor(insert: insert, effectId: effectId, graph: FxGraph.gate),
      FxKind.ceiling || FxKind.tame => DynamicsEditor(insert: insert, effectId: effectId),
      FxKind.tide => DynamicsEditor(insert: insert, effectId: effectId, graph: FxGraph.pump),
      FxKind.prism => AnalyzerEditor(insert: insert, effectId: effectId),
      FxKind.trace => ScopeEditor(insert: insert, effectId: effectId),
      FxKind.fork => TunerEditor(insert: insert, effectId: effectId),
      FxKind.kiln => KilnEditor(insert: insert, effectId: effectId),
      _ => GenericFxEditor(effectId: effectId),
    };
    // Effect panels keep the hardware (left-to-right) layout, like synths.
    return LtrEditor(
      child: AtLeast(min: fxEditorMinSize(kind), child: body),
    );
  }
}

/// Lays [child] out at no less than [min]; when the space is smaller (a
/// small workspace) the child scrolls instead of squeezing.
class AtLeast extends StatelessWidget {
  const AtLeast({super.key, required this.min, required this.child});
  final Size min;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth >= min.width && box.maxHeight >= min.height) return child;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SingleChildScrollView(
          child: SizedBox(
            width: math.max(box.maxWidth, min.width),
            height: math.max(box.maxHeight, min.height),
            child: child,
          ),
        ),
      );
    },
  );
}

// ---- controls -------------------------------------------------------------------

/// One parameter: knob, choice or switch, bound to the project.
class FxParamControl extends ConsumerWidget {
  const FxParamControl({super.key, required this.effectId, required this.index, this.size = 34, this.width = 68});

  final int effectId;
  final int index;
  final double size;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fx = ref.watch(projectProvider.select((p) => p.mixer.effect(effectId)));
    if (fx == null || index >= fx.spec.params.length) return const SizedBox.shrink();
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final pn = ref.read(projectProvider.notifier);
    final spec = fx.spec.params[index];
    final persian = t.isPersian;
    final label = s.uiDigits(spec.label(persian: persian));
    final value = fx.v(index);
    final captionText = persian ? label : label.toUpperCase();
    final captionStyle = t.label.copyWith(color: c.text3, fontSize: 10);
    final caption = Text(captionText, maxLines: 1, overflow: TextOverflow.ellipsis, style: captionStyle);
    // A control is as wide as its full caption: labels are never cut.
    final width = math.max(this.width, _textWidth(context, captionText, captionStyle) + 6);

    switch (spec.kind) {
      case FxParamKind.toggle:
        return SizedBox(
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              caption,
              const SizedBox(height: Sp.x1),
              Mm6Button(
                label: value >= 0.5 ? L10n.of(context).fxOn : L10n.of(context).fxOff,
                selected: value >= 0.5,
                height: 22,
                dense: true,
                semanticLabel: label,
                onPressed: () => pn.setEffectParam(effectId, index, value >= 0.5 ? 0 : 1),
              ),
            ],
          ),
        );
      case FxParamKind.choice:
        final options = [
          for (var k = 0; k < spec.choices.length; k++) (k, s.uiDigits(spec.choiceLabel(k, persian: persian))),
        ];
        final w = math.max(width, 96.0);
        return SizedBox(
          width: w,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              caption,
              const SizedBox(height: Sp.x1),
              Mm6Dropdown<int>(
                value: value.round(),
                options: options,
                width: w,
                height: 22,
                hint: label,
                onChanged: (v) => pn.setEffectParam(effectId, index, v.toDouble()),
              ),
            ],
          ),
        );
      case FxParamKind.continuous:
      case FxParamKind.integer:
        return AutoControl(
          target: fxTarget(effectId, index),
          name: '${fx.spec.name} · $label',
          value: spec.toNorm(value),
          onChanged: (n) => pn.setEffectParam(effectId, index, spec.fromNorm(n)),
          onChangeEnd: (_) => pn.seal(),
          builder: (context, b) => SizedBox(
            width: width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Mm6Knob(
                  value: b.value,
                  automated: b.automated,
                  defaultValue: spec.toNorm(spec.def),
                  size: size,
                  bipolar: spec.min < 0 && spec.max > 0,
                  label: label,
                  showLabel: false,
                  valueText: (n) => fxValueText(context, s, spec, spec.fromNorm(n)),
                  onChanged: b.onChanged,
                  onChangeEnd: b.onChangeEnd,
                ),
                const SizedBox(height: 2),
                caption,
                Text(
                  fxValueText(context, s, spec, spec.fromNorm(b.value)),
                  maxLines: 1,
                  style: t.mono(10).copyWith(color: c.text2),
                ),
              ],
            ),
          ),
        );
    }
  }
}

double _textWidth(BuildContext context, String text, TextStyle style) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final w = tp.width;
  tp.dispose();
  return w;
}

/// Every visible parameter of an effect in table order.
class FxControlGrid extends ConsumerWidget {
  const FxControlGrid({super.key, required this.effectId, this.only, this.skip = const {}});

  final int effectId;

  /// Restrict to these indices (null = all).
  final List<int>? only;
  final Set<int> skip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fx = ref.watch(projectProvider.select((p) => p.mixer.effect(effectId)));
    if (fx == null) return const SizedBox.shrink();
    final indices = only ?? [for (var i = 0; i < fx.spec.params.length; i++) i];
    return Wrap(
      spacing: Sp.x2,
      runSpacing: Sp.x3,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        for (final i in indices)
          if (!skip.contains(i) && !fxParamHidden(fx, i)) FxParamControl(effectId: effectId, index: i),
      ],
    );
  }
}

class GenericFxEditor extends ConsumerWidget {
  const GenericFxEditor({super.key, required this.effectId});
  final int effectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(projectProvider.select((p) => p.mixer.effect(effectId)?.kind));
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Sp.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FxControlGrid(effectId: effectId),
          if (kind == FxKind.ember) ...[
            const SizedBox(height: Sp.x3),
            Text(l.fxLatency(s.uiDigits('23')), style: context.type.xs.copyWith(color: context.colors.text3)),
          ],
        ],
      ),
    );
  }
}

// ---- Contour ----------------------------------------------------------------------

class ContourEditor extends ConsumerStatefulWidget {
  const ContourEditor({super.key, required this.insert, required this.effectId});
  final int insert;
  final int effectId;

  @override
  ConsumerState<ContourEditor> createState() => _ContourEditorState();
}

class _ContourEditorState extends ConsumerState<ContourEditor> {
  int _band = 3;

  @override
  Widget build(BuildContext context) {
    final fx = ref.watch(projectProvider.select((p) => p.mixer.effect(widget.effectId)));
    if (fx == null) return const SizedBox.shrink();
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final c = context.colors;
    final pn = ref.read(projectProvider.notifier);
    final b = _band;
    final type = fx.i(ContourP.band(b, ContourP.type));
    final bandOn = fx.on(ContourP.band(b, ContourP.on));
    int idx(int field) => ContourP.band(b, field);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Sp.x2, Sp.x2, Sp.x2, 0),
            child: FxLiveHost(
              insert: widget.insert,
              effectId: widget.effectId,
              fps: 24,
              poll: (live) => live.pollSpectrum(fftSize: 8192, points: 192),
              builder: (context, live) =>
                  ContourGraph(fx: fx, live: live, band: b, onSelect: (v) => setState(() => _band = v)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.x2, Sp.x2, Sp.x2, 0),
          child: Row(
            children: [
              for (var k = 0; k < ContourP.bands; k++) ...[
                _BandTab(
                  label: s.uiDigits('${k + 1}'),
                  color: c.paletteAt(k),
                  on: fx.on(ContourP.band(k, ContourP.on)),
                  selected: k == b,
                  hint: l.fxBandN(s.uiDigits('${k + 1}')),
                  onTap: () => setState(() => _band = k),
                ),
                const SizedBox(width: 2),
              ],
              const SizedBox(width: Sp.x2),
              Expanded(
                child: Text(
                  l.fxEqHint,
                  style: context.type.xs.copyWith(color: c.text3),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  // The editor is laid out left-to-right; the hint is prose.
                  textDirection: context.type.isPersian ? TextDirection.rtl : TextDirection.ltr,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(Sp.x2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l.fxBandN(s.uiDigits('${b + 1}')),
                    style: context.type.label.copyWith(color: c.text3, fontSize: 10),
                  ),
                  const SizedBox(height: Sp.x1),
                  Mm6Button(
                    icon: Mm6Icons.power,
                    iconSize: 13,
                    selected: bandOn,
                    height: 22,
                    minWidth: 28,
                    semanticLabel: l.fxBandN(s.uiDigits('${b + 1}')),
                    onPressed: () => pn.setEffectParam(widget.effectId, idx(ContourP.on), bandOn ? 0 : 1),
                  ),
                ],
              ),
              const SizedBox(width: Sp.x2),
              FxParamControl(effectId: widget.effectId, index: idx(ContourP.type), width: 104),
              const SizedBox(width: Sp.x2),
              FxParamControl(effectId: widget.effectId, index: idx(ContourP.freq)),
              if (contourUsesGain(type)) FxParamControl(effectId: widget.effectId, index: idx(ContourP.gain)),
              FxParamControl(effectId: widget.effectId, index: idx(ContourP.q)),
              if (contourIsCut(type)) FxParamControl(effectId: widget.effectId, index: idx(ContourP.slope), width: 96),
              const Spacer(),
              FxParamControl(effectId: widget.effectId, index: ContourP.output),
            ],
          ),
        ),
      ],
    );
  }
}

class _BandTab extends StatelessWidget {
  const _BandTab({
    required this.label,
    required this.color,
    required this.on,
    required this.selected,
    required this.hint,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool on;
  final bool selected;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      label: hint,
      chosen: selected,
      onPressed: onTap,
      builder: (context, _, focused) => Container(
        width: 24,
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? color : c.surface2,
          borderRadius: Radii.controlBr,
          border: Border.all(
            color: focused
                ? c.accent
                : selected
                ? c.text1
                : c.hairline,
            width: focused || selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: context.type.mono(10, weight: FontWeight.w700).copyWith(color: on ? c.bg : c.text2),
        ),
      ),
    );
  }
}

/// The interactive EQ curve: drag handles (frequency, gain), wheel for Q,
/// double-click toggles a band.
class ContourGraph extends ConsumerStatefulWidget {
  const ContourGraph({super.key, required this.fx, required this.live, required this.band, required this.onSelect});

  final EffectSlot fx;
  final FxLive? live;
  final int band;
  final ValueChanged<int> onSelect;

  @override
  ConsumerState<ContourGraph> createState() => _ContourGraphState();
}

class _ContourGraphState extends ConsumerState<ContourGraph> {
  int? _drag;
  Offset? _down;
  ContourResponse? _response;
  EffectSlot? _responseFor;
  double _sampleRate = 48000;

  ContourResponse _resp() {
    final sr = widget.live?.sampleRate.toDouble() ?? 48000;
    if (_response == null || !identical(_responseFor, widget.fx) || sr != _sampleRate) {
      _sampleRate = sr;
      _responseFor = widget.fx;
      _response = ContourResponse(widget.fx, sr);
    }
    return _response!;
  }

  int? _hit(Offset p, Size size) {
    final r = _resp();
    int? best;
    var bestD = 14.0 * 14.0;
    for (var b = 0; b < ContourP.bands; b++) {
      final d = (EqCurvePainter.handle(widget.fx, r, b, size) - p).distanceSquared;
      if (d < bestD) {
        bestD = d;
        best = b;
      }
    }
    return best;
  }

  void _moveBand(int b, Offset p, Size size) {
    final fx = widget.fx;
    final type = fx.i(ContourP.band(b, ContourP.type));
    final values = <int, double>{ContourP.band(b, ContourP.freq): xToHz(p.dx, size.width)};
    if (contourUsesGain(type)) values[ContourP.band(b, ContourP.gain)] = EqCurvePainter.yToDb(p.dy, size.height);
    if (!fx.on(ContourP.band(b, ContourP.on))) values[ContourP.band(b, ContourP.on)] = 1;
    ref.read(projectProvider.notifier).setEffectParams(fx.id, values, mergeKey: 'eq:${fx.id}:$b');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final pn = ref.read(projectProvider.notifier);
    final colors = FxDisplayColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        return Listener(
          onPointerSignal: (e) {
            if (e is! PointerScrollEvent) return;
            final b = _hit(e.localPosition, size) ?? widget.band;
            final qi = ContourP.band(b, ContourP.q);
            final q = widget.fx.v(qi) * (e.scrollDelta.dy < 0 ? 1.12 : 1 / 1.12);
            widget.onSelect(b);
            pn.setEffectParam(widget.fx.id, qi, q, mergeKey: 'eq-q:${widget.fx.id}:$b');
          },
          child: GestureDetector(
            excludeFromSemantics: true,
            onTapDown: (d) {
              final b = _hit(d.localPosition, size);
              if (b != null) widget.onSelect(b);
            },
            onDoubleTapDown: (d) => _down = d.localPosition,
            onDoubleTap: () {
              final b = _down == null ? null : _hit(_down!, size);
              if (b == null) return;
              final oi = ContourP.band(b, ContourP.on);
              pn.setEffectParam(widget.fx.id, oi, widget.fx.on(oi) ? 0 : 1);
            },
            onPanStart: (d) {
              _drag = _hit(d.localPosition, size);
              if (_drag != null) widget.onSelect(_drag!);
            },
            onPanUpdate: (d) {
              if (_drag != null) _moveBand(_drag!, d.localPosition, size);
            },
            onPanEnd: (_) {
              _drag = null;
              pn.seal();
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.precise,
              child: RepaintBoundary(
                child: CustomPaint(
                  size: size,
                  painter: EqCurvePainter(
                    response: _resp(),
                    fx: widget.fx,
                    selectedBand: widget.band,
                    colors: colors,
                    digits: s.uiDigits,
                    live: widget.live,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---- dynamics ---------------------------------------------------------------------

/// The graph a dynamics editor shows.
enum FxGraph { none, compressor, gate, pump }

/// Compressor, gate, limiter, ducker and de-esser: a graph, live meters
/// and the controls.
class DynamicsEditor extends ConsumerWidget {
  const DynamicsEditor({super.key, required this.insert, required this.effectId, this.graph = FxGraph.none});

  final int insert;
  final int effectId;
  final FxGraph graph;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fx = ref.watch(projectProvider.select((p) => p.mixer.effect(effectId)));
    if (fx == null) return const SizedBox.shrink();
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final c = context.colors;
    final t = context.type;
    final colors = FxDisplayColors.of(context);

    // Readout layout per kind: 0 = reduction; then levels.
    final levels = switch (fx.kind) {
      FxKind.press || FxKind.ceiling => [(l.fxIn, 1), (l.fxOut, 2)],
      FxKind.sluice || FxKind.tide => [(l.fxKey, 1)],
      FxKind.tame => [(l.fxKey, 1)],
      _ => <(String, int)>[],
    };

    // Sidechain status for effects that can listen to another insert.
    final scSources = ref.watch(
      projectProvider.select((p) {
        final m = p.mixer;
        return [
          for (final k in m.sourcesOf(insert))
            if (m[k].route(insert)!.sidechain) insertName(l, s, m[k], k),
        ].join(t.isPersian ? '، ' : ', ');
      }),
    );
    final wantsSidechain = switch (fx.kind) {
      FxKind.press => fx.i(PressP.key) == 1,
      FxKind.sluice => fx.i(SluiceP.key) == 1,
      FxKind.tide => fx.i(TideP.source) == 0,
      _ => false,
    };

    return FxLiveHost(
      insert: insert,
      effectId: effectId,
      poll: (live) => live.pollReadouts(),
      builder: (context, live) {
        final graphWidget = switch (graph) {
          FxGraph.compressor => CustomPaint(
            painter: TransferPainter(
              threshold: fx.v(PressP.threshold),
              curve: (x) =>
                  x +
                  compressDb(x, fx.v(PressP.threshold), fx.v(PressP.ratio), fx.v(PressP.knee)) +
                  fx.v(PressP.makeup),
              colors: colors,
              digits: s.uiDigits,
              live: live,
            ),
          ),
          FxGraph.gate => CustomPaint(
            painter: TransferPainter(
              threshold: fx.v(SluiceP.threshold),
              curve: (x) => x >= fx.v(SluiceP.threshold) ? x : x + fx.v(SluiceP.range),
              colors: colors,
              digits: s.uiDigits,
              live: live,
              floorDb: -80,
            ),
          ),
          FxGraph.pump when fx.i(TideP.source) == 1 => CustomPaint(
            painter: PumpPainter(depth: fx.v(TideP.depth), shape: fx.v(TideP.shape), colors: colors),
          ),
          _ => null,
        };
        return Padding(
          padding: const EdgeInsets.all(Sp.x3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (graphWidget != null) ...[
                      SizedBox(width: 180, child: RepaintBoundary(child: graphWidget)),
                      const SizedBox(width: Sp.x3),
                    ],
                    _MeterColumn(
                      label: 'GR',
                      child: GrMeter(live: live),
                    ),
                    for (final (label, i) in levels) ...[
                      const SizedBox(width: Sp.x2),
                      _MeterColumn(
                        label: label,
                        child: LevelBar(live: live, readout: i),
                      ),
                    ],
                    if (fx.kind == FxKind.sluice) ...[const SizedBox(width: Sp.x2), _GateLed(live: live)],
                    const SizedBox(width: Sp.x3),
                    Expanded(
                      child: SingleChildScrollView(child: FxControlGrid(effectId: effectId)),
                    ),
                  ],
                ),
              ),
              if (wantsSidechain) ...[
                const SizedBox(height: Sp.x2),
                Text(
                  scSources.isEmpty ? l.fxNoSidechain : l.fxSidechainFrom(scSources),
                  maxLines: 2,
                  style: t.xs.copyWith(color: scSources.isEmpty ? c.recordText : c.text2),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _MeterColumn extends StatelessWidget {
  const _MeterColumn({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(label, style: context.type.label.copyWith(color: context.colors.text3, fontSize: 10)),
      const SizedBox(height: Sp.x1),
      Expanded(child: child),
    ],
  );
}

class _GateLed extends StatelessWidget {
  const _GateLed({required this.live});
  final FxLive live;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    return ListenableBuilder(
      listenable: live,
      builder: (context, _) {
        final open = live.readout(2) >= 0.5;
        return Column(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: open ? c.meterLow : c.meterOff,
                borderRadius: BorderRadius.circular(2),
                border: Border.all(color: c.hairline),
              ),
            ),
            const SizedBox(height: 2),
            Text(open ? l.fxGateOpen : l.fxGateClosed, style: context.type.xs.copyWith(color: c.text3)),
          ],
        );
      },
    );
  }
}

// ---- analyzers --------------------------------------------------------------------

class AnalyzerEditor extends ConsumerStatefulWidget {
  const AnalyzerEditor({super.key, required this.insert, required this.effectId});
  final int insert;
  final int effectId;

  @override
  ConsumerState<AnalyzerEditor> createState() => _AnalyzerEditorState();
}

class _AnalyzerEditorState extends ConsumerState<AnalyzerEditor> {
  final _state = SpectrumState();

  @override
  Widget build(BuildContext context) {
    final fx = ref.watch(projectProvider.select((p) => p.mixer.effect(widget.effectId)));
    if (fx == null) return const SizedBox.shrink();
    final s = ref.watch(settingsProvider);
    final fft = 2048 << fx.i(PrismP.resolution);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Sp.x2, Sp.x2, Sp.x2, 0),
            child: FxLiveHost(
              insert: widget.insert,
              effectId: widget.effectId,
              poll: (live) => live.pollSpectrum(fftSize: fft, points: 320, channel: fx.i(PrismP.channel)),
              builder: (context, live) => RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: SpectrumPainter(
                    live: live,
                    colors: FxDisplayColors.of(context),
                    digits: s.uiDigits,
                    slope: fx.v(PrismP.slope),
                    floorDb: fx.v(PrismP.floor),
                    hold: fx.on(PrismP.hold),
                    state: _state,
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(Sp.x2),
          child: FxControlGrid(effectId: widget.effectId),
        ),
      ],
    );
  }
}

class ScopeEditor extends ConsumerWidget {
  const ScopeEditor({super.key, required this.insert, required this.effectId});
  final int insert;
  final int effectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fx = ref.watch(projectProvider.select((p) => p.mixer.effect(effectId)));
    if (fx == null) return const SizedBox.shrink();
    return FxLiveHost(
      insert: insert,
      effectId: effectId,
      poll: (live) {
        final frames = (fx.v(TraceP.window) * live.sampleRate / 1000).round().clamp(32, 8192);
        live.pollScope(fx.on(TraceP.trigger) ? frames * 2 : frames);
      },
      builder: (context, live) {
        final frames = (fx.v(TraceP.window) * live.sampleRate / 1000).round().clamp(32, 8192);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Sp.x2, Sp.x2, Sp.x2, 0),
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: ScopePainter(
                      live: live,
                      colors: FxDisplayColors.of(context),
                      frames: frames,
                      gainDb: fx.v(TraceP.gain),
                      vector: fx.i(TraceP.mode) == 1,
                      trigger: fx.on(TraceP.trigger),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Sp.x2),
              child: FxControlGrid(effectId: effectId),
            ),
          ],
        );
      },
    );
  }
}

class TunerEditor extends ConsumerWidget {
  const TunerEditor({super.key, required this.insert, required this.effectId});
  final int insert;
  final int effectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fx = ref.watch(projectProvider.select((p) => p.mixer.effect(effectId)));
    if (fx == null) return const SizedBox.shrink();
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final c = context.colors;
    final t = context.type;
    final a4 = fx.v(ForkP.reference);
    return FxLiveHost(
      insert: insert,
      effectId: effectId,
      fps: 15,
      poll: (live) => live.pollPitch(),
      builder: (context, live) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListenableBuilder(
              listenable: live,
              builder: (context, _) {
                final hz = live.pitch.hz;
                final note = hz > 0 ? noteOf(hz, a4) : null;
                final cents = note?.cents;
                return Column(
                  children: [
                    const SizedBox(height: Sp.x2),
                    Text(
                      note == null ? '—' : s.uiDigits('${note.name}${note.octave}'),
                      style: t
                          .mono(28, weight: FontWeight.w600)
                          .copyWith(color: note == null ? c.text3 : (cents!.abs() < 3 ? c.text1 : c.accentText)),
                    ),
                    Text(
                      note == null
                          ? l.fxTunerNoPitch
                          : s.uiDigits(
                              // The signed number is an LTR isolate so Persian
                              // text around it cannot reorder its sign.
                              '${hz.toStringAsFixed(1)} Hz · '
                              '${l.fxTunerCents('\u2066${cents! >= 0 ? '+' : ''}${cents.round()}\u2069')}',
                            ),
                      style: t.xs.copyWith(color: c.text2),
                    ),
                    Expanded(
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: TunerPainter(cents: cents, active: note != null, colors: FxDisplayColors.of(context)),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(Sp.x2),
            child: FxControlGrid(effectId: effectId),
          ),
        ],
      ),
    );
  }
}
