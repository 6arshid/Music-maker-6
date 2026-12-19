import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/announce.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/check.dart';
import '../../design/icon.dart';
import '../../design/logo.dart';
import '../../design/spoken.dart';
import '../../l10n/app_localizations.dart';
import '../../services/phone_link.dart' show onMobile;
import '../narration/narration_prefs.dart';
import '../project/project_actions.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/shortcuts_state.dart';
import '../workspace/panel_focus.dart';
import '../workspace/workspace_state.dart';
import 'formats.dart';
import 'tour_spot.dart';

/// Set once the user does not want the tour at the start any more.
const tourHiddenKey = 'tour.hide';

/// Shows the tour when the app starts, until the user has ticked "Don't
/// show again" or has been through it.
Future<void> showTourAtStart(BuildContext context, WidgetRef ref) async {
  // It speaks of the mouse and of keys.
  if (onMobile) return;
  if (ref.read(sharedPreferencesProvider).getBool(tourHiddenKey) ?? false) return;
  await showTour(context, ref);
}

/// What the user goes on to from the tour.
enum _After { openProject, sampleSong }

/// Leads through the window, a part at a time. It opens the panels it talks
/// about; afterwards the layout is as it was.
Future<void> showTour(BuildContext context, WidgetRef ref) async {
  final workspace = ref.read(workspaceProvider.notifier);
  final panels = ref.read(panelFocusProvider.notifier);
  final used = ref.read(panelFocusProvider);
  workspace.hold();
  final _After? after;
  try {
    after = await Navigator.of(context).push<_After>(_TourRoute(context.motion(Motion.normal)));
  } finally {
    workspace.release();
    panels.used(used);
  }
  if (after == null || !context.mounted) return;
  final actions = ProjectActions(context, ref);
  await (after == _After.openProject ? actions.open() : actions.openSampleSong());
}

class _TourRoute extends PopupRoute<_After> {
  _TourRoute(this.transitionDuration);

  @override
  final Duration transitionDuration;

  /// The tour draws its own, with an opening in it.
  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => null;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> _) => FadeTransition(
    opacity: CurvedAnimation(parent: animation, curve: Motion.curve),
    child: const Tour(),
  );
}

class _Step {
  const _Step(this.title, this.text, {this.at, this.width = 400, this.body});

  final String title;
  final String text;

  /// A [TourPlace] or a [PanelId]; null = the middle of the window.
  final Object? at;
  final double width;

  /// More than the text.
  final WidgetBuilder? body;
}

class Tour extends ConsumerStatefulWidget {
  const Tour({super.key});

  @override
  ConsumerState<Tour> createState() => _TourState();
}

class _TourState extends ConsumerState<Tour> with SingleTickerProviderStateMixin {
  late final SharedPreferences _prefs = ref.read(sharedPreferencesProvider);
  late final _shown = AnimationController(vsync: this);
  final _next = FocusNode(debugLabel: 'tour next');
  final _scroll = ScrollController();

  int _at = 0;

  /// The part of the window the step is about, in the tour's own space.
  Rect? _hole;

  /// The card waits for its place.
  bool _placed = false;
  late bool _hide = _prefs.getBool(tourHiddenKey) ?? false;

  /// The user has set [_hide] themselves: the end of the tour leaves it.
  bool _chosen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_follow);
  }

  @override
  void dispose() {
    _shown.dispose();
    _next.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Looks where the part is after every frame: a panel that has just been
  /// opened is there one frame later, and the window may change its size.
  /// Asks for no frames itself.
  void _follow(Duration _) {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback(_follow);
    final hole = _find(_steps(L10n.of(context))[_at].at);
    if (_placed && hole == _hole) return;
    if (!_placed) {
      _next.requestFocus();
      _shown.duration = context.motion(Motion.normal);
      unawaited(_shown.forward(from: 0));
    }
    setState(() {
      _hole = hole;
      _placed = true;
    });
  }

  Rect? _find(Object? spot) {
    final own = context.findRenderObject();
    final box = spot == null ? null : ref.read(tourSpotsProvider).boxOf(spot);
    if (box == null || own is! RenderBox || !own.hasSize) return null;
    // Both lie in the scaled interface: its scale drops out.
    final rect = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
    final hole = Rect.fromPoints(own.globalToLocal(rect.topLeft), own.globalToLocal(rect.bottomRight));
    final seen = hole.intersect(Offset.zero & own.size);
    return seen.width < 8 || seen.height < 8 ? null : seen;
  }

  void _setHidden(bool hide) {
    setState(() => _hide = hide);
    unawaited(_prefs.setBool(tourHiddenKey, hide));
  }

  void _go(int to) {
    final l = L10n.of(context);
    final steps = _steps(l);
    if (to < 0 || to >= steps.length || to == _at) return;
    final step = steps[to];
    _arrange(step);
    setState(() {
      _at = to;
      _placed = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _shown.value = 0;
    // Been through it: once is enough, unless the user says otherwise.
    if (to == steps.length - 1 && !_hide && !_chosen) _setHidden(true);
    announce(context, '${_stepText(l, to, steps.length)}. ${step.title}. ${step.text}');
  }

  /// The layout of the first start, so that no window floats over what is
  /// shown; where there is little room, the panel has all of it.
  void _arrange(_Step step) {
    final workspace = ref.read(workspaceProvider.notifier)..reset();
    if (step.at case final PanelId panel) {
      workspace.show(panel);
      final room = MediaQuery.sizeOf(context);
      if (room.width < 1280 || room.height < 720) workspace.toggleMaximize(panel);
    }
  }

  void _end([_After? after]) => Navigator.of(context).pop(after);

  String _stepText(L10n l, int at, int count) {
    final s = ref.read(settingsProvider);
    return l.tourStep(s.uiDigits('${at + 1}'), s.uiDigits('$count'));
  }

  List<_Step> _steps(L10n l) => [
    _Step(l.tourWelcome, l.tourWelcomeText, width: 460, body: (_) => _Aside(l.tourWelcomeKeys)),
    _Step(
      l.tourTransport,
      l.tourTransportText,
      at: TourPlace.transport,
      body: (_) => const _Keys([AppCommand.playStop, AppCommand.songMode, AppCommand.record]),
    ),
    _panel(l.tourRack, l.tourRackText, PanelId.channelRack),
    _panel(l.tourBrowser, l.tourBrowserText, PanelId.browser),
    _panel(l.tourPiano, l.tourPianoText, PanelId.pianoRoll),
    _panel(l.tourPlaylist, l.tourPlaylistText, PanelId.playlist),
    _panel(l.tourMixer, l.tourMixerText, PanelId.mixer),
    if (ref.read(narrationPrefsProvider).enabled) _panel(l.tourNarration, l.tourNarrationText, PanelId.narration),
    if (panelAvailable(PanelId.assistant)) _panel(l.tourAssistant, l.tourAssistantText, PanelId.assistant),
    _Step(
      l.tourProjects,
      '',
      at: TourPlace.menu,
      width: 560,
      body: (_) => FormatsTable(onOpen: () => _end(_After.openProject)),
    ),
    _Step(
      l.tourEnd,
      l.tourEndText,
      at: TourPlace.hints,
      width: 460,
      body: (_) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Way(
            icon: Mm6Icons.song,
            label: l.menuSampleSong,
            text: l.guideSampleHint,
            onPressed: () => _end(_After.sampleSong),
          ),
          const SizedBox(height: Sp.x2),
          _Way(
            icon: Mm6Icons.open,
            label: l.tourOpenProject,
            text: l.tourOpenProjectHint,
            onPressed: () => _end(_After.openProject),
          ),
        ],
      ),
    ),
  ];

  _Step _panel(String title, String text, PanelId panel) => _Step(
    title,
    text,
    at: panel,
    body: (context) => _Keys([panelCommand(panel)], label: L10n.of(context).tourKeyPanel),
  );

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final steps = _steps(l);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final step = steps[_at];
    final last = _at == steps.length - 1;
    void forward() => _go(_at + 1);
    void back() => _go(_at - 1);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _end,
        SingleActivator(rtl ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight): forward,
        SingleActivator(rtl ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft): back,
      },
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(
              builder: (context, box) => TweenAnimationBuilder<Rect?>(
                // With nothing to point at, the opening closes in the middle.
                tween: RectTween(end: _hole ?? (box.biggest.center(Offset.zero) & Size.zero)),
                duration: context.motion(Motion.slow),
                curve: Motion.curve,
                builder: (_, hole, _) => CustomPaint(
                  painter: _Scrim(hole!, c.bg.withValues(alpha: 0.72), c.accent),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            CustomSingleChildLayout(
              delegate: _Beside(_hole, step.width),
              child: FadeTransition(
                opacity: CurvedAnimation(parent: _shown, curve: Motion.curve),
                child: IgnorePointer(
                  ignoring: !_placed,
                  child: _card(l, steps, step, last: last, forward: forward, back: back),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(
    L10n l,
    List<_Step> steps,
    _Step step, {
    required bool last,
    required VoidCallback forward,
    required VoidCallback back,
  }) {
    final c = context.colors;
    final t = context.type;
    final first = _at == 0;
    return FocusScope(
      autofocus: true,
      child: SpokenGroup(
        label: '${l.tourTitle}: ${step.title}',
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.surface1,
            borderRadius: Radii.panelBr,
            border: Border.all(color: c.hairline),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 40,
                padding: const EdgeInsetsDirectional.only(start: Sp.x4, end: Sp.x2),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: c.hairline)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        label: _stepText(l, _at, steps.length),
                        child: ExcludeSemantics(
                          child: _Progress(at: _at, count: steps.length),
                        ),
                      ),
                    ),
                    const SizedBox(width: Sp.x3),
                    Mm6Button(
                      label: last ? l.settingsClose : l.tourSkip,
                      hint: last ? null : l.tourSkipHint,
                      dense: true,
                      onPressed: _end,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(Sp.x4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (first) ...[
                        const Align(alignment: AlignmentDirectional.centerStart, child: Logo6(size: 48)),
                        const SizedBox(height: Sp.x3),
                      ],
                      Text(step.title, style: (first ? t.display : t.heading).copyWith(color: c.text1)),
                      const SizedBox(height: Sp.x2),
                      if (step.text.isNotEmpty) Text(step.text, style: t.body.copyWith(color: c.text2)),
                      if (step.body case final body?) ...[
                        if (step.text.isNotEmpty) const SizedBox(height: Sp.x4),
                        body(context),
                      ],
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsetsDirectional.fromSTEB(Sp.x4, Sp.x3, Sp.x3, Sp.x3),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.hairline)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Mm6Check(
                          label: l.tourHide,
                          hint: l.tourHideHint,
                          value: _hide,
                          onChanged: (v) {
                            _chosen = true;
                            _setHidden(v);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: Sp.x2),
                    // With keys: the one must not take over the state of the other.
                    if (!first) ...[
                      Mm6Button(key: const ValueKey('back'), label: l.tourBack, onPressed: back),
                      const SizedBox(width: Sp.x2),
                    ],
                    Mm6Button(
                      key: const ValueKey('next'),
                      label: first
                          ? l.tourBegin
                          : last
                          ? l.tourFinish
                          : l.tourNext,
                      primary: true,
                      tone: Mm6ButtonTone.accent,
                      focusNode: _next,
                      onPressed: last ? _end : forward,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dims the window but for [hole], which gets a line around it.
class _Scrim extends CustomPainter {
  const _Scrim(this.hole, this.dim, this.line);

  /// Empty = all of it is dimmed.
  final Rect hole;
  final Color dim;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRect(Offset.zero & size);
    final open = RRect.fromRectAndRadius(hole, const Radius.circular(Radii.panel));
    if (!hole.isEmpty) {
      path
        ..fillType = PathFillType.evenOdd
        ..addRRect(open);
    }
    canvas.drawPath(path, Paint()..color = dim);
    if (hole.shortestSide < 2) return;
    canvas.drawRRect(
      open.deflate(0.5),
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_Scrim old) => old.hole != hole || old.dim != dim || old.line != line;
}

/// Puts the card next to the part it is about: beside it, below or above,
/// wherever there is room; over its lower corner when it fills the window.
class _Beside extends SingleChildLayoutDelegate {
  const _Beside(this.hole, this.width);

  final Rect? hole;
  final double width;

  static const _gap = Sp.x3;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final room = constraints.biggest;
    return BoxConstraints(
      minWidth: math.min(width, room.width - 2 * _gap),
      maxWidth: math.min(width, room.width - 2 * _gap),
      maxHeight: math.max(0, room.height - 2 * _gap),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size card) {
    final h = hole;
    if (h == null) return Offset((size.width - card.width) / 2, (size.height - card.height) / 2);
    double within(double at, double length, double room) =>
        at.clamp(_gap, math.max(_gap, room - length - _gap)).toDouble();
    final left = h.left - _gap - card.width, right = h.right + _gap;
    final above = h.top - _gap - card.height, below = h.bottom + _gap;
    // Along a bar the card starts where the bar does.
    final along = h.width > card.width ? h.center.dx - card.width / 2 : h.left;
    final x = within(along, card.width, size.width);
    if (below + card.height <= size.height - _gap) return Offset(x, below);
    if (above >= _gap) return Offset(x, above);
    final y = within(h.center.dy - card.height / 2, card.height, size.height);
    if (right + card.width <= size.width - _gap) return Offset(right, y);
    if (left >= _gap) return Offset(left, y);
    return Offset(
      within(h.right - card.width - _gap, card.width, size.width),
      within(h.bottom - card.height - _gap, card.height, size.height),
    );
  }

  @override
  bool shouldRelayout(_Beside old) => old.hole != hole || old.width != width;
}

/// A row of lamps, one for each step, and the count.
class _Progress extends ConsumerWidget {
  const _Progress({required this.at, required this.count});

  final int at;
  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final s = ref.watch(settingsProvider);
    return Row(
      children: [
        for (var i = 0; i < count; i++)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 3),
            child: AnimatedContainer(
              duration: context.motion(Motion.fast),
              width: i == at ? 14 : 8,
              height: 4,
              color: i <= at ? c.accent : c.hairline,
            ),
          ),
        const SizedBox(width: Sp.x2),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            s.uiDigits('${'${at + 1}'.padLeft(2, '0')} / ${'$count'.padLeft(2, '0')}'),
            style: context.type.mono(11).copyWith(color: c.text2),
          ),
        ),
      ],
    );
  }
}

/// The keys of [commands], with what they do; those without a key are left
/// out.
class _Keys extends ConsumerWidget {
  const _Keys(this.commands, {this.label});

  final List<AppCommand> commands;
  final String? label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final keys = ref.watch(shortcutsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final x in commands)
          if (keys.label(x) case final key?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: Sp.x2, vertical: 3),
                    constraints: const BoxConstraints(minWidth: 32),
                    decoration: BoxDecoration(
                      color: c.surface2,
                      borderRadius: Radii.controlBr,
                      border: Border.all(color: c.hairline),
                    ),
                    child: Text(
                      key,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      style: t.mono(11).copyWith(color: c.text1),
                    ),
                  ),
                  const SizedBox(width: Sp.x2),
                  Expanded(
                    child: Text(label ?? commandTitle(l, x), style: t.sm.copyWith(color: c.text2)),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class _Aside extends StatelessWidget {
  const _Aside(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: context.type.sm.copyWith(color: context.colors.text3));
}

/// One way on from the end of the tour.
class _Way extends StatelessWidget {
  const _Way({required this.icon, required this.label, required this.text, required this.onPressed});

  final Mm6Icons icon;
  final String label;
  final String text;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Mm6Button(icon: icon, label: label, onPressed: onPressed),
      const SizedBox(width: Sp.x3),
      Expanded(
        child: ExcludeSemantics(
          child: Text(text, style: context.type.xs.copyWith(color: context.colors.text2)),
        ),
      ),
    ],
  );
}
