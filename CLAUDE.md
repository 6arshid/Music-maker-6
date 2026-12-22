# Edner records 6 — rules for every session

Full spec (source of truth, Persian): `docs/SPEC.md`. Progress log: `docs/PROGRESS.md`. Architecture: `docs/ARCHITECTURE.md`.

## What this is
A full DAW (FL-Studio-class workflow) in Flutter (Windows first) + a Rust audio engine in `native/mm6_engine` bridged with `flutter_rust_bridge` v2.
Package `edner_records_6`, app id `com.sixarshid.musicmaker6`. Developer: 6arshid · info@6arshid.com · www.6arshid.com.

## Legal / identity
- Never copy names, logos, icons, skins, sounds, samples or plugin names from FL Studio / Image-Line. Workflow inspiration only; all tool names are our own.
- Libraries: MIT / BSD / Apache-2.0 / zlib / MPL / OFL (fonts) only. No GPL/AGPL code linked into the app. Every license shows on the Licenses page.
- Default sounds are synthesized by our own engine, or CC0 with a license file.
- VoiceStudio is AGPL: talk to it over HTTP only, never copy or bundle its code; never install it silently.

## Design (see SPEC "طراحی اختصاصی")
- Concept: analog console + editorial typography. Dense, precise, hardware-like.
- Forbidden: purple/blue gradients, glassmorphism, neon/glow, emoji, rounded card grids with shadows, pill buttons, Material AppBar/ripple/icons, Inter/Roboto/Space Grotesk, springy animations.
- All colors come from the `Mm6Colors` ThemeExtension — never hard-code colors in widgets. Light theme is designed separately (bone paper), not inverted.
- Fonts bundled in assets: Estedad (fa), IBM Plex Sans Condensed (en), IBM Plex Mono (numbers, tabular). Sizes 11/12/13/15/20/28.
- 4 px grid; radius 3 (controls) / 6 (panels); hairlines instead of shadows; animations 120–180 ms, no springs.
- Icons: our own SVG set, 1.5 px stroke on a 20 px grid.

## RTL rule
Persian: shell (menus, dialogs, settings, browser) is RTL. Every time-based editor (playlist, piano roll, step sequencer, automation, waveform) is ALWAYS wrapped in `Directionality(textDirection: TextDirection.ltr)`.

## Real-time audio rules (Rust)
- Inside the audio callback: no allocation, no locks, no I/O, no logging. Preallocate; use `rtrb` lock-free queues UI↔engine.
- Sample-accurate event scheduling. PPQ = 960.
- Dart project model is the source of truth (Command pattern undo/redo); changes are sent to the engine as commands. Engine sends position / meters / spectrum to UI at ~60 Hz.
- DSP must be tested: filter response, no NaN, no clicks at note start/end.

## UI performance
Grids, piano roll, waveforms: CustomPainter, paint visible region only, RepaintBoundary + caching. Playhead on its own layer driven by a Ticker. Waveform peak summaries computed in Rust (multi-level).

## Workflow
- Go stage by stage (SPEC "مراحل کار"). Never declare a feature done if it is a placeholder button or demo data.
- After each stage: `flutter analyze` clean, `flutter test` + `cargo test` green, `flutter build windows` OK, git commit, update `docs/PROGRESS.md`, short report to the user (what was built, how to try it, next stage).
- Ask before installing anything large (Rust toolchain, VS Build Tools, VoiceStudio, models).
- Any deviation from the spec: write the reason in `docs/PROGRESS.md` and tell the user.
- The user writes in Persian; reply in Persian.
