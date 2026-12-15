import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/icon.dart';
import '../../design/knob.dart';
import '../../l10n/app_localizations.dart';
import '../../model/automation.dart' show fxMixTarget;
import '../../model/project_notifier.dart';
import '../automation/auto_control.dart';
import 'fx_editors.dart';
import 'mixer_state.dart';

/// A movable, resizable effect editor over the workspace. Several can be
/// open; clicking one brings it to the front. It closes itself when its
/// effect goes away (removed, undone, another project).
class FxWindowFrame extends ConsumerWidget {
  const FxWindowFrame({super.key, required this.window, required this.bounds, required this.front});

  final FxWindow window;
  final Size bounds;
  final bool front;

  /// Keeps a window inside the workspace and no smaller than its editor
  /// needs (a workspace smaller than that wins; the editor then scrolls).
  Rect _clamp(Rect r, Size min) {
    final w = r.width.clamp(math.min(min.width, bounds.width), math.max(min.width, bounds.width)).toDouble();
    final h = r.height.clamp(math.min(min.height, bounds.height), math.max(min.height, bounds.height)).toDouble();
    final fw = math.min(w, bounds.width), fh = math.min(h, bounds.height);
    final left = r.left.clamp(0.0, math.max(0.0, bounds.width - fw)).toDouble();
    final top = r.top.clamp(0.0, math.max(0.0, bounds.height - fh)).toDouble();
    return Rect.fromLTWH(left, top, fw, fh);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = window.effectId;
    final at = ref.watch(projectProvider.select((p) => p.mixer.locate(id)));
    final fx = ref.watch(projectProvider.select((p) => p.mixer.effect(id)));
    final wn = ref.read(fxWindowsProvider.notifier);
    if (at == null || fx == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => wn.close(id));
      return const SizedBox.shrink();
    }
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final pn = ref.read(projectProvider.notifier);
    final insertLabel = ref.watch(projectProvider.select((p) => insertName(l, s, p.mixer[at.$1], at.$1)));
    final min = fxWindowMinSize(fx.kind);
    final r = _clamp(window.rect, min);
    final title = fxTitle(fx.spec, persian: t.isPersian);

    final header = MouseRegion(
      cursor: SystemMouseCursors.move,
      child: GestureDetector(
        onPanStart: (_) => wn.front(id),
        onPanUpdate: (d) => wn.reshape(id, (r) => _clamp(r.shift(d.delta), min)),
        child: Container(
          height: 30,
          padding: const EdgeInsetsDirectional.only(start: Sp.x2, end: Sp.x1),
          decoration: BoxDecoration(
            color: c.surface2,
            border: Border(bottom: BorderSide(color: c.hairline)),
          ),
          child: Row(
            children: [
              Mm6Icon(Mm6Icons.grip, size: 14, color: c.text3),
              const SizedBox(width: Sp.x1),
              Mm6Button(
                icon: Mm6Icons.power,
                iconSize: 13,
                selected: fx.enabled,
                hint: l.mixEffectPower,
                semanticLabel: l.mixEffectPower,
                height: 20,
                minWidth: 22,
                onPressed: () => pn.setEffectEnabled(id, !fx.enabled),
              ),
              const SizedBox(width: Sp.x2),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.sm.copyWith(color: fx.enabled ? c.text1 : c.text3, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: Sp.x2),
              Flexible(
                child: Text(
                  '${insertNumber(s, at.$1)} · $insertLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.xs.copyWith(color: c.text3),
                ),
              ),
              const Spacer(),
              AutoControl(
                target: fxMixTarget(id),
                name: '${fx.spec.name} · ${l.mixSlotMix}',
                value: fx.mix,
                onChanged: (v) => pn.setEffectMix(id, v),
                onChangeEnd: (_) => pn.seal(),
                builder: (context, b) => Mm6Knob(
                  value: b.value,
                  automated: b.automated,
                  defaultValue: 1,
                  size: 20,
                  label: l.mixSlotMix,
                  showLabel: false,
                  valueText: (v) => s.uiDigits('${(v * 100).round()}%'),
                  onChanged: b.onChanged,
                  onChangeEnd: b.onChangeEnd,
                ),
              ),
              const SizedBox(width: Sp.x1),
              Mm6Button(
                icon: Mm6Icons.close,
                iconSize: 13,
                hint: l.fxClose,
                semanticLabel: l.fxClose,
                height: 22,
                minWidth: 22,
                onPressed: () => wn.close(id),
              ),
            ],
          ),
        ),
      ),
    );

    return Positioned.fromRect(
      rect: r,
      child: Listener(
        onPointerDown: (_) => wn.front(id),
        child: Semantics(
          container: true,
          label: l.fxWindowHint(title, insertLabel),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: Radii.panelBr,
              // Hairline rings instead of a drop shadow.
              border: Border.all(color: c.bg, width: 2),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: c.surface1,
                      borderRadius: Radii.panelBr,
                      border: Border.all(color: front ? c.accent : c.hairline),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header,
                        Expanded(child: FxEditor(effectId: id)),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeDownRight,
                    child: GestureDetector(
                      onPanUpdate: (d) => wn.reshape(
                        id,
                        (r) => _clamp(Rect.fromLTWH(r.left, r.top, r.width + d.delta.dx, r.height + d.delta.dy), min),
                      ),
                      child: SizedBox(width: 14, height: 14, child: CustomPaint(painter: _GripPainter(c.text3))),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GripPainter extends CustomPainter {
  _GripPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var i = 1; i <= 3; i++) {
      final o = i * 3.5;
      canvas.drawLine(Offset(size.width - o, size.height - 2), Offset(size.width - 2, size.height - o), p);
    }
  }

  @override
  bool shouldRepaint(_GripPainter old) => old.color != color;
}
