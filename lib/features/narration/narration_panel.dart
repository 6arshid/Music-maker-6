import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bidi.dart';
import '../../core/digits.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/dropdown.dart';
import '../../design/hint.dart';
import '../../design/icon.dart';
import '../../design/knob.dart';
import '../../design/progress.dart';
import '../../design/spoken.dart';
import '../../l10n/app_localizations.dart';
import '../../model/narration_mix.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../services/reveal.dart';
import '../browser/browser_state.dart' show previewPositionProvider;
import '../settings/settings_dialog.dart' show showMm6SettingsDialog;
import '../transport/transport_state.dart';
import '../workspace/panel_focus.dart';
import '../workspace/workspace_state.dart' show PanelId;
import 'narration_actions.dart';
import 'narration_state.dart';
import 'narration_status.dart';
import 'voicestudio_install_dialog.dart';

/// The narrator: text becomes lines, every line gets takes from the speech
/// service, and the chosen takes go onto the Narrator track, with the
/// music ducked under them. Text and forms only, so it follows the UI
/// direction; each text field takes the direction of what is typed.
class NarrationPanel extends ConsumerWidget {
  const NarrationPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final lines = ref.watch(projectProvider.select((p) => p.narration.lines));
    // Rows above the lines.
    const head = 2;
    return NarrationServiceWatch(
      child: Focus(
        focusNode: ref.read(panelFocusProvider.notifier).nodeOf(PanelId.narration),
        skipTraversal: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _StatusStrip(),
            Container(height: 1, color: c.hairline),
            Expanded(
              child: ListView.builder(
                itemCount: head + math.max(1, lines.length),
                findChildIndexCallback: (key) {
                  if (key is! ValueKey<int>) return null;
                  final i = lines.indexWhere((l) => l.id == key.value);
                  return i < 0 ? null : head + i;
                },
                itemBuilder: (context, i) {
                  if (i == 0) return const _VoiceSection();
                  if (i == 1) return const _ScriptBox();
                  if (lines.isEmpty) return const _Empty();
                  final line = lines[i - head];
                  return _LineTile(key: ValueKey<int>(line.id), line: line, index: i - head, count: lines.length);
                },
              ),
            ),
            Container(height: 1, color: c.hairline),
            const _ActionBar(),
            Container(height: 1, color: c.hairline),
            const _MixBar(),
          ],
        ),
      ),
    );
  }
}

/// Small caps label of a setting.
class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    return Text(
      t.isPersian ? text : text.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: t.label.copyWith(color: context.colors.text3),
    );
  }
}

/// A label and its control on one line.
class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Sp.x2),
    child: SpokenGroup(
      label: label,
      child: Row(
        children: [
          SizedBox(width: 68, child: ExcludeSemantics(child: _Label(label))),
          Expanded(
            child: Align(alignment: AlignmentDirectional.centerStart, child: child),
          ),
        ],
      ),
    ),
  );
}

// ---- status -------------------------------------------------------------------

/// The speech service's state, with the one button that helps.
class _StatusStrip extends ConsumerWidget {
  const _StatusStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final prefs = ref.watch(narrationPrefsProvider);
    final v = ref.watch(narrationServiceProvider);
    final service = ref.read(narrationServiceProvider.notifier);
    final answers = v.status?.answers ?? false;
    final local = prefs.isLocal && ref.read(voiceStudioHostProvider).canRunLocally;

    Widget line(DateTime now) {
      final (text, tone) = narrationStatusText(l, s, v, prefs, now);
      return Row(
        children: [
          NarrationLed(tone),
          const SizedBox(width: Sp.x2),
          Expanded(
            child: Hint(
              message: text,
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.sm.copyWith(color: tone == NarrationTone.problem ? c.recordText : c.text2),
              ),
            ),
          ),
        ],
      );
    }

    final Widget? action;
    if (v.launching) {
      action = Mm6Button(label: l.narrStopWaiting, dense: true, height: 22, onPressed: service.stopWaiting);
    } else if (!answers && local && v.installed) {
      action = Mm6Button(
        label: l.narrStartShort,
        semanticLabel: l.narrStart,
        dense: true,
        height: 22,
        primary: true,
        tone: Mm6ButtonTone.accent,
        onPressed: service.launch,
      );
    } else if (!answers && local && v.located) {
      action = Mm6Button(
        label: l.narrInstallShort,
        semanticLabel: l.narrInstall,
        dense: true,
        height: 22,
        primary: true,
        tone: Mm6ButtonTone.accent,
        onPressed: () => showVoiceStudioInstallDialog(context),
      );
    } else {
      action = null;
    }
    final problem = v.launchFailed && !answers
        ? l.narrStartFailed
        : v.ready && v.catalogError != null
        ? l.narrCatalogFailed(narrationErrorText(l, v.catalogError!, service: prefs.serviceName))
        : null;

    return Padding(
      padding: const EdgeInsetsDirectional.only(start: Sp.x3, end: Sp.x1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 32,
            child: Row(
              children: [
                Expanded(child: v.launching ? EverySecond(builder: (_, now) => line(now)) : line(DateTime.now())),
                if (action != null) ...[const SizedBox(width: Sp.x2), action],
                const SizedBox(width: Sp.x1),
                Mm6Button(
                  icon: Mm6Icons.settings,
                  iconSize: 14,
                  height: 22,
                  minWidth: 22,
                  semanticLabel: l.narrOpenSettings,
                  hint: l.narrOpenSettings,
                  onPressed: () => showMm6SettingsDialog(context),
                ),
              ],
            ),
          ),
          if (problem != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: Sp.x2, end: Sp.x2),
              child: Text(problem, style: t.xs.copyWith(color: c.recordText)),
            ),
        ],
      ),
    );
  }
}

// ---- voice --------------------------------------------------------------------

/// Speed knob: 0.5× – 2×, natural speed in the middle.
double speedToKnob(double speed) => ((math.log(speed) / math.ln2 + 1) / 2).clamp(0.0, 1.0);
double knobToSpeed(double v) => (math.pow(2, v * 2 - 1) * 100).round() / 100;

/// Voice, language, effect, speed, quality and seed of new takes.
class _VoiceSection extends ConsumerWidget {
  const _VoiceSection();

  static String _presetName(L10n l, NarrationPreset p) => switch (p.id) {
    'broadcast' => l.narrFxBroadcast,
    'cinematic' => l.narrFxCinematic,
    'podcast' => l.narrFxPodcast,
    'raw' => l.narrFxRaw,
    'warm' => l.narrFxWarm,
    'bright' => l.narrFxBright,
    _ => p.label,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final n = ref.watch(projectProvider.select((p) => p.narration.settings));
    final cat = ref.watch(narrationServiceProvider.select((v) => v.catalog));
    final (service, cloud) = ref.watch(narrationPrefsProvider.select((p) => (p.serviceName, p.cloud != null)));
    final pn = ref.read(projectProvider.notifier);
    void set(NarrationSettings Function(NarrationSettings) f, [Object? mergeKey]) =>
        pn.setNarrationSettings(f, mergeKey: mergeKey);

    final voices = <(String, String)>[
      ('', l.narrVoiceDefault),
      for (final v in cat?.voices ?? const <NarrationVoice>[]) (v.id, v.demo ? l.narrVoiceSample(v.name) : v.name),
      if (n.voiceId.isNotEmpty && cat?.voice(n.voiceId) == null)
        (
          n.voiceId,
          cat == null
              ? (n.voiceName.isEmpty ? n.voiceId : n.voiceName)
              : l.narrVoiceMissing(service, n.voiceName.isEmpty ? n.voiceId : n.voiceName),
        ),
    ];
    final known = cat?.presets ?? const <NarrationPreset>[];
    final presets = <(String, String)>[
      for (final p in known) (p.id, _presetName(l, p)),
      if (!known.any((p) => p.id == n.preset))
        (n.preset, _presetName(l, NarrationPreset(id: n.preset, label: n.preset))),
    ];
    final about = known.where((p) => p.id == n.preset).map((p) => p.description).firstOrNull ?? '';
    final languageName = switch (n.language) {
      NarrationLanguage.persian => l.langPersian,
      NarrationLanguage.english => l.langEnglish,
      NarrationLanguage.auto => l.narrLangAuto,
    };

    Widget knob(
      String label,
      double value,
      double def,
      String Function(double) text,
      ValueChanged<double>? onChanged, {
      bool bipolar = false,
      String? hint,
    }) => SizedBox(
      width: 60,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Mm6Knob(
            value: value,
            defaultValue: def,
            size: 34,
            bipolar: bipolar,
            label: label,
            showLabel: false,
            hint: hint,
            valueText: text,
            onChanged: onChanged,
            onChangeEnd: (_) => pn.seal(),
          ),
          const SizedBox(height: 2),
          // The knob says both.
          ExcludeSemantics(child: _Label(label)),
          ExcludeSemantics(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(text(value), style: t.mono(10).copyWith(color: c.text2)),
            ),
          ),
        ],
      ),
    );

    const steps = NarrationSettings.maxSteps - NarrationSettings.minSteps;
    int knobToSteps(double v) => NarrationSettings.minSteps + (v * steps).round();
    final stepsOk = cat?.supportsSteps ?? true;
    final seedOk = cat?.supportsSeed ?? true;
    final speedOk = cat?.supportsSpeed ?? true;

    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.x3, Sp.x3, Sp.x3, Sp.x1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Field(
            label: l.narrVoice,
            child: Mm6Dropdown<String>(
              width: double.infinity,
              semanticLabel: l.narrVoice,
              value: n.voiceId,
              options: voices,
              hint: cloud ? l.narrCloudVoiceHint(service) : l.narrVoiceHint,
              onChanged: (id) {
                final name = cat?.voice(id)?.name ?? (id.isEmpty ? '' : n.voiceName);
                set((x) => x.copyWith(voiceId: id, voiceName: name));
              },
            ),
          ),
          _Field(
            label: l.narrLanguage,
            child: Mm6Segmented<NarrationLanguage>(
              dense: true,
              options: [
                (NarrationLanguage.auto, l.narrLangAuto),
                (NarrationLanguage.persian, l.langPersian),
                (NarrationLanguage.english, l.langEnglish),
              ],
              value: n.language,
              onChanged: (v) => set((x) => x.copyWith(language: v)),
            ),
          ),
          if (cat != null && !cat.speaks(n.language))
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.x2),
              child: Text(l.narrLangUnknown(service, languageName), style: t.xs.copyWith(color: c.accentText)),
            ),
          if (cat?.supportsPresets ?? true)
            _Field(
              label: l.narrEffect,
              child: Mm6Dropdown<String>(
                width: double.infinity,
                semanticLabel: l.narrEffect,
                value: n.preset,
                options: presets,
                hint: about.isEmpty ? l.narrEffectHint : about,
                onChanged: (id) => set((x) => x.copyWith(preset: id)),
              ),
            ),
          const SizedBox(height: Sp.x1),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              knob(
                l.narrSpeed,
                speedToKnob(n.speed),
                0.5,
                (v) => s.uiDigits('×${knobToSpeed(v).toStringAsFixed(2)}'),
                speedOk ? (v) => set((x) => x.copyWith(speed: knobToSpeed(v)), 'narration-speed') : null,
                bipolar: true,
                hint: speedOk ? null : l.narrUnsupported(service),
              ),
              const SizedBox(width: Sp.x1),
              knob(
                l.narrQuality,
                (n.steps - NarrationSettings.minSteps) / steps,
                (NarrationSettings.defaultSteps - NarrationSettings.minSteps) / steps,
                (v) => s.uiDigits('${knobToSteps(v)}'),
                stepsOk ? (v) => set((x) => x.copyWith(steps: knobToSteps(v)), 'narration-steps') : null,
                hint: stepsOk ? l.narrQualityHint : l.narrUnsupported(service),
              ),
              const SizedBox(width: Sp.x3),
              Expanded(
                child: _SeedField(settings: n, supported: seedOk),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Random or fixed seed.
class _SeedField extends ConsumerStatefulWidget {
  const _SeedField({required this.settings, required this.supported});
  final NarrationSettings settings;
  final bool supported;

  @override
  ConsumerState<_SeedField> createState() => _SeedFieldState();
}

class _SeedFieldState extends ConsumerState<_SeedField> {
  late final _text = TextEditingController(text: _shown(widget.settings.seed));
  final _focus = FocusNode(debugLabel: 'narration seed');

  static String _shown(int seed) => seed < 0 ? '' : '$seed';

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _submit();
    });
  }

  @override
  void didUpdateWidget(_SeedField old) {
    super.didUpdateWidget(old);
    if (old.settings.seed != widget.settings.seed) _text.text = _shown(widget.settings.seed);
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _set(int seed) => ref.read(projectProvider.notifier).setNarrationSettings((x) => x.copyWith(seed: seed));

  void _submit() {
    if (!mounted || widget.settings.randomSeed) return;
    final v = int.tryParse(Digits.toLatin(_text.text.trim()));
    if (v == null || v < 0 || v > NarrationSettings.maxSeed) {
      _text.text = _shown(widget.settings.seed);
      return;
    }
    if (v != widget.settings.seed) _set(v);
  }

  /// A fixed seed starts from the one of the newest take (so it can be
  /// repeated), else from a random one.
  int _firstSeed() {
    final takes = ref.read(projectProvider).narration.takes.where((t) => t.seed >= 0);
    if (takes.isEmpty) return math.Random().nextInt(1 << 31);
    return takes.reduce((a, b) => b.id > a.id ? b : a).seed;
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final fixed = !widget.settings.randomSeed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Mm6Segmented<bool>(
          dense: true,
          hint: widget.supported
              ? l.narrSeedHint
              : l.narrUnsupported(ref.watch(narrationPrefsProvider.select((p) => p.serviceName))),
          options: [(false, l.narrSeedRandom), (true, l.narrSeedFixed)],
          value: fixed,
          onChanged: (v) {
            if (v != fixed) _set(v ? _firstSeed() : -1);
          },
        ),
        const SizedBox(height: Sp.x1),
        if (fixed)
          Mm6TextField(
            controller: _text,
            focusNode: _focus,
            width: 120,
            mono: true,
            textDirection: TextDirection.ltr,
            semanticLabel: l.narrSeed,
            onSubmitted: (_) => _submit(),
          )
        else
          Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: _Label(l.narrSeed)),
      ],
    );
  }
}

// ---- script -------------------------------------------------------------------

/// Where text is typed or pasted before it becomes lines.
class _ScriptBox extends ConsumerStatefulWidget {
  const _ScriptBox();

  @override
  ConsumerState<_ScriptBox> createState() => _ScriptBoxState();
}

class _ScriptBoxState extends ConsumerState<_ScriptBox> {
  late final _text = TextEditingController(text: ref.read(narrationDraftProvider));

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _add() {
    final mode = ref.read(projectProvider).narration.settings.split;
    final pieces = splitScript(_text.text, mode);
    if (pieces.isEmpty) return;
    ref.read(projectProvider.notifier).addNarrationLines(pieces);
    _text.clear();
    ref.read(narrationDraftProvider.notifier).set('');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final draft = ref.watch(narrationDraftProvider);
    final split = ref.watch(projectProvider.select((p) => p.narration.settings.split));
    final pieces = splitScript(draft, split).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.x3, Sp.x2, Sp.x3, Sp.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _Label(l.narrScript)),
              Mm6Segmented<NarrationSplit>(
                dense: true,
                height: 22,
                hint: l.narrSplitHint,
                options: [
                  (NarrationSplit.lines, l.narrSplitLines),
                  (NarrationSplit.sentences, l.narrSplitSentences),
                  (NarrationSplit.whole, l.narrSplitWhole),
                ],
                value: split,
                onChanged: (v) => ref.read(projectProvider.notifier).setNarrationSettings((x) => x.copyWith(split: v)),
              ),
            ],
          ),
          const SizedBox(height: Sp.x1),
          CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.enter, control: true): _add},
            child: Mm6TextField(
              controller: _text,
              minLines: 3,
              maxLines: 8,
              textDirection: detectTextDirection(draft),
              hintText: l.narrScriptPlaceholder,
              semanticLabel: l.narrScript,
              onChanged: ref.read(narrationDraftProvider.notifier).set,
            ),
          ),
          const SizedBox(height: Sp.x1),
          Row(
            children: [
              Expanded(
                child: Text(
                  pieces == 0 ? '' : l.narrPieces(s.uiDigits('$pieces')),
                  style: t.xs.copyWith(color: c.text3),
                ),
              ),
              Mm6Button(
                icon: Mm6Icons.plus,
                iconSize: 14,
                label: l.narrAddLines,
                dense: true,
                hint: l.narrAddLinesHint,
                onPressed: pieces == 0 ? null : _add,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(Sp.x3),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.hairline)),
      ),
      child: Text(L10n.of(context).narrEmpty, style: context.type.sm.copyWith(color: c.text3)),
    );
  }
}

// ---- lines --------------------------------------------------------------------

/// One line: its text, its takes, and what is being made for it.
class _LineTile extends ConsumerStatefulWidget {
  const _LineTile({super.key, required this.line, required this.index, required this.count});

  final NarrationLine line;
  final int index;
  final int count;

  @override
  ConsumerState<_LineTile> createState() => _LineTileState();
}

class _LineTileState extends ConsumerState<_LineTile> {
  late final _text = TextEditingController(text: widget.line.text);

  ProjectNotifier get _pn => ref.read(projectProvider.notifier);
  NarrationActions get _actions => NarrationActions(context, ref);
  double get _tempo => ref.read(transportProvider).tempo;

  @override
  void didUpdateWidget(_LineTile old) {
    super.didUpdateWidget(old);
    final text = widget.line.text;
    if (text == _text.text) return;
    // Changed elsewhere (undo, redo): show it, with the cursor kept.
    final at = math.min(math.max(0, _text.selection.baseOffset), text.length);
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: at),
    );
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  List<Mm6MenuEntry> _menu() {
    final l = L10n.of(context);
    final s = ref.read(settingsProvider);
    final line = widget.line;
    final take = line.take;
    final path = take?.path;
    return [
      Mm6MenuEntry(label: l.narrMoveUp, onSelected: widget.index > 0 ? () => _pn.moveNarrationLine(line.id, -1) : null),
      Mm6MenuEntry(
        label: l.narrMoveDown,
        onSelected: widget.index < widget.count - 1 ? () => _pn.moveNarrationLine(line.id, 1) : null,
      ),
      if (take != null) ...[
        if (take.seed >= 0)
          Mm6MenuEntry(
            label: l.narrUseSeed,
            onSelected: () => _pn.setNarrationSettings((x) => x.copyWith(seed: take.seed)),
          ),
        if (path != null)
          Mm6MenuEntry(label: l.browserShowInFolder, onSelected: () => ref.read(revealFileProvider)(path)),
        Mm6MenuEntry(
          label: l.narrDeleteTakeN(s.uiDigits('${line.takes.indexOf(take) + 1}')),
          onSelected: () => _pn.deleteNarrationTake(line.id, take.id, tempo: _tempo),
        ),
      ],
      Mm6MenuEntry(
        label: l.narrDeleteLine,
        onSelected: () {
          ref.read(narrationJobsProvider.notifier).cancel(line.id);
          _pn.deleteNarrationLines([line.id]);
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final line = widget.line;
    final job = ref.watch(narrationJobsProvider.select((j) => j[line.id]));
    final maxChars = ref.watch(narrationServiceProvider.select((v) => v.catalog?.maxChars ?? 0));
    final service = ref.watch(narrationPrefsProvider.select((p) => p.serviceName));
    final number = s.uiDigits((widget.index + 1).toString().padLeft(2, '0'));
    final tooLong = maxChars > 0 && line.text.length > maxChars;
    final name = l.narrLineN(s.uiDigits('${widget.index + 1}'));
    return SpokenGroup(
      label: name,
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.hairline)),
        ),
        padding: const EdgeInsetsDirectional.only(start: Sp.x3, end: Sp.x1, top: Sp.x2, bottom: Sp.x2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 24,
              child: Padding(
                padding: const EdgeInsets.only(top: 7),
                child: ExcludeSemantics(
                  child: Text(
                    number,
                    style: t.mono(11, weight: FontWeight.w600).copyWith(color: c.accentText),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // This text is in the project, so Ctrl+Z is the project's.
                  Actions(
                    actions: {
                      UndoTextIntent: CallbackAction<UndoTextIntent>(onInvoke: (_) => _pn.undo()),
                      RedoTextIntent: CallbackAction<RedoTextIntent>(onInvoke: (_) => _pn.redo()),
                    },
                    child: Mm6TextField(
                      controller: _text,
                      maxLines: null,
                      minLines: 1,
                      textDirection: detectTextDirection(line.text),
                      semanticLabel: name,
                      onChanged: (v) => _pn.setNarrationText(line.id, v),
                    ),
                  ),
                  if (tooLong)
                    Padding(
                      padding: const EdgeInsets.only(top: Sp.x1),
                      child: Text(
                        l.narrTooLong(service, s.uiDigits('$maxChars')),
                        style: t.xs.copyWith(color: c.recordText),
                      ),
                    ),
                  const SizedBox(height: Sp.x1),
                  _Takes(line: line, job: job?.state, actions: _actions),
                  if (job != null) _JobRow(lineId: line.id, job: job, actions: _actions),
                ],
              ),
            ),
            const SizedBox(width: 2),
            Mm6MenuButton(
              icon: Mm6Icons.more,
              height: 22,
              minWidth: 22,
              semanticLabel: l.narrLineMenu,
              hint: l.narrLineMenu,
              entries: _menu,
            ),
          ],
        ),
      ),
    );
  }
}

/// The takes of a line: play, choose, make another, place.
class _Takes extends ConsumerWidget {
  const _Takes({required this.line, required this.job, required this.actions});

  final NarrationLine line;

  /// What the line's job is doing, if it has one.
  final NarrationJobState? job;
  final NarrationActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final pn = ref.read(projectProvider.notifier);
    final take = line.take;
    final busy = job == NarrationJobState.queued || job == NarrationJobState.running;
    final speakable = line.text.trim().isNotEmpty && !busy;
    if (take == null) {
      // The job's own row offers what can be done (cancel, try again).
      if (job != null) return const SizedBox.shrink();
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Mm6Button(
          icon: Mm6Icons.narrator,
          iconSize: 14,
          label: l.narrGenerate,
          dense: true,
          height: 22,
          hint: l.narrGenerateHint,
          onPressed: speakable ? () => actions.generate([line.id]) : null,
        ),
      );
    }
    final sounding = ref.watch(narrationSoundingProvider.select((id) => id != null && id == take.id));
    final placed = ref.watch(placedSamplesProvider.select((p) => linePlaced(line, p)));
    // A voice can have a Latin name in the Persian app, and the other way
    // round: each part keeps its own direction, and they stay in order.
    final facts = [
      l.narrSecs(s.uiDigits(take.seconds.toStringAsFixed(take.seconds < 10 ? 2 : 1))),
      take.voiceName.isEmpty ? l.narrVoiceDefault : take.voiceName,
      if (take.seed >= 0) l.narrSeedN(s.uiDigits('${take.seed}')),
    ].map(ownDirection).join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Mm6Button(
              icon: sounding ? Mm6Icons.stop : Mm6Icons.play,
              iconSize: 13,
              height: 22,
              minWidth: 26,
              semanticLabel: sounding ? l.narrStop : l.narrPlay,
              hint: sounding ? l.narrStop : l.narrPlay,
              onPressed: () => actions.togglePlay(take),
            ),
            const SizedBox(width: Sp.x1),
            Expanded(
              child: Wrap(
                spacing: 2,
                runSpacing: 2,
                children: [
                  for (final (i, x) in line.takes.indexed)
                    Mm6Button(
                      label: s.uiDigits('${i + 1}'),
                      semanticLabel: l.narrTakeN(s.uiDigits('${i + 1}')),
                      hint: l.narrTakeN(s.uiDigits('${i + 1}')),
                      dense: true,
                      height: 22,
                      minWidth: 24,
                      selected: x.id == take.id,
                      onPressed: () => pn.selectNarrationTake(line.id, x.id, tempo: ref.read(transportProvider).tempo),
                    ),
                ],
              ),
            ),
            const SizedBox(width: Sp.x1),
            Mm6Button(
              icon: Mm6Icons.regenerate,
              iconSize: 14,
              height: 22,
              minWidth: 26,
              semanticLabel: l.narrNewTake,
              hint: '${l.narrNewTake} · ${l.narrNewTakeHint}',
              onPressed: speakable ? () => actions.generate([line.id]) : null,
            ),
            const SizedBox(width: 2),
            Mm6Button(
              icon: Mm6Icons.playlist,
              iconSize: 14,
              height: 22,
              minWidth: 26,
              selected: placed,
              semanticLabel: placed ? l.narrShowPlaced : l.narrPlace,
              hint: placed ? l.narrPlacedHint : l.narrPlaceHint,
              onPressed: () => placed ? actions.showPlaced(line) : actions.place([line.id]),
            ),
          ],
        ),
        SizedBox(height: 4, child: sounding ? const _PreviewLine() : null),
        Text(
          line.outdated ? l.narrOutdated : facts,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.xs.copyWith(color: line.outdated ? c.accentText : c.text3),
        ),
      ],
    );
  }
}

/// How far the take has played.
class _PreviewLine extends ConsumerWidget {
  const _PreviewLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final pos = ref.watch(previewPositionProvider).clamp(0.0, 1.0);
    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: pos,
        child: Container(height: 2, color: c.accent),
      ),
    );
  }
}

/// A take being made (or that could not be).
class _JobRow extends ConsumerWidget {
  const _JobRow({required this.lineId, required this.job, required this.actions});

  final int lineId;
  final NarrationJob job;
  final NarrationActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final jobs = ref.read(narrationJobsProvider.notifier);
    final service = ref.watch(narrationPrefsProvider.select((p) => p.serviceName));
    Widget text(String v) => Text(
      v,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: t.xs.copyWith(color: c.text2),
    );
    Widget small(String label, VoidCallback onPressed) =>
        Mm6Button(label: label, dense: true, height: 20, minWidth: 20, onPressed: onPressed);

    final Widget body;
    switch (job.state) {
      case NarrationJobState.failed:
        final e = job.error;
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (e != null)
              Text(
                narrationErrorText(l, e, service: service),
                style: t.xs.copyWith(color: c.recordText),
              ),
            const SizedBox(height: Sp.x1),
            Row(
              children: [
                small(l.narrRetry, () => actions.generate([lineId])),
                const SizedBox(width: Sp.x1),
                small(l.narrDismiss, () => jobs.dismiss(lineId)),
              ],
            ),
          ],
        );
      case NarrationJobState.queued:
        body = Row(
          children: [
            Expanded(child: text(l.narrQueued)),
            small(l.dialogCancel, () => jobs.cancel(lineId)),
          ],
        );
      case NarrationJobState.running:
        body = EverySecond(
          builder: (context, now) {
            final (label, value) = _progress(l, s, service, now);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Mm6LedProgress(value: value, semanticLabel: label),
                const SizedBox(height: Sp.x1),
                Row(
                  children: [
                    Expanded(child: text(label)),
                    const SizedBox(width: Sp.x1),
                    small(l.dialogCancel, () => jobs.cancel(lineId)),
                  ],
                ),
              ],
            );
          },
        );
    }
    return Padding(
      padding: const EdgeInsets.only(top: Sp.x1),
      child: body,
    );
  }

  /// What is going on, and how far it is (null = not known). VoiceStudio
  /// reports no progress of its own, so while it speaks the bar follows
  /// the time earlier takes needed, and stops short of the end.
  (String, double?) _progress(L10n l, AppSettings s, String service, DateTime now) {
    final p = job.progress;
    String secs(int v) => s.uiDigits('${math.max(0, v)}');
    final since = job.phaseStarted ?? job.started ?? now;
    final elapsed = now.difference(since);
    switch (p?.phase) {
      case null || NarrationPhase.connecting:
        return (l.narrConnecting, null);
      case NarrationPhase.waiting:
        final left = ((p!.retryAt ?? now).difference(now).inMilliseconds / 1000).ceil();
        return (l.narrBusyRetry(service, s.uiDigits('${p.attempt}'), secs(left)), null);
      case NarrationPhase.generating:
        final expected = p!.expected;
        final label = '${l.narrGenerating} ${l.narrSecs(secs(elapsed.inSeconds))}';
        if (expected == null) return (label, null);
        final left = expected - elapsed;
        final part = math.min(0.95, elapsed.inMilliseconds / math.max(1, expected.inMilliseconds));
        return (left.inSeconds < 1 ? label : '$label · ${l.narrRemaining(secs(left.inSeconds))}', part);
      case NarrationPhase.receiving:
        return (l.narrReceiving, p!.fraction);
    }
  }
}

// ---- bottom bars --------------------------------------------------------------

/// Everything at once: generate, place, and where lines go.
class _ActionBar extends ConsumerWidget {
  const _ActionBar();

  static const _gaps = [0.0, 0.25, 0.5, 1.0, 1.5, 2.0, 3.0, 5.0];

  static String _number(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final script = ref.watch(projectProvider.select((p) => p.narration));
    final active = ref.watch(narrationJobsProvider.select((j) => j.values.where((x) => x.active).length));
    final placed = ref.watch(placedSamplesProvider);
    final pn = ref.read(projectProvider.notifier);
    final actions = NarrationActions(context, ref);
    final speak = linesToGenerate(script);
    final place = linesToPlace(script, placed);
    final n = script.settings;
    final gaps = [..._gaps, if (!_gaps.contains(n.gapSecs)) n.gapSecs]..sort();
    String count(int v) => s.uiDigits('$v');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.x3, vertical: Sp.x2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: Sp.x1,
                  runSpacing: Sp.x1,
                  children: [
                    if (active > 0)
                      Mm6Button(
                        label: l.narrCancelAll(count(active)),
                        dense: true,
                        onPressed: ref.read(narrationJobsProvider.notifier).cancelAll,
                      )
                    else
                      Mm6Button(
                        icon: Mm6Icons.narrator,
                        iconSize: 14,
                        label: l.narrGenerateAll(count(speak.length)),
                        dense: true,
                        hint: l.narrGenerateAllHint,
                        onPressed: speak.isEmpty ? null : () => actions.generate(speak),
                      ),
                    Mm6Button(
                      icon: Mm6Icons.playlist,
                      iconSize: 14,
                      label: l.narrPlaceAll(count(place.length)),
                      dense: true,
                      hint: l.narrPlaceAllHint,
                      onPressed: place.isEmpty ? null : () => actions.place(place),
                    ),
                  ],
                ),
              ),
              Mm6MenuButton(
                icon: Mm6Icons.more,
                semanticLabel: l.narrMore,
                hint: l.narrMore,
                entries: () => [
                  Mm6MenuEntry(
                    label: l.narrNewTakesAll,
                    onSelected: script.lines.isEmpty
                        ? null
                        : () => actions.generate([
                            for (final x in script.lines)
                              if (x.text.trim().isNotEmpty) x.id,
                          ]),
                  ),
                  Mm6MenuEntry(
                    label: l.narrClearScript,
                    onSelected: script.lines.isEmpty
                        ? null
                        : () {
                            ref.read(narrationJobsProvider.notifier).cancelAll();
                            pn.deleteNarrationLines([for (final x in script.lines) x.id]);
                          },
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: Sp.x2),
          Wrap(
            spacing: Sp.x2,
            runSpacing: Sp.x1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Mm6Segmented<NarrationPlacement>(
                dense: true,
                hint: l.narrPlacementHint,
                options: [
                  (NarrationPlacement.playhead, l.narrAtPlayhead),
                  (NarrationPlacement.markers, l.narrAtMarkers),
                ],
                value: n.placement,
                onChanged: (v) => pn.setNarrationSettings((x) => x.copyWith(placement: v)),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(child: _Label(l.narrGap)),
                  const SizedBox(width: Sp.x1),
                  Mm6Dropdown<double>(
                    width: 84,
                    semanticLabel: l.narrGap,
                    value: n.gapSecs,
                    hint: l.narrGapHint,
                    options: [for (final g in gaps) (g, l.narrSecs(s.uiDigits(_number(g))))],
                    onChanged: (g) => pn.setNarrationSettings((x) => x.copyWith(gapSecs: g)),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ducking the music under the narrator.
class _MixBar extends ConsumerStatefulWidget {
  const _MixBar();

  @override
  ConsumerState<_MixBar> createState() => _MixBarState();
}

class _MixBarState extends ConsumerState<_MixBar> {
  /// The amount to set ducking up with (until then it has no place in the
  /// project).
  double _depth = defaultDuckDb;

  static double _toKnob(double db) => ((db - minDuckDb) / (maxDuckDb - minDuckDb)).clamp(0.0, 1.0);
  static double _toDb(double v) => ((minDuckDb + v * (maxDuckDb - minDuckDb)) * 2).round() / 2;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final on = ref.watch(projectProvider.select(duckingOn));
    final setUp = ref.watch(projectProvider.select((p) => duckerOf(p) != null));
    final stored = ref.watch(projectProvider.select(duckDepthOf));
    final depth = setUp ? stored : _depth;
    final narrator = ref.watch(projectProvider.select((p) => narratorInsertOf(p) > 0));
    final bypass = ref.watch(
      projectProvider.select((p) {
        if (!duckingOn(p)) return 0;
        final b = duckBypass(p);
        return b.channels.length + b.tracks.length + b.inserts.length;
      }),
    );
    final pn = ref.read(projectProvider.notifier);
    final actions = NarrationActions(context, ref);
    String db(double v) => s.uiDigits('−${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1)} dB');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.x3, vertical: Sp.x2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Mm6Button(
                icon: Mm6Icons.sidechain,
                iconSize: 14,
                label: l.narrDuck,
                dense: true,
                selected: on,
                hint: l.narrDuckHint,
                onPressed: () => actions.setDucking(!on, depthDb: depth),
              ),
              const SizedBox(width: Sp.x2),
              Mm6Knob(
                value: _toKnob(depth),
                defaultValue: _toKnob(defaultDuckDb),
                size: 28,
                label: l.narrDuckAmount,
                showLabel: false,
                valueText: (v) => db(_toDb(v)),
                onChanged: (v) {
                  if (setUp) {
                    pn.setNarrationDuckDepth(_toDb(v), mergeKey: 'narration-duck');
                  } else {
                    setState(() => _depth = _toDb(v));
                  }
                },
                onChangeEnd: (_) => pn.seal(),
              ),
              const SizedBox(width: Sp.x1),
              ExcludeSemantics(
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(db(depth), style: t.mono(11).copyWith(color: on ? c.text1 : c.text3)),
                ),
              ),
              const Spacer(),
              Mm6Button(
                icon: Mm6Icons.mixer,
                iconSize: 14,
                semanticLabel: l.narrShowMixer,
                hint: l.narrShowMixer,
                onPressed: narrator ? actions.showInMixer : null,
              ),
            ],
          ),
          if (bypass > 0) ...[
            const SizedBox(height: Sp.x2),
            Text(l.narrDuckBypass(s.uiDigits('$bypass')), style: t.xs.copyWith(color: c.accentText)),
            const SizedBox(height: Sp.x1),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Mm6Button(label: l.narrDuckFix, dense: true, height: 22, onPressed: pn.routeMusicToDuckBus),
            ),
          ],
        ],
      ),
    );
  }
}
