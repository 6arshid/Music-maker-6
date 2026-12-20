"""Generates the effect parameter tables shared by the Rust engine and the
Dart model from the single table below, so parameter indices, ranges and
defaults can never drift apart.

Outputs:
  native/mm6_engine/src/fx/specs.rs
  lib/model/fx_specs.g.dart

Usage: python tool/gen_fx_specs.py
"""

import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUST_OUT = os.path.join(ROOT, "native", "mm6_engine", "src", "fx", "specs.rs")
DART_OUT = os.path.join(ROOT, "lib", "model", "fx_specs.g.dart")

MAX_PARAMS = 64


def P(key, en, fa, lo, hi, d, kind="cont", curve="lin", unit="", choices=None):
    if choices is not None:
        kind = "choice"
        lo, hi = 0, len(choices) - 1
    if kind == "bool":
        lo, hi = 0, 1
    assert lo <= d <= hi, (key, lo, d, hi)
    return dict(key=key, en=en, fa=fa, lo=float(lo), hi=float(hi), d=float(d), kind=kind, curve=curve,
                unit=unit, choices=choices or [])


SOURCE = [("Internal", "داخلی"), ("Sidechain", "سایدچین")]
NOTE_DIVS = [("1/32", "1/32"), ("1/16T", "1/16T"), ("1/16", "1/16"), ("1/16D", "1/16D"), ("1/8T", "1/8T"),
             ("1/8", "1/8"), ("1/8D", "1/8D"), ("1/4T", "1/4T"), ("1/4", "1/4"), ("1/4D", "1/4D"),
             ("1/2T", "1/2T"), ("1/2", "1/2"), ("1/2D", "1/2D"), ("1/1", "1/1")]
LFO_DIVS = [("1/16", "1/16"), ("1/8", "1/8"), ("1/4", "1/4"), ("1/2", "1/2"), ("1/1", "1/1"), ("2/1", "2/1"),
            ("4/1", "4/1")]
PUMP_DIVS = [("1/16", "1/16"), ("1/8", "1/8"), ("1/4", "1/4"), ("1/2", "1/2"), ("1/1", "1/1")]
EQ_TYPES = [("Bell", "زنگوله‌ای"), ("Low shelf", "شلف پایین"), ("High shelf", "شلف بالا"),
            ("Low cut", "برش پایین"), ("High cut", "برش بالا"), ("Notch", "ناچ"), ("Band pass", "میان‌گذر")]
EQ_SLOPES = [("12 dB/oct", "12 dB/oct"), ("24 dB/oct", "24 dB/oct"), ("36 dB/oct", "36 dB/oct"),
             ("48 dB/oct", "48 dB/oct")]
MIX = lambda d: P("mix", "Mix", "ترکیب", 0, 1, d, unit="pct")

# Default layout of the eight Contour bands: (on, type, freq, gain, q, slope).
EQ_BANDS = [
    (0, 3, 30, 0, 0.71, 1),
    (1, 1, 100, 0, 0.71, 0),
    (1, 0, 250, 0, 1.0, 0),
    (1, 0, 1000, 0, 1.0, 0),
    (1, 0, 2500, 0, 1.0, 0),
    (1, 0, 6000, 0, 1.0, 0),
    (1, 2, 10000, 0, 0.71, 0),
    (0, 4, 18000, 0, 0.71, 1),
]


def contour_params():
    out = []
    for b, (on, ty, f, g, q, slope) in enumerate(EQ_BANDS, start=1):
        out += [
            P(f"b{b}On", f"Band {b}", f"باند {b}", 0, 1, on, kind="bool"),
            P(f"b{b}Type", "Type", "نوع", 0, 0, ty, choices=EQ_TYPES),
            P(f"b{b}Freq", "Frequency", "فرکانس", 20, 20000, f, curve="log", unit="hz"),
            P(f"b{b}Gain", "Gain", "بهره", -24, 24, g, unit="db"),
            P(f"b{b}Q", "Q", "Q", 0.1, 18, q, curve="log"),
            P(f"b{b}Slope", "Slope", "شیب", 0, 0, slope, choices=EQ_SLOPES),
        ]
    out.append(P("output", "Output", "خروجی", -24, 24, 0, unit="db"))
    return out


# (code, name, english descriptor, persian descriptor, category, flags, params)
# flags: "sc" = has a sidechain input, "visual" = keeps an audio tap for a display.
EFFECTS = [
    (0, "Contour", "Parametric EQ", "اکولایزر پارامتریک", "eqFilter", {"visual"}, contour_params()),
    (1, "Press", "Compressor", "کمپرسور", "dynamics", {"sc"}, [
        P("threshold", "Threshold", "آستانه", -60, 0, -18, unit="db"),
        P("ratio", "Ratio", "نسبت", 1, 20, 4, curve="log", unit="ratio"),
        P("attack", "Attack", "حمله", 0.05, 300, 10, curve="log", unit="ms"),
        P("release", "Release", "رهاسازی", 5, 3000, 120, curve="log", unit="ms"),
        P("knee", "Knee", "زانو", 0, 24, 6, unit="db"),
        P("makeup", "Makeup", "جبران بهره", -12, 24, 0, unit="db"),
        MIX(1),
        P("key", "Key", "کلید", 0, 0, 0, choices=SOURCE),
        P("keyHpf", "Key high-pass", "بالاگذر کلید", 20, 500, 20, curve="log", unit="hz"),
        P("detect", "Detection", "آشکارسازی", 0, 0, 1, choices=[("Peak", "پیک"), ("RMS", "RMS")]),
    ]),
    (2, "Ceiling", "Limiter", "لیمیتر", "dynamics", set(), [
        P("gain", "Input gain", "بهرهٔ ورودی", 0, 24, 0, unit="db"),
        P("ceiling", "Ceiling", "سقف", -24, 0, -0.3, unit="db"),
        P("release", "Release", "رهاسازی", 1, 1000, 60, curve="log", unit="ms"),
        P("link", "Stereo link", "پیوند استریو", 0, 1, 1, unit="pct"),
    ]),
    (3, "Sluice", "Noise gate", "گیت نویز", "dynamics", {"sc"}, [
        P("threshold", "Threshold", "آستانه", -80, 0, -40, unit="db"),
        P("range", "Range", "گستره", -90, 0, -60, unit="db"),
        P("attack", "Attack", "حمله", 0.05, 100, 1, curve="log", unit="ms"),
        P("hold", "Hold", "نگه‌داشت", 0, 1000, 20, curve="square", unit="ms"),
        P("release", "Release", "رهاسازی", 5, 3000, 150, curve="log", unit="ms"),
        P("hysteresis", "Hysteresis", "پسماند", 0, 12, 4, unit="db"),
        P("key", "Key", "کلید", 0, 0, 0, choices=SOURCE),
        P("keyHpf", "Key high-pass", "بالاگذر کلید", 20, 2000, 20, curve="log", unit="hz"),
        P("keyLpf", "Key low-pass", "پایین‌گذر کلید", 200, 20000, 20000, curve="log", unit="hz"),
        P("listen", "Listen to key", "شنیدن کلید", 0, 1, 0, kind="bool"),
    ]),
    (4, "Nave", "Reverb", "ریورب", "space", set(), [
        P("predelay", "Pre-delay", "پیش‌تأخیر", 0, 250, 10, curve="square", unit="ms"),
        P("size", "Size", "اندازه", 0, 1, 0.6, unit="pct"),
        P("decay", "Decay", "میرایی", 0.1, 20, 2.2, curve="log", unit="s"),
        P("damping", "Damping", "میرایی بالا", 500, 20000, 6000, curve="log", unit="hz"),
        P("diffusion", "Diffusion", "پخش", 0, 1, 0.8, unit="pct"),
        P("modulation", "Modulation", "مدولاسیون", 0, 1, 0.3, unit="pct"),
        P("lowCut", "Low cut", "برش پایین", 20, 1000, 120, curve="log", unit="hz"),
        P("highCut", "High cut", "برش بالا", 1000, 20000, 12000, curve="log", unit="hz"),
        P("width", "Width", "پهنا", 0, 1, 1, unit="pct"),
        P("early", "Early reflections", "بازتاب اولیه", 0, 1, 0.4, unit="pct"),
        MIX(0.3),
    ]),
    (5, "Relay", "Delay", "دیلی", "space", set(), [
        P("sync", "Tempo sync", "همگام با تمپو", 0, 1, 1, kind="bool"),
        P("divL", "Left", "چپ", 0, 0, 6, choices=NOTE_DIVS),
        P("divR", "Right", "راست", 0, 0, 6, choices=NOTE_DIVS),
        P("timeL", "Left", "چپ", 1, 2000, 375, curve="log", unit="ms"),
        P("timeR", "Right", "راست", 1, 2000, 375, curve="log", unit="ms"),
        P("feedback", "Feedback", "بازخورد", 0, 1, 0.4, unit="pct"),
        P("mode", "Mode", "حالت", 0, 0, 1, choices=[("Stereo", "استریو"), ("Ping-pong", "پینگ‌پنگ")]),
        P("lowCut", "Low cut", "برش پایین", 20, 2000, 150, curve="log", unit="hz"),
        P("highCut", "High cut", "برش بالا", 500, 20000, 8000, curve="log", unit="hz"),
        P("warmth", "Warmth", "گرمی", 0, 1, 0, unit="pct"),
        P("wow", "Wow", "لرزش", 0, 1, 0, unit="pct"),
        MIX(0.3),
    ]),
    (6, "Tandem", "Chorus", "کورس", "modulation", set(), [
        P("rate", "Rate", "سرعت", 0.02, 8, 0.6, curve="log", unit="hz"),
        P("depth", "Depth", "عمق", 0, 1, 0.5, unit="pct"),
        P("delay", "Delay", "تأخیر", 2, 40, 12, curve="log", unit="ms"),
        P("voices", "Voices", "صداها", 1, 4, 2, kind="int"),
        P("spread", "Spread", "گسترش", 0, 1, 0.8, unit="pct"),
        P("feedback", "Feedback", "بازخورد", 0, 0.8, 0, unit="pct"),
        P("tone", "Tone", "رنگ صدا", 1000, 20000, 12000, curve="log", unit="hz"),
        MIX(0.5),
    ]),
    (7, "Jet", "Flanger", "فلنجر", "modulation", set(), [
        P("rate", "Rate", "سرعت", 0.02, 10, 0.25, curve="log", unit="hz"),
        P("depth", "Depth", "عمق", 0, 1, 0.7, unit="pct"),
        P("delay", "Delay", "تأخیر", 0.1, 10, 1.5, curve="log", unit="ms"),
        P("feedback", "Feedback", "بازخورد", -0.95, 0.95, 0.6, unit="pct"),
        P("spread", "Spread", "گسترش", 0, 1, 0.5, unit="pct"),
        MIX(0.5),
    ]),
    (8, "Swirl", "Phaser", "فیزر", "modulation", set(), [
        P("rate", "Rate", "سرعت", 0.02, 10, 0.4, curve="log", unit="hz"),
        P("depth", "Depth", "عمق", 0, 1, 0.7, unit="pct"),
        P("center", "Center", "مرکز", 100, 8000, 800, curve="log", unit="hz"),
        P("stages", "Stages", "مراحل", 0, 0, 2,
          choices=[("2", "2"), ("4", "4"), ("6", "6"), ("8", "8"), ("10", "10"), ("12", "12")]),
        P("feedback", "Feedback", "بازخورد", -0.95, 0.95, 0.4, unit="pct"),
        P("spread", "Spread", "گسترش", 0, 1, 0.5, unit="pct"),
        MIX(0.5),
    ]),
    (9, "Ember", "Distortion & saturation", "دیستورشن و ساچوریشن", "color", set(), [
        P("mode", "Mode", "حالت", 0, 0, 0,
          choices=[("Tape", "نوار"), ("Tube", "لامپ"), ("Hard clip", "کلیپ سخت"), ("Fold", "تاشو")]),
        P("drive", "Drive", "درایو", 0, 48, 12, unit="db"),
        P("bias", "Bias", "بایاس", 0, 1, 0, unit="pct"),
        P("tone", "Tone", "رنگ صدا", -1, 1, 0, unit="pct"),
        P("output", "Output", "خروجی", -24, 12, 0, unit="db"),
        MIX(1),
    ]),
    (10, "Mosaic", "Bitcrusher", "بیت‌کراشر", "color", set(), [
        P("bits", "Bits", "بیت", 1, 24, 8, unit="bits"),
        P("downsample", "Downsample", "کاهش نرخ", 1, 64, 4, curve="log", unit="factor"),
        MIX(1),
        P("output", "Output", "خروجی", -24, 12, 0, unit="db"),
    ]),
    (11, "Sweep", "Filter", "فیلتر", "eqFilter", set(), [
        P("mode", "Mode", "حالت", 0, 0, 1,
          choices=[("Low-pass 12", "پایین‌گذر 12"), ("Low-pass 24", "پایین‌گذر 24"), ("High-pass 12", "بالاگذر 12"),
                   ("High-pass 24", "بالاگذر 24"), ("Band pass", "میان‌گذر"), ("Notch", "ناچ")]),
        P("cutoff", "Cutoff", "فرکانس قطع", 20, 20000, 2000, curve="log", unit="hz"),
        P("resonance", "Resonance", "رزونانس", 0, 1, 0.2, unit="pct"),
        P("drive", "Drive", "درایو", 0, 24, 0, unit="db"),
        P("lfoRate", "LFO rate", "سرعت LFO", 0.02, 20, 1, curve="log", unit="hz"),
        P("lfoSync", "LFO sync", "همگامی LFO", 0, 1, 0, kind="bool"),
        P("lfoDiv", "LFO division", "تقسیم LFO", 0, 0, 2, choices=LFO_DIVS),
        P("lfoDepth", "LFO depth", "عمق LFO", 0, 4, 0, unit="oct"),
        P("envAmount", "Envelope", "پوش", -4, 4, 0, unit="oct"),
        MIX(1),
    ]),
    (12, "Span", "Stereo widener", "پهن‌کنندهٔ استریو", "stereo", set(), [
        P("width", "Width", "پهنا", 0, 2, 1.3, unit="pct"),
        P("monoBass", "Mono bass", "بیس مونو", 0, 500, 0, curve="square", unit="hz"),
        P("haas", "Haas delay", "تأخیر هاس", 0, 30, 0, curve="square", unit="ms"),
        P("output", "Output", "خروجی", -12, 12, 0, unit="db"),
    ]),
    (13, "Tide", "Sidechain compressor", "کمپرسور سایدچین", "dynamics", {"sc"}, [
        P("source", "Source", "منبع", 0, 0, 0, choices=[("Sidechain", "سایدچین"), ("Tempo", "تمپو")]),
        P("threshold", "Threshold", "آستانه", -60, 0, -24, unit="db"),
        P("depth", "Depth", "عمق", 0, 60, 18, unit="db"),
        P("attack", "Attack", "حمله", 0.1, 200, 5, curve="log", unit="ms"),
        P("hold", "Hold", "نگه‌داشت", 0, 500, 30, curve="square", unit="ms"),
        P("release", "Release", "رهاسازی", 10, 2000, 250, curve="log", unit="ms"),
        P("keyHpf", "Key high-pass", "بالاگذر کلید", 20, 500, 20, curve="log", unit="hz"),
        P("rate", "Rate", "سرعت", 0, 0, 2, choices=PUMP_DIVS),
        P("shape", "Shape", "شکل", 0, 1, 0.5, unit="pct"),
        MIX(1),
    ]),
    (14, "Prism", "Spectrum analyzer", "آنالایزر طیف", "analysis", {"visual"}, [
        P("resolution", "Resolution", "وضوح", 0, 0, 2,
          choices=[("2048", "2048"), ("4096", "4096"), ("8192", "8192"), ("16384", "16384")]),
        P("slope", "Slope", "شیب", 0, 6, 3, unit="db"),
        P("channel", "Channel", "کانال", 0, 0, 0,
          choices=[("Mid", "میانه"), ("Side", "کناره"), ("Left", "چپ"), ("Right", "راست")]),
        P("hold", "Peak hold", "نگه‌داشت پیک", 0, 1, 1, kind="bool"),
        P("floor", "Floor", "کف", -120, -30, -90, unit="db"),
    ]),
    (15, "Trace", "Oscilloscope", "اسیلوسکوپ", "analysis", {"visual"}, [
        P("window", "Window", "پنجره", 1, 200, 20, curve="log", unit="ms"),
        P("gain", "Gain", "بهره", -24, 24, 0, unit="db"),
        P("mode", "Mode", "حالت", 0, 0, 0, choices=[("Waveform", "شکل موج"), ("Vectorscope", "وکتوراسکوپ")]),
        P("trigger", "Trigger", "تریگر", 0, 1, 1, kind="bool"),
    ]),
    (16, "Fork", "Tuner", "تیونر", "analysis", {"visual"}, [
        P("reference", "A4 reference", "مرجع A4", 415, 466, 440, unit="hz"),
        P("mute", "Mute output", "بی‌صدا کردن خروجی", 0, 1, 0, kind="bool"),
    ]),
    (17, "Tame", "De-esser", "دی‌اسر", "dynamics", set(), [
        P("frequency", "Frequency", "فرکانس", 2000, 16000, 6500, curve="log", unit="hz"),
        P("threshold", "Threshold", "آستانه", -60, 0, -30, unit="db"),
        P("range", "Range", "گستره", 0, 24, 8, unit="db"),
        P("mode", "Mode", "حالت", 0, 0, 0, choices=[("Split band", "تفکیک باند"), ("Wide band", "پهن‌باند")]),
        P("listen", "Listen", "شنیدن باند", 0, 1, 0, kind="bool"),
    ]),
    # Amp modeler: runs a loaded .nam model file, or a built-in amp
    # (drive only acts on the built-in amp).
    (18, "Kiln", "Amp modeler", "شبیه‌ساز آمپ", "color", set(), [
        P("input", "Input", "ورودی", -24, 24, 0, unit="db"),
        P("gate", "Gate", "گیت", -100, 0, -80, unit="db"),
        P("drive", "Drive", "درایو", 0, 1, 0.5, unit="pct"),
        P("bass", "Bass", "بم", -12, 12, 0, unit="db"),
        P("mid", "Mid", "میانه", -12, 12, 0, unit="db"),
        P("treble", "Treble", "زیر", -12, 12, 0, unit="db"),
        P("output", "Output", "خروجی", -24, 24, 0, unit="db"),
        MIX(1),
    ]),
]


def snake(key):
    out = ""
    for ch in key:
        out += "_" + ch.lower() if ch.isupper() else ch
    return out.upper()


def rust_float(v):
    s = repr(float(v))
    return s if "e" in s or "." in s else s + ".0"


def dart_num(v):
    v = float(v)
    return str(int(v)) if v.is_integer() else repr(v)


def dart_str(s):
    return "'" + s.replace("\\", "\\\\").replace("'", "\\'") + "'"


def gen_rust():
    lines = [
        "//! GENERATED by tool/gen_fx_specs.py from its effect table. Do not edit",
        "//! by hand: change the table and run the script, which also writes the",
        "//! Dart side (lib/model/fx_specs.g.dart).",
        "",
        f"pub const NUM_KINDS: usize = {len(EFFECTS)};",
        f"pub const MAX_PARAMS: usize = {MAX_PARAMS};",
        "",
        "/// 0 continuous, 1 integer, 2 toggle, 3 choice (integer index).",
        "#[derive(Clone, Copy, Debug, PartialEq)]",
        "pub struct ParamRange {",
        "    pub min: f32,",
        "    pub max: f32,",
        "    pub def: f32,",
        "    pub step: u8,",
        "}",
        "",
        "impl ParamRange {",
        "    /// Clamps (and rounds stepped parameters); non-finite input gives the default.",
        "    pub fn clamp(&self, v: f32) -> f32 {",
        "        if !v.is_finite() {",
        "            return self.def;",
        "        }",
        "        let v = v.clamp(self.min, self.max);",
        "        if self.step == 0 { v } else { v.round() }",
        "    }",
        "}",
        "",
        "const fn p(min: f32, max: f32, def: f32, step: u8) -> ParamRange {",
        "    ParamRange { min, max, def, step }",
        "}",
        "",
        "pub mod kind {",
    ]
    for code, name, *_ in EFFECTS:
        lines.append(f"    pub const {name.upper()}: u8 = {code};")
    lines += ["}", "", "/// Names, for diagnostics only (the UI has its own labels).",
              "pub const NAMES: [&str; NUM_KINDS] = ["]
    for _, name, *_ in EFFECTS:
        lines.append(f'    "{name}",')
    lines += ["];", "", "/// Kinds with a sidechain input.", "pub const SIDECHAIN: [bool; NUM_KINDS] = ["]
    for e in EFFECTS:
        lines.append(f"    {'true' if 'sc' in e[5] else 'false'},")
    lines += ["];", "", "/// Kinds that keep an audio tap for a display (spectrum, scope, tuner).",
              "pub const VISUAL: [bool; NUM_KINDS] = ["]
    for e in EFFECTS:
        lines.append(f"    {'true' if 'visual' in e[5] else 'false'},")
    lines += ["];", "", "pub static PARAMS: [&[ParamRange]; NUM_KINDS] = ["]
    step = {"cont": 0, "int": 1, "bool": 2, "choice": 3}
    for code, name, _, _, _, _, params in EFFECTS:
        assert len(params) <= MAX_PARAMS, name
        lines.append("    &[")
        for prm in params:
            lines.append(f"        p({rust_float(prm['lo'])}, {rust_float(prm['hi'])}, {rust_float(prm['d'])}, "
                         f"{step[prm['kind']]}), // {prm['key']}")
        lines.append("    ],")
    lines.append("];")
    for code, name, _, _, _, _, params in EFFECTS:
        lines += ["", f"pub mod {name.lower()} {{"]
        if name == "Contour":
            lines += [
                f"    pub const BANDS: usize = {len(EQ_BANDS)};",
                "    pub const PER_BAND: usize = 6;",
                "    pub const ON: usize = 0;",
                "    pub const TYPE: usize = 1;",
                "    pub const FREQ: usize = 2;",
                "    pub const GAIN: usize = 3;",
                "    pub const Q: usize = 4;",
                "    pub const SLOPE: usize = 5;",
                f"    pub const OUTPUT: usize = {len(params) - 1};",
            ]
        else:
            for i, prm in enumerate(params):
                lines.append(f"    pub const {snake(prm['key'])}: usize = {i};")
        lines.append("}")
    lines.append("")
    return "\n".join(lines)


def gen_dart():
    kinds = {"cont": "continuous", "int": "integer", "bool": "toggle", "choice": "choice"}
    curves = {"lin": "linear", "log": "log", "square": "square"}
    units = {"": "none", "db": "db", "hz": "hz", "ms": "ms", "s": "s", "pct": "pct", "ratio": "ratio",
             "oct": "oct", "bits": "bits", "factor": "factor"}
    lines = [
        "// GENERATED by tool/gen_fx_specs.py from its effect table. Do not edit",
        "// by hand: change the table and run the script, which also writes the",
        "// Rust side (native/mm6_engine/src/fx/specs.rs).",
        "",
        "// ignore_for_file: lines_longer_than_80_chars",
        "",
        "enum FxParamKind { continuous, integer, toggle, choice }",
        "",
        "/// How a knob position maps onto the value range.",
        "enum FxCurve { linear, log, square }",
        "",
        "enum FxUnit { none, db, hz, ms, s, pct, ratio, oct, bits, factor }",
        "",
        "enum FxCategory { eqFilter, dynamics, space, modulation, color, stereo, analysis }",
        "",
        "class FxChoice {",
        "  const FxChoice(this.en, this.fa);",
        "  final String en;",
        "  final String fa;",
        "}",
        "",
        "class FxParamSpec {",
        "  const FxParamSpec({",
        "    required this.key,",
        "    required this.en,",
        "    required this.fa,",
        "    required this.min,",
        "    required this.max,",
        "    required this.def,",
        "    this.kind = FxParamKind.continuous,",
        "    this.curve = FxCurve.linear,",
        "    this.unit = FxUnit.none,",
        "    this.choices = const [],",
        "  });",
        "",
        "  final String key;",
        "  final String en;",
        "  final String fa;",
        "  final double min;",
        "  final double max;",
        "  final double def;",
        "  final FxParamKind kind;",
        "  final FxCurve curve;",
        "  final FxUnit unit;",
        "  final List<FxChoice> choices;",
        "}",
        "",
        "class FxKindSpec {",
        "  const FxKindSpec({",
        "    required this.code,",
        "    required this.name,",
        "    required this.en,",
        "    required this.fa,",
        "    required this.category,",
        "    required this.sidechain,",
        "    required this.visual,",
        "    required this.params,",
        "  });",
        "",
        "  /// Engine kind code.",
        "  final int code;",
        "",
        "  /// Product name (the same in every language).",
        "  final String name;",
        "  final String en;",
        "  final String fa;",
        "  final FxCategory category;",
        "  final bool sidechain;",
        "  final bool visual;",
        "  final List<FxParamSpec> params;",
        "}",
        "",
        f"const fxMaxParams = {MAX_PARAMS};",
        "",
        "const fxKindSpecs = <FxKindSpec>[",
    ]
    for code, name, en, fa, cat, flags, params in EFFECTS:
        lines += [
            "  FxKindSpec(",
            f"    code: {code},",
            f"    name: {dart_str(name)},",
            f"    en: {dart_str(en)},",
            f"    fa: {dart_str(fa)},",
            f"    category: FxCategory.{cat},",
            f"    sidechain: {'true' if 'sc' in flags else 'false'},",
            f"    visual: {'true' if 'visual' in flags else 'false'},",
            "    params: [",
        ]
        for prm in params:
            extra = []
            if prm["kind"] != "cont":
                extra.append(f"kind: FxParamKind.{kinds[prm['kind']]}")
            if prm["curve"] != "lin":
                extra.append(f"curve: FxCurve.{curves[prm['curve']]}")
            if prm["unit"]:
                extra.append(f"unit: FxUnit.{units[prm['unit']]}")
            if prm["choices"]:
                ch = ", ".join(f"FxChoice({dart_str(a)}, {dart_str(b)})" for a, b in prm["choices"])
                extra.append(f"choices: [{ch}]")
            tail = "".join(", " + x for x in extra)
            lines.append(
                f"      FxParamSpec(key: {dart_str(prm['key'])}, en: {dart_str(prm['en'])}, fa: {dart_str(prm['fa'])}, "
                f"min: {dart_num(prm['lo'])}, max: {dart_num(prm['hi'])}, def: {dart_num(prm['d'])}{tail}),")
        lines += ["    ],", "  ),"]
    lines.append("];")
    lines += ["", "/// Engine kind codes.", "abstract final class FxKind {"]
    for code, name, _, _, _, _, _ in EFFECTS:
        lines.append(f"  static const {name[0].lower() + name[1:]} = {code};")
    lines.append("}")
    for code, name, _, _, _, _, params in EFFECTS:
        lines += ["", f"/// Parameter indices of {name}.", f"abstract final class {name}P {{"]
        if name == "Contour":
            lines += [
                f"  static const bands = {len(EQ_BANDS)};",
                "  static const perBand = 6;",
                "  static const on = 0;",
                "  static const type = 1;",
                "  static const freq = 2;",
                "  static const gain = 3;",
                "  static const q = 4;",
                "  static const slope = 5;",
                f"  static const output = {len(params) - 1};",
                "",
                "  /// Index of `field` of band `band` (0-based).",
                "  static int band(int band, int field) => band * perBand + field;",
            ]
        else:
            for i, prm in enumerate(params):
                lines.append(f"  static const {prm['key']} = {i};")
        lines.append("}")
    lines.append("")
    return "\n".join(lines)


def main():
    os.makedirs(os.path.dirname(RUST_OUT), exist_ok=True)
    with open(RUST_OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(gen_rust())
    with open(DART_OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(gen_dart())
    print(f"wrote {os.path.relpath(RUST_OUT, ROOT)} and {os.path.relpath(DART_OUT, ROOT)}")


if __name__ == "__main__":
    main()
