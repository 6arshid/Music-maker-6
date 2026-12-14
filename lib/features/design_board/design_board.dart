import 'package:flutter/material.dart' show MaterialPageRoute, Material, MaterialType;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/digits.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/contrast.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/fader.dart';
import '../../design/grain.dart';
import '../../design/icon.dart';
import '../../design/knob.dart';
import '../../design/ltr_editor.dart';
import '../../design/logo.dart';
import '../../design/meter.dart';
import '../../design/panel.dart';
import '../../design/seven_segment.dart';
import '../../l10n/app_localizations.dart';
import '../transport/transport_bar.dart' show DisplayWindow;

/// Debug-only route that shows every token and component for design review.
class DesignBoardRoute extends MaterialPageRoute<void> {
  DesignBoardRoute()
    : super(
        builder: (context) => Material(
          type: MaterialType.transparency,
          child: GrainBackground(
            child: Column(
              children: [
                Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
                  alignment: AlignmentDirectional.centerStart,
                  child: Mm6Button(
                    icon: Mm6Icons.chevronLeft,
                    mirrorIconInRtl: true,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                const Expanded(child: SingleChildScrollView(child: DesignBoard())),
              ],
            ),
          ),
        ),
      );
}

/// Every token and component in one sheet. Rendered by the golden tests
/// into docs/design/ in both themes and both languages.
class DesignBoard extends ConsumerStatefulWidget {
  const DesignBoard({super.key});

  @override
  ConsumerState<DesignBoard> createState() => _DesignBoardState();
}

class _DesignBoardState extends ConsumerState<DesignBoard> {
  double _knobA = 0.72;
  double _knobB = 0.35;
  double _knobC = 0.5;
  double _faderA = 0.8;
  double _faderB = 0.55;
  bool _latch = true;
  String _seg = 'b';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final s = ref.watch(settingsProvider);
    final lang = s.languageCode;

    return Padding(
      padding: const EdgeInsets.all(Sp.x6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Masthead.
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Logo6(size: 56),
              const SizedBox(width: Sp.x4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.boardTitle, style: t.display),
                    Text(
                      'Music Maker 6 · ${c.isDark ? l.settingsThemeDark : l.settingsThemeLight} · ${lang == 'fa' ? l.langPersian : l.langEnglish}',
                      style: t.sm.copyWith(color: c.text2),
                    ),
                  ],
                ),
              ),
              const Logo6(size: 56, background: Color(0xFF131211), ink: Color(0xFFECE6DC)),
              const SizedBox(width: Sp.x2),
              const Logo6(size: 56, background: Color(0xFFEEEAE2), ink: Color(0xFF1C1B19), accent: Color(0xFFE2531A)),
            ],
          ),
          const SizedBox(height: Sp.x4),
          Container(height: 2, color: c.text1),
          _Section(
            number: 1,
            title: l.boardColors,
            child: _ColorTokens(colors: c, lang: lang),
          ),
          _Section(
            number: 2,
            title: l.boardPalette,
            child: Wrap(
              spacing: Sp.x2,
              runSpacing: Sp.x2,
              children: [
                for (var i = 0; i < c.palette.length; i++)
                  _Swatch(
                    color: c.palette[i],
                    name: Digits.localize('${i + 1}', lang),
                    hex: _hex(c.palette[i]),
                    width: 96,
                  ),
              ],
            ),
          ),
          _Section(
            number: 3,
            title: l.boardType,
            child: _TypeSpecimen(lang: lang),
          ),
          _Section(
            number: 4,
            title: l.boardControls,
            child: Wrap(
              spacing: Sp.x6,
              runSpacing: Sp.x4,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Mm6Button(label: l.transportTap, onPressed: () {}),
                        const SizedBox(width: Sp.x2),
                        Mm6Button(
                          icon: Mm6Icons.metronome,
                          selected: _latch,
                          onPressed: () => setState(() => _latch = !_latch),
                        ),
                        const SizedBox(width: Sp.x2),
                        Mm6Button(icon: Mm6Icons.loop, selected: false, onPressed: () {}),
                        const SizedBox(width: Sp.x2),
                        Mm6Button(
                          icon: Mm6Icons.play,
                          selected: true,
                          tone: Mm6ButtonTone.accent,
                          onPressed: () {},
                          minWidth: 34,
                        ),
                        const SizedBox(width: Sp.x2),
                        Mm6Button(
                          icon: Mm6Icons.record,
                          selected: true,
                          tone: Mm6ButtonTone.record,
                          onPressed: () {},
                          minWidth: 34,
                        ),
                        const SizedBox(width: Sp.x2),
                        Mm6Button(label: l.settingsClose, icon: Mm6Icons.close, onPressed: null),
                      ],
                    ),
                    const SizedBox(height: Sp.x3),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Mm6Segmented<String>(
                          options: [('a', l.transportPattern), ('b', l.transportSong)],
                          value: _seg,
                          onChanged: (v) => setState(() => _seg = v),
                        ),
                        const SizedBox(width: Sp.x3),
                        const KeyCap('F5'),
                        const SizedBox(width: Sp.x1),
                        const KeyCap('F9'),
                        const SizedBox(width: Sp.x1),
                        const KeyCap('Ctrl+S'),
                      ],
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Mm6Knob(value: _knobA, onChanged: (v) => setState(() => _knobA = v), size: 44, label: 'CUTOFF'),
                    const SizedBox(width: Sp.x3),
                    Mm6Knob(
                      value: _knobB,
                      onChanged: (v) => setState(() => _knobB = v),
                      bipolar: true,
                      size: 36,
                      label: 'PAN',
                    ),
                    const SizedBox(width: Sp.x3),
                    Mm6Knob(
                      value: _knobC,
                      onChanged: (v) => setState(() => _knobC = v),
                      size: 28,
                      label: 'RES',
                      color: c.palette[1],
                    ),
                    const SizedBox(width: Sp.x3),
                    Mm6Knob(value: 0.15, onChanged: (_) {}, size: 22),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Mm6Fader(value: _faderA, onChanged: (v) => setState(() => _faderA = v), height: 140),
                    const SizedBox(width: Sp.x1),
                    const LedMeter(
                      channels: [
                        MeterReading(peakDb: -4, rmsDb: -11, holdDb: -2.5),
                        MeterReading(peakDb: -6, rmsDb: -13, holdDb: -4),
                      ],
                      height: 140,
                    ),
                    const SizedBox(width: Sp.x3),
                    Mm6Fader(value: _faderB, onChanged: (v) => setState(() => _faderB = v), height: 140),
                    const SizedBox(width: Sp.x1),
                    const LedMeter(
                      channels: [
                        MeterReading(peakDb: 1.5, rmsDb: -2, holdDb: 2.5),
                        MeterReading(peakDb: -0.5, rmsDb: -5, holdDb: 0.5),
                      ],
                      height: 140,
                    ),
                    const SizedBox(width: Sp.x3),
                    const LedMeter(
                      channels: [MeterReading(peakDb: -30, rmsDb: -38, holdDb: -24)],
                      width: 6,
                      height: 140,
                    ),
                  ],
                ),
              ],
            ),
          ),
          _Section(
            number: 5,
            title: l.boardMeters,
            child: LtrEditor(
              child: Wrap(
                spacing: Sp.x3,
                runSpacing: Sp.x3,
                children: [
                  const DisplayWindow(caption: 'BAR:BEAT:TICK', child: SegmentDisplay('012:03:480', digitHeight: 18)),
                  const DisplayWindow(caption: 'BPM', child: SegmentDisplay('128.500', digitHeight: 18)),
                  const DisplayWindow(caption: 'MIN:SEC', child: SegmentDisplay('03:41.250', digitHeight: 18)),
                  DisplayWindow(
                    caption: 'BAR:BEAT:TICK',
                    child: SegmentDisplay(Digits.toPersian('012:03:480'), digitHeight: 18),
                  ),
                  DisplayWindow(caption: 'BPM', child: SegmentDisplay(Digits.toPersian('128.500'), digitHeight: 18)),
                  const DisplayWindow(caption: '0–9', child: SegmentDisplay('0123456789', digitHeight: 28)),
                  DisplayWindow(caption: '۰–۹', child: SegmentDisplay(Digits.toPersian('0123456789'), digitHeight: 28)),
                ],
              ),
            ),
          ),
          _Section(number: 6, title: l.boardIcons, child: const _IconGrid()),
          _Section(number: 7, title: l.boardSample, child: const _SamplePanels()),
        ],
      ),
    );
  }
}

String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

class _Section extends StatelessWidget {
  const _Section({required this.number, required this.title, required this.child});
  final int number;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final lang = Localizations.localeOf(context).languageCode;
    return Padding(
      padding: const EdgeInsets.only(top: Sp.x6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                Digits.localize(number.toString().padLeft(2, '0'), lang),
                style: t.mono(13, weight: FontWeight.w600).copyWith(color: c.accentText),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
                child: Text('—', style: t.title.copyWith(color: c.text3)),
              ),
              Text(t.isPersian ? title : title.toUpperCase(), style: t.label.copyWith(color: c.text2, fontSize: 12)),
            ],
          ),
          const SizedBox(height: Sp.x2),
          Container(height: 1, color: c.hairline),
          const SizedBox(height: Sp.x3),
          child,
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.name, required this.hex, this.contrast, this.width = 128});
  final Color color;
  final String name;
  final String hex;
  final double? contrast;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 36,
            decoration: BoxDecoration(
              color: color,
              borderRadius: Radii.controlBr,
              border: Border.all(color: c.hairline),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            name,
            style: t.xs.copyWith(color: c.text1),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              contrast == null ? hex : '$hex  ${contrast!.toStringAsFixed(1)}:1',
              style: t.mono(10).copyWith(color: contrast != null && contrast! < Contrast.aa ? c.recordText : c.text2),
            ),
          ),
        ],
      ),
    );
  }
}

class _ColorTokens extends StatelessWidget {
  const _ColorTokens({required this.colors, required this.lang});
  final Mm6Colors colors;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    // Text tokens show their contrast against the darkest surface they may
    // sit on (text3 is never placed on surface3).
    double worst(Color fg, {bool onTop = true}) {
      final surfaces = [c.bg, c.surface1, c.surface2, if (onTop) c.surface3];
      return surfaces.map((s) => Contrast.ratio(fg, s)).reduce((a, b) => a < b ? a : b);
    }

    final tokens = <(String, Color, double?)>[
      ('bg', c.bg, null),
      ('surface1', c.surface1, null),
      ('surface2', c.surface2, null),
      ('surface3', c.surface3, null),
      ('hairline', c.hairline, null),
      ('text1', c.text1, worst(c.text1)),
      ('text2', c.text2, worst(c.text2)),
      ('text3', c.text3, worst(c.text3, onTop: false)),
      ('accent', c.accent, null),
      ('accentText', c.accentText, worst(c.accentText)),
      ('onAccent', c.onAccent, Contrast.ratio(c.onAccent, c.accent)),
      ('record', c.record, null),
      ('recordText', c.recordText, worst(c.recordText)),
      ('meterLow', c.meterLow, null),
      ('meterMid', c.meterMid, null),
      ('meterHigh', c.meterHigh, null),
      ('displayBg', c.displayBg, null),
      ('segmentOn', c.segmentOn, Contrast.ratio(c.segmentOn, c.displayBg)),
    ];
    return Wrap(
      spacing: Sp.x2,
      runSpacing: Sp.x3,
      children: [for (final (n, col, cr) in tokens) _Swatch(color: col, name: n, hex: _hex(col), contrast: cr)],
    );
  }
}

class _TypeSpecimen extends StatelessWidget {
  const _TypeSpecimen({required this.lang});
  final String lang;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final fa = lang == 'fa';
    final sample = fa ? 'الگوی تازه با تمپوی ۱۲۸ ضبط شد' : 'New pattern recorded at 128 BPM';
    Widget line(String size, TextStyle style, String text, {bool ltr = false}) => Padding(
      padding: const EdgeInsets.only(bottom: Sp.x2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 44,
            child: Text(Digits.localize(size, lang), style: t.mono(10).copyWith(color: c.text3)),
          ),
          Expanded(
            child: Text(text, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line('28', t.display, fa ? 'میز فرمان صدا' : 'Console & editorial type'),
        line('20', t.heading, fa ? 'میکسر و مسیریابی' : 'Mixer and routing'),
        line('15', t.title, sample),
        line(
          '13',
          t.body,
          fa ? 'متن اصلی رابط: تنظیمات، دیالوگ‌ها و فهرست‌ها.' : 'Body text: settings, dialogs and lists.',
        ),
        line(
          '12',
          t.sm.copyWith(color: c.text2),
          fa ? 'برچسب کنترل‌ها و ردیف‌های فهرست' : 'Control captions and list rows',
        ),
        line('11', t.label.copyWith(color: c.text2), fa ? '۰۱ — ردیف کانال‌ها' : '01 — CHANNEL RACK'),
        line(
          '11',
          t.xs.copyWith(color: c.text3),
          fa ? 'نوار راهنما: روی هر کنترل بروید' : 'Hint bar: point at any control',
        ),
        line('MONO', t.mono(13).copyWith(color: c.text1), '001:01:000   130.000 BPM   -6.0 dB   44100 Hz', ltr: true),
      ],
    );
  }
}

class _IconGrid extends StatelessWidget {
  const _IconGrid();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Wrap(
        spacing: Sp.x1,
        runSpacing: Sp.x1,
        children: [
          for (final icon in Mm6Icons.values)
            Container(
              width: 84,
              height: 56,
              decoration: BoxDecoration(
                color: c.surface1,
                borderRadius: Radii.controlBr,
                border: Border.all(color: c.hairline),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Mm6Icon(icon, size: 20, color: c.text1),
                  const SizedBox(height: 4),
                  Text(
                    icon.file,
                    style: t.mono(9).copyWith(color: c.text3),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Direction-setting samples for the editors built in stages 1–4.
class _SamplePanels extends StatelessWidget {
  const _SamplePanels();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    return SizedBox(
      height: 220,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 3,
            child: Mm6Panel(
              header: PanelHeader(number: 1, title: l.panelChannelRack),
              child: LtrEditor(
                child: Padding(
                  padding: const EdgeInsets.all(Sp.x3),
                  child: Column(
                    children: [
                      for (var row = 0; row < 4; row++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: Sp.x2),
                          child: Row(
                            children: [
                              Container(width: 4, height: 22, color: c.paletteAt(row)),
                              const SizedBox(width: Sp.x2),
                              SizedBox(
                                width: 72,
                                child: Text(['Kick', 'Snare', 'Hat', 'Clap'][row], style: context.type.sm),
                              ),
                              Mm6Knob(value: 0.75, onChanged: (_) {}, size: 20),
                              const SizedBox(width: Sp.x2),
                              for (var step = 0; step < 16; step++)
                                Container(
                                  width: 18,
                                  height: 22,
                                  margin: EdgeInsets.only(right: step % 4 == 3 ? 6 : 2),
                                  decoration: BoxDecoration(
                                    color: _pattern[row][step] == 1
                                        ? c.paletteAt(row)
                                        : (step ~/ 4).isEven
                                        ? c.surface3
                                        : c.surface2,
                                    borderRadius: Radii.controlBr,
                                    border: Border.all(color: c.hairline),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: Sp.x1),
          Expanded(
            flex: 1,
            child: Mm6Panel(
              header: PanelHeader(number: 4, title: l.panelMixer),
              child: Padding(
                padding: const EdgeInsets.all(Sp.x3),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < 3; i++)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Mm6Fader(value: [0.8, 0.65, 0.72][i], onChanged: (_) {}, height: 150, width: 24),
                          const SizedBox(width: 2),
                          LedMeter(
                            channels: [
                              MeterReading(
                                peakDb: [-8.0, -3.0, -14.0][i],
                                rmsDb: [-15.0, -9.0, -20.0][i],
                                holdDb: [-6.0, -1.0, -12.0][i],
                              ),
                            ],
                            width: 6,
                            height: 150,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const _pattern = [
    [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
    [0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 1],
    [1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 1],
    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0],
  ];
}
