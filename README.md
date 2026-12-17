# Music Maker 6

[فارسی](README.fa.md)

A studio for making music on Windows: write beats and melodies, arrange them into a song, record, mix, and export the result. The interface is in English and Persian and the sound comes from an audio engine of its own, written in Rust.

![The sample song in the Playlist](docs/design/sample_song_dark_en.png)

## What it does

- **Channel Rack:** step sequencer with velocity, pan and pitch for each step, swing, groups.
- **Piano Roll:** chords, scales, ghost notes, slides, quantize, strum, arpeggio.
- **Playlist:** patterns, audio and automation on as many tracks as you need; stretch, split, fade, markers.
- **Instruments:** Trio (subtractive), Orbit (FM), Kitbox (drum pads), a sampler, and a player for `.sf2` SoundFonts. All built-in sounds are made by the engine; there are no third-party samples.
- **Mixer:** 32 inserts and a master, ten effects each, sends, sidechain, meters.
- **Plug-ins:** CLAP instruments and effects, with their own windows, automation and latency compensation.
- **Recording:** audio and MIDI, punch in and out, monitoring, latency compensation. The computer keyboard plays notes too.
- **Automation** of knobs and faders, drawn or recorded.
- **Files:** projects keep their sounds in one `.mm6` file; autosave and recovery after a crash; export to WAV, FLAC, MP3 (with ffmpeg installed), stems and MIDI.
- **Narration (off until you switch it on):** turns text into speech with [VoiceStudio](https://github.com/debpalash/VoiceStudio), a separate program on your computer.
- Every shortcut can be changed, and everything is open to the keyboard and to screen readers.

## Install

The installer is `MusicMaker6-1.0.0-x64-setup.exe`. It needs 64-bit Windows 10 (version 1809 or later) or 11, installs for the current user without administrator rights, and can open `.mm6` files with the app.

It is not signed, so Windows SmartScreen warns about an unknown publisher. "More info" and then "Run anyway" starts it.

At the first start a short guide opens. **Help › Open the sample song** loads a finished song to listen to and take apart.

## Plug-ins

Music Maker 6 plays 64-bit CLAP plug-ins. It looks for them only when you ask: **Settings › Plug-ins › Look for plug-ins**. Afterwards they are in the effect menu of every mixer slot and in the menu that adds a channel. Standard folders are `C:\Program Files\Common Files\CLAP` and `%LOCALAPPDATA%\Programs\Common\CLAP`; others can be added.

Plug-ins run inside the app, so one that crashes takes the app down with it. Autosave brings the project back, and a plug-in that crashed while it was starting is switched off until you allow it again.

## Your files

| What | Where |
|---|---|
| Projects, exports, recordings, narration | `Music\Music Maker 6` |
| Autosave, templates, the error log | `%APPDATA%\Music Maker 6` |
| Sounds unpacked from projects | `%LOCALAPPDATA%\Music Maker 6` |

The app sends nothing to anyone. The error log stays on your computer; **Settings › Storage** shows where it is.

## Build it

You need Flutter (stable), Visual Studio Build Tools 2022 with the C++ workload, and Rust (stable, `x86_64-pc-windows-msvc`).

```
flutter run -d windows
flutter build windows --release
powershell -ExecutionPolicy Bypass -File tool\build_installer.ps1    # needs Inno Setup 6
```

Checks:

```
flutter analyze
flutter test                                  # one file after the other, see dart_test.yaml
flutter test integration_test -d windows      # real engine and real audio device, master muted
cd native/mm6_engine && cargo test && cargo clippy --all-targets    # also builds the plug-in for the integration test
```

After changes to:

| Changed | Run |
|---|---|
| the engine's interface (`native/mm6_engine/src/api`) | `flutter_rust_bridge_codegen generate` (version 2.12.0) |
| texts (`lib/l10n/*.arb`) | `flutter gen-l10n` |
| icons | `python tool/gen_icons.py` |
| the look of a screen | `flutter test --update-goldens test/golden`, then look at `docs/design/` |
| Rust dependencies | `python tool/collect_rust_licenses.py` |

More: [architecture](docs/ARCHITECTURE.md), [progress log](docs/PROGRESS.md), [specification (Persian)](docs/SPEC.md), [pictures of every screen](docs/design/).

## About

Made by **6arshid** · info@6arshid.com · [6arshid.com](https://www.6arshid.com)

The licences of all libraries and fonts are in the app under **Help › About › Open-source licenses**.
