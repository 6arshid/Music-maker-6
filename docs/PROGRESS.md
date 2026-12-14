# Music Maker 6 — progress log

Spec: `docs/SPEC.md` · Architecture & stage plan: `docs/ARCHITECTURE.md`

| Stage | Status |
|---|---|
| 0 — Setup, design system, shell | done (design approved) |
| 1 — Engine core, Channel Rack, step sequencer | done |
| 2 — Piano roll, synths, MIDI | done |
| 3 — Playlist, song mode, audio clips | **done** |
| 4 — Mixer, effects, routing, sidechain | not started |
| 5 — Automation, audio recording | not started |
| 6 — Project files, undo/redo, browser, export | not started |
| 7 — VoiceStudio narration | not started |
| 8 — Polish, installer | not started |
| 9 — Optional: CLAP/VST3, mobile layouts | not started |

---

## Stage 3 — 2026-12-15

### Built
- **Song mode in the engine** (`native/mm6_engine/src/engine/clips.rs`, `song.rs`): the playlist arrangement (tracks, pattern clips, audio clips, loop range) is part of the song the engine swaps in atomically.
  - Pattern clips loop their pattern for the clip's length; notes are cut at the clip end and at each loop end. Trimmed clips start inside the pattern (clip offset).
  - Audio clips play from 256 preallocated clip voices: sample-accurate start, offset into the file, gain, sine fade in/out with a short anti-click ramp at every edge, routing to the track's mixer insert. Starting playback, seeking or looping into the middle of a clip starts it at the right spot with a ramp.
  - Editing a playing clip (move, trim, settings) keeps it playing and crossfades to the new version; untouched clips are not disturbed by a resync.
  - Loop: the loop range when set, else the whole song rounded to bars. With loop off the song stops by itself at its end (the transport follows).
  - Track mute / solo (exclusive) and clip mute; muted voices keep running silently, so unmuting is instant.
- **Time-stretch and pitch-shift for audio clips:** three speed modes per clip — Original (pitch changes keep the timing), Varispeed (speed and pitch together, resampled live) and Stretch (time ratio changes the length, not the pitch). Stretched copies are rendered off the audio thread by our own phase vocoder with phase locking and transient detection (`dsp/stretch.rs`, FFT by `realfft`, MIT/Apache). Clips can follow the project tempo (recorded BPM).
- **Waveform peaks** come from a multi-level min/max pyramid computed in Rust (32 / 128 / 512 / 2048 / 8192 frames per pair); the playlist fetches only the level that fits the zoom and caches it.
- **Playlist** (F5; always left-to-right):
  - Tools: draw, paint, select, slice, erase. Snap: bar / beat (follow the time signature) … 1/32, triplets, off.
  - Click places the source (the current pattern or an audio file chosen in the source menu; “Import audio file…” loads a file); a new audio clip gets the file's length. Clicking a clip makes it the source. The first clip of a song switches the transport to song mode.
  - Drag moves clips across time and tracks (Shift copies; dragging below the last track adds tracks), the left edge trims, the right edge resizes, **Alt + right edge stretches audio**, the handles under an audio clip's name set fades. Paint repeats a clip along a drag; slice cuts every clip the vertical line crosses; erase deletes; marquee selection (select tool or Ctrl-drag).
  - Clip menu: properties (audio), edit pattern, make unique, split here, mute/unmute, color, duplicate, delete. Double-click opens the pattern (piano roll for a one-channel pattern, else the channel rack) or the audio clip dialog.
  - Keys: Delete, Esc, Ctrl+A, Ctrl+D (duplicate after the selection), arrows (move by the grid / by a track).
  - Track headers: color, name (double-click renames), mute, solo, menu (rename, color, mixer insert, add below, move, delete with confirmation). New projects start with 8 tracks; there is no track limit.
  - Ruler: click plays from there in song mode, drag sets the loop range, right-click adds markers / clears or sets the loop range; markers drag, rename (double-click) and delete.
  - Clips show pattern previews (lanes per channel, or pitch for one-channel patterns, with repeat marks) and waveforms shaped by gain and fades; stretched audio that is still being prepared shows an accent strip; missing files are hatched.
  - Follow scrolls the view with the play position; wheel scrolls, Shift+wheel scrolls sideways, Ctrl+wheel zooms time, Alt+wheel changes the track height, middle-drag pans. Only the visible region is painted.
- **Audio clip dialog:** gain, fades, pitch, time ratio (knobs), speed mode, follow tempo + recorded BPM, fit length to the file, reset, file details, “preparing” status. Every edit is live and undoable.
- Every playlist edit is a project edit with undo/redo; a drag is one undo step.

### How to try
1. Program a beat in the Channel Rack (pattern 1). Press **F5**: click a track in the playlist — the pattern is placed and the transport switches to SONG. Press Space.
2. Add pattern 2 in the rack (the “+” next to the pattern selector), program something else, then place it on track 2. Use the source menu in the playlist toolbar to switch patterns.
3. Source menu → “Import audio file…” → choose a WAV/FLAC/MP3; click a track to place it. Alt-drag its right edge to stretch it, drag the small handles under its name for fades, double-click it for pitch, speed mode and follow-tempo.
4. Drag in the ruler to loop a section; right-click the ruler to add markers. Turn the transport's loop button off and the song stops at its end.

### Deviations from the spec (and why)
1. **Automation clips move to stage 5**, together with the automation system they belong to (curves, recording, “Create automation clip” on every knob). Their targets — mixer and effect parameters — arrive in stage 4; building the clip type now would have been a placeholder.
2. **Time-stretch is rendered, not computed live.** Each stretch/pitch setting is rendered once in the background into a stretched copy (cached, unused copies evicted); while it renders the clip plays a resampled stand-in with the correct timing (only the pitch is off for a moment). This keeps the audio thread cheap and the quality high. The plan named `rubato`, but rubato is a resampler, not a time-stretcher, so the stretcher is our own phase vocoder.
3. **A clip placed under the playhead while playing starts at its next start** (or after a seek or loop), not instantly in the middle; edited clips that are already playing continue with a crossfade.
4. **Fades have one shape** (sine); fade curve shapes can follow with automation curves in stage 5.
5. **The mixer insert of a track** routes its audio clips to the same insert buses the channels use; the mixer panel itself is built in stage 4.

### Verification (stage 3 gate)
- `cargo test`: 98 passed, 1 ignored (real device). New: pattern clips repeat and cut at the clip end, clip offset, audio clip onset and declicked edges, fades, mid-clip entry, loop range wrap (also entered inside a clip), whole-song bar loop, auto-stop, stretched variant speed, tempo lock, resync crossfade, moving a playing clip, stop fade, track mute/solo/clip mute, insert routing, offset and gain, 300 overlapping clips stay finite, arrangement validation; phase vocoder (pitch and level kept, hits land at the stretched times, chords survive, noise/silence finite, per-channel); peak pyramid levels match the audio; variant ids, stand-ins and eviction; arrangement sync, variant requests and missing audio; offline render of an arrangement with pattern and audio clips. `cargo clippy --all-targets`: clean.
- `flutter analyze`: no issues. `flutter test`: 173 passed. New: clip timing mirrors the engine, trim/resize/stretch/split/duplicate tools, arrangement JSON and engine description, project edits (tracks past the end, merged drags, split/mute/color/delete, make unique, deleting a pattern or track removes its clips, track settings and exclusive solo, markers, loop range, audio clip settings, 2000 clips stay sorted), engine sync (arrangement resync, stretched copy rendered after a pause then resynced, failed render not retried, a dragged setting renders once, tempo change re-renders tempo-locked clips, unknown audio loaded once), playlist widget tests (placing on the grid + song mode, move across tracks, Shift-copy, tracks added below, trim/resize/Alt-stretch, fade handles, paint and marquee, slice/erase/keys, clip menu mute and make unique, double-click opens the pattern, ruler locate/loop/markers, track header mute/solo/rename/add, importing audio + dialog edits, follow, waveform level choice, 150 tracks × 3000 clips scroll), and layout goldens `docs/design/playlist_dark_en.png` / `playlist_light_fa.png`.
- `flutter build windows --release`: succeeded; the release exe starts and stays running (≈ 425 MB private memory at start-up, see stage 2 note 5).

### Next: stage 4
Mixer (32 inserts + master, 10 effect slots each, sends, sidechain, routing), the effect set from the spec under our own names, EQ with spectrum, meters, scope and tuner.

---

## Stage 2 — 2026-12-14

### Built
- **Instruments in the engine** (`native/mm6_engine/src/instruments/`), all synthesized by our own code, real-time safe (voice state preallocated, no allocation/locks in the callback):
  - **Trio** — subtractive synth: 3 oscillators (sine/saw/square with pulse width/triangle/noise, PolyBLEP anti-aliasing, octave/semitone/fine), up to 8 unison voices with detune and stereo spread, multimode filter (LP/HP/BP/notch) with its own envelope, key tracking and drive compensation + soft limiter, amp envelope, 2 LFOs (sine/saw/square/triangle/S&H → pitch/cutoff/amp/pulse width), glide.
  - **Orbit** — 4-operator FM synth, 8 algorithms, operator ratio/detune/level/envelope/velocity, feedback on operator 4, glide.
  - **Kitbox** — 16-pad drum machine (keys C2–D#3): per-pad sound (built-in or file), tune, decay, level, pan, choke groups (open/closed hats choke by default).
  - **SoundFont player** — any `.sf2` through `rustysynth` (MIT): preset browser incl. percussion banks (bank 128 → MIDI channel 10), font loaded once and shared, synth state kept across project resyncs.
  - **Slide notes** (glide the sounding note to the new pitch over the slide note's length) and portamento for Trio/Orbit.
- **Factory presets:** 10 Trio (Saw Lead, Wide Stack, Sub Bass, Acid Line, Soft Pad, Pluck, Square Lead, Brass, Noise Sweep, Init) and 7 Orbit (Electric Piano, Bell, FM Bass, Drawbar Organ, Brass Section, Glass Pad, Init); all our own patches.
- **Instrument editor** (double-click a channel): hardware-style sections with knobs and segmented choices, preset menu, algorithm diagram for Orbit, 4×4 pads for Kitbox, preset list for SoundFonts, mix row (volume/pan/pitch/insert), on-screen keyboard. Knob moves take a fast path to the engine (no full resync) and merge into one undo step per drag.
- **Piano roll** (F7 or channel menu → Piano roll; always left-to-right): draw / paint / select / erase tools, move and resize with snap (bar … 1/32 step, triplets, off), marquee and Shift/Ctrl selection, right-drag erase, velocity and pan lane (draw strokes), chord stamp (12 chord types), scale highlighting (11 scales), ghost notes of other channels, slide-note toggle, tools menu (quantize, quantize ends, humanize, strum up/down, arpeggiate up/down/up-down/random, legato, transpose ±1/±12, select all, duplicate), keyboard shortcuts (Delete, Esc, Ctrl+A/Q/D, arrows, Shift+arrows = octave), wheel scroll, Ctrl+wheel horizontal zoom, Alt+wheel vertical zoom, ruler click sets the position, key column auditions, playhead. Patterns grow by whole bars when notes go past the end.
- **Channel Rack:** “+ Channel” offers Trio/Orbit (with preset submenus), Kitbox and SoundFont…; channels with melodies show a mini piano roll instead of step buttons (click opens the piano roll).
- **Live input:** computer keyboard as piano (two rows = two octaves, `[` `]` change octave; physical keys, so it works with a Persian layout; disabled while typing in a text field), MIDI input via `midir` (Options → Settings → MIDI input; device remembered; sustain pedal, all-notes-off; notes are routed inside Rust straight to the selected channel for lowest latency). Input follows the selected rack channel.
- **Recording:** with Record armed and the transport playing, played notes (keyboard, MIDI, on-screen keys) are written into the current pattern; each take is one undo step; notes still held at stop are closed at the stop position.

### How to try
1. “+ Channel” → Trio → Acid Line. Press **F7** (or channel menu → Piano roll), draw notes, play (Space).
2. Turn on the typing-keys toggle in the piano-roll toolbar and play with Z…M / Q…P; `[` `]` change octave.
3. Double-click the channel: change cutoff/resonance while the pattern plays; pick other presets.
4. “+ Channel” → Kitbox: click the pads; draw drums in the piano roll (C2 = pad 1).
5. “+ Channel” → SoundFont… → choose any `.sf2` (e.g. a GM font) → pick a preset.
6. Options → Settings → MIDI input: choose your keyboard; arm Record in the transport bar and press Play to record.

### Deviations from the spec (and why)
1. **SoundFont note timing** is quantised to the SoundFont synth's 32-frame block (≤ 0.7 ms at 48 kHz); our own instruments and the sampler stay sample-accurate.
2. **Slide time = length of the slide note** (no separate slide-time knob); this keeps slides editable in the piano roll.
3. **The piano roll edits the selected rack channel** (one channel at a time, other channels as ghost notes), instead of a separate channel selector in the roll window; the toolbar has a target dropdown.
4. **Release profile uses 4 codegen units** instead of 1: rustc 1.100 / LLVM crashes (`STATUS_ACCESS_VIOLATION`) when compiling the engine as one unit, with or without LTO. Thin LTO is kept.
5. **Memory:** the release app uses ≈ 470 MB private memory at start-up on the test machine; the engine accounts for a small part (a voice is 576 bytes). To be profiled in stage 8.

### Verification (stage 2 gate)
- `cargo test`: 66 passed, 1 ignored (real device). New: Trio pitch accuracy, click-free release, unison stereo, extreme LFO bounded, glide; Orbit pure sine / FM harmonics / all algorithms finite and releasing; SoundFont from an in-memory test font (preset list, render, onset, stop, survives resync, preview note-off); slide and portamento; kit key mapping, choke, pad decay; synth fast path; instrument change fades; controller builds each SoundFont synth once; MIDI parsing. `cargo clippy --all-targets`: clean.
- `flutter analyze`: no issues. `flutter test`: 129 passed. New: instrument model (knob mapping, clamping, DTOs, presets, JSON incl. slide notes, structure vs. knob changes), note tools (quantize/strength, humanize bounds, strum, arpeggiate, legato, chords, scales), engine sync (Trio/Orbit/kit fast paths, pad sound → resync, SoundFont auto-load then resync, failed font reported once), live input (typing keys, octave shift, retargeting + MIDI target, MIDI notes not sent twice, armed recording as one undo step, nothing recorded when not armed), piano roll widget tests (draw + audition, move, resize, right-click erase, transpose/octave/duplicate/delete keys, chord stamp, velocity lane stroke, key column audition), instrument editor (preset, knob drag + undo, Orbit, Kitbox pads + pad knob, SoundFont presets, layout without overflow in English and Persian).
- `flutter build windows --release`: succeeded; release exe starts and stays running.

### Next: stage 3
Playlist and song mode: unlimited tracks, pattern / audio / automation clips, split, fades, markers, make unique, time-stretch and pitch-shift for audio clips, multi-level waveform peaks from Rust.

---

## Stage 1 — 2026-12-14

### Built
- **Real-time engine** (`native/mm6_engine/src/engine.rs`): runs inside the cpal callback with no allocation, lock, I/O or logging. Commands arrive over an `rtrb` lock-free queue; a whole new song is handed over as a `Box` and the old one leaves through a garbage queue so memory is never freed on the audio thread. 256-frame internal blocks; notes start at their **exact sample** (voice start offset inside the block).
- **Transport:** play / pause / stop, tempo, time signature, pattern loop with in-block wrap, song mode (advances; arrangement playback comes with the playlist in stage 3), **metronome** (accented downbeat), **count-in** (one bar before recording when record is armed).
- **Sampler voices** (256-voice pool, oldest-voice fade-out above 224 so a slot is always free): 4-point Hermite interpolation, pitch (root key + transpose), one-shot / loop / reverse, ADSR with minimum attack 0.8 ms and release 4 ms, a 64-frame fade at abrupt sample ends, state-variable filter (LP/HP/BP/notch, cutoff, resonance), smoothed gain/pan (no zipper noise).
- **Mixing:** every channel feeds one of 32 inserts or the master (insert number per channel); per-bus smoothed volume/pan/mute, peak + RMS metering of all 33 buses.
- **Default sounds synthesized by the engine** (no third-party samples): kick, kick punch, snare, clap, rim, closed/open hat, shaker, three toms, cowbell, crash, sub bass, pluck, two metronome clicks. All normalized to −6 dBFS with a short fade-in/out.
- **Sample loading:** WAV, FLAC, MP3, OGG/Vorbis, AAC/M4A via symphonia (decoded off the audio thread, cached in a sample bank). Waveform peaks are computed in Rust.
- **Audio device:** WASAPI output through cpal; device list, system-default fallback, buffer size choice (default/64…2048), live status (device, rate, latency) and device errors. Choices persist; the saved device opens at start-up.
- **Telemetry at ~60 Hz** over a flutter_rust_bridge stream: play position, playing/count-in, DSP load, active voices, meters. Dart side: peak hold (1.5 s, then 20 dB/s fall) and smooth peak release.
- **Project model** (`lib/model/`) — the single source of truth: channels (name, sample, colour, group, all sampler parameters), patterns (named, 1–64 steps in the rack, notes per channel), swing. JSON round-trip ready for project files (stage 6).
- **Undo / redo** for every edit (Edit menu with the action name, Ctrl+Z / Ctrl+Y / Ctrl+Shift+Z). A knob drag or a paint stroke is one undo step. Pattern selection is navigation, not an edit.
- **Engine sync:** parameter-only edits (knobs, mute, solo, insert) take a fast per-channel path; structural edits (steps, channels, samples) send the project, which the engine swaps in atomically.
- **Channel Rack** (always LTR, also in Persian): per channel a mute LED (right-click = solo), pan and volume knobs, insert number (drag/scroll), name button (press = audition + select, Ctrl-click = multi-select, double-click = settings, right-click = menu), and a 16th-note step grid (click toggles, drag paints, right-drag erases; playing step highlighted). Toolbar: add channel (built-in sound or audio file), pattern selector / previous / next / new / rename / clone / delete, length stepper, swing knob, step graph lanes (velocity / pan / pitch per step, drawn with the mouse), group filter. Channel menu: settings, rename, colour, group, fill every 1/2/4/8, shift left/right, clear, replace sample, insert channel below, clone, move up/down, delete (all selected channels).
- **Channel settings window:** sample (file path, waveform, info, load file / built-in), one-shot / loop / reverse, root key, pitch ±24 st, ADSR, filter type / cutoff / resonance, volume / pan / insert — all live and undoable.
- **Transport bar** now drives the engine: the time readout follows the engine position, CPU shows real DSP load, a stereo master meter sits next to it. Hint bar shows engine + device state (click → audio settings).
- **Licences:** all 76 Rust crates linked into the engine are collected by `tool/collect_rust_licenses.py` (from `cargo metadata`, Windows target, normal dependencies) into `assets/licenses/rust_crates.json` and shown on the licences page. The script fails if any crate has no permissive option (GPL/AGPL/LGPL). Result: MIT / Apache-2.0 / BSD / Zlib / MPL-2.0 (symphonia) / Unlicense-or-MIT / Unicode-DFS (together with MIT/Apache). New Dart dependency: `file_picker` (MIT).

### How to try
- Run `build\windows\x64\runner\Release\music_maker_6.exe` (or `flutter run -d windows`). Sound plays through the system default output; change it in Options → Settings → Audio.
- In the Channel Rack click a few steps on Kick / Clap / Hat / Snare and press Space (or the play button). Drag across steps to paint, right-drag to erase, Ctrl+Z to undo.
- Turn on the metronome, change tempo (drag the BPM display), raise Swing.
- Press a channel name to hear it; double-click it for the sampler settings; right-click for the channel menu. "+ Channel → Load audio file…" loads your own WAV/MP3/FLAC/OGG.
- VEL / PAN / PITCH open the step graph for the selected channel.

### Not functional yet (later stages)
- Piano roll, synthesizers, MIDI input (stage 2); playlist / song arrangement and audio clips (stage 3) — Song mode advances the clock but has nothing to play yet; mixer UI and effects (stage 4; the engine already routes channels to inserts); recording (stage 5; Record arms the count-in only); saving projects (stage 6).

### Deviations from the spec (and why)
1. **Channel Rack length capped at 64 steps** in the rack UI (the model and engine accept longer patterns). Longer patterns are edited in the piano roll (stage 2).
2. **Built-in sounds at −6 dBFS** instead of full scale, so a default beat keeps headroom on the master (a test renders a beat and checks it does not clip).
3. **Steps play at the sample's original pitch** (channel root key C4 = key 60, like hardware samplers); pitched built-ins (sub bass C2) report their musical root in the sample info for the piano roll.
4. **Permissive licences beyond the spec list:** ISC/Unicode/Unlicense/0BSD/CC0/BSL are accepted by the licence script — all permissive, none copyleft; currently only Unicode-DFS (together with MIT/Apache) and Unlicense-or-MIT occur.
5. **WASAPI buffer:** in shared mode the device may raise a requested buffer to its minimum (e.g. 256 → 444 frames on the test machine); the status line shows the real value.
6. Release builds intermittently fail once with MSB8066 right after Rust changes and succeed on the immediate re-run (seen in stages 0 and 1; cargokit/MSBuild timing). Not a code error.

### Verification (stage 1 gate)
- `cargo test`: 33 passed — filter response (LP/HP/BP), resonance and stability, ADSR shape and click-free release, Hermite interpolation, smoothing, decode round trip, kit sounds (finite, normalized, start and end silent), **onset sample accuracy** (tick 960 at 120 BPM / 48 kHz → frame 24000 exactly), swing offset, pattern wrap, click-free note start/end and stop, mute/solo, count-in, preview note-on/off, no NaN under extreme parameters, voice-pool bound, metronome on every beat, **integration: drum pattern → offline render → 32-bit WAV → read back → RMS > 0.01 and peak < 1.0**, telemetry peaks, controller mirror. `cargo clippy --all-targets`: clean.
- Real device (ignored test, run manually): default output (Realtek, 44.1 kHz) played a kick/hat pattern with metronome: master peak 0.70, DSP load 9.5 %, transport advanced 2919 ticks in ~1.5 s at 120 BPM (expected ≈ 2880).
- `flutter analyze`: no issues. `flutter test`: 88 passed (history/merging, project edits and JSON, engine sync fast path vs full sync, meter ballistics, transport → engine forwarding, Channel Rack widget tests: toggle, paint stroke + Ctrl+Z, right-drag erase, audition, mute/solo, step graph, load file, licences, updated goldens).
- `flutter build windows --release`: succeeded; release exe starts, loads `mm6_engine.dll` and opens the WASAPI session (`AudioSes.dll`).

### Next: stage 2
Piano roll (draw/erase/select/move/resize, velocity lane, snap/quantize, scale & chord stamps, ghost notes, strum/arpeggiate/humanize, zoom), own synthesizers (subtractive 3-osc with unison, FM, drum machine), SF2 player, MIDI input (midir), computer keyboard as a piano.

---

## Stage 0 — 2026-12-14

### Built
- **Toolchain:** Rust 1.100.1 (stable, MSVC) installed with the user's permission; `flutter_rust_bridge_codegen` 2.12.0.
- **Project:** `music_maker_6`, id `com.sixarshid.musicmaker6` on Android/iOS/macOS/Linux (Windows has no bundle id). Window title "Music Maker 6", 1440×900, own icon.
- **Rust crate** `native/mm6_engine` wired through flutter_rust_bridge v2 + cargokit (built inside `flutter build windows`). Stage 0 API: `engine_info()` (name, version, PPQ = 960). The app loads the native library at start-up and shows the result in About and the hint bar; if loading fails the UI still runs and says "Not loaded".
- **Design tokens** (`lib/core/theme/mm6_colors.dart`) as a `ThemeExtension`, dark and a separately designed light theme; type scale 11/12/13/15/20/28 (`mm6_type.dart`); 4 px grid, 3/6 px radii, 120–180 ms motion, no springs; Material ripple/elevation/AppBar disabled in `theme.dart`.
- **Fonts bundled** (no runtime download), each with its OFL licence registered on the licences page: Estedad 8.5, IBM Plex Sans Condensed 2.3.1, IBM Plex Mono 2.5.0.
- **Localisation:** English + Persian ARB files, live switching, persisted. Persian digits throughout the Persian UI, with a setting to keep Latin digits in time displays.
- **Components:** button (momentary/latching/accent/record), segmented control, knob (vertical drag, Shift fine, double-click default, wheel, arrow keys, screen-reader slider), fader, segmented LED meter with RMS/peak/peak-hold, seven-segment readout, logo, editorial panel header ("01 — CHANNEL RACK"), dialog frame, link, key cap, background grain, `LtrEditor` (RTL rule), 65 own SVG icons (1.5 px stroke, 20 px grid; generated by `tool/gen_icons.py`).
- **Shell:** transport bar (pattern/song, play/stop/record, time readout switchable bar:beat:tick ↔ min:sec, tempo readout with drag/Shift/wheel/double-click, Tap Tempo, time signature, metronome/count-in/loop toggles, CPU/memory, theme quick toggle, settings); menus; workspace with resizable splits, Playlist/Piano Roll tabs, maximize, floating panels, close; F5–F9 panel toggles; hint bar that explains whatever is under the pointer; UI scale 80–150 % (Ctrl +/−/0).
- **Settings** (language, theme dark/light/system, scale, display digits) and **About** (logo, version via package_info_plus, 6arshid, mailto link, website link, engine version, open-source licences, VoiceStudio credit without affiliation claim) in both languages.
- **Design Board** (debug builds: View → Design board) + golden renders in `docs/design/` (board and shell × dark/light × en/fa).

### How to try
- `flutter run -d windows`, or run `build\windows\x64\runner\Release\music_maker_6.exe`.
- Options → Settings (Ctrl+,): switch language/theme/scale and restart — choices persist.
- Hover any transport control: the hint bar explains it. F5–F9 toggle panels; panel headers can float/maximize/close.
- Help → About: links and the engine version coming from Rust.

### Not functional yet (by design of the roadmap — nothing here is claimed done)
- **Transport does not play sound** until stage 1: play/stop/record, metronome, loop and count-in only change UI state; CPU shows "—" until the engine reports DSP load.
- Editor panels (Channel Rack, Piano Roll, Playlist, Mixer, Browser) show "This editor is built in stage N" — no fake content.
- Settings sections Audio and VoiceStudio only state the stage in which they arrive.

### Deviations from the spec (and why)
1. **Contrast fixes (spec: all text WCAG AA).** Spec values that fail were adjusted, keeping hue; spec values are kept for fills:
   - Dark `text3` `#6E675F` (2.6–3.4:1) → `#8F8880` (≥ 4.59:1 on bg/surface1/surface2). Rule: `text3` is never used on `surface3`; text there uses `text2`.
   - Light theme had only two text colours; added `text3` `#68635C`.
   - Light accent `#E2531A` as text is 2.6–3.5:1 → coloured text uses `accentText` `#9B3F1A`; `#E2531A` stays for fills.
   - Record red as text: `recordText` dark `#EC6A6C`, light `#A72F30`.
   - Labels on accent fills: `onAccent` (`#131211` dark, `#141312` light; `#1C1B19` on `#E2531A` was 4.496:1).
   All pairs are checked by `test/core/contrast_test.dart`.
2. **Persian digits on the seven-segment displays.** Seven segments cannot form Persian numerals, so in Persian mode the readouts draw each digit (۰–۹) as segment-weight bars following its real shape; Latin digits use the classic seven-segment layout with unlit ghost segments.
3. **Readout windows stay dark in the light theme** (like a lit display set into a pale console).
4. **Detachable panels:** panels float inside the main window for now. True separate OS windows need Flutter's desktop multi-window API, which is not production-ready; revisit in stage 8.
5. **Icons:** 65 instead of ~40 (more panels/tools need them).
6. **Licences page:** fonts are registered manually; Rust crate licences were added in stage 1.
7. **Tests run serially** (`dart_test.yaml`): with parallel test isolates on this Windows machine, a test file intermittently failed to load and the run hung; root cause not identified. Serial runs are stable (52 tests, ~10 s).

### Verification (stage 0 gate)
- `flutter analyze`: no issues.
- `flutter test`: 52 passed (contrast, digits, settings persistence, transport/tap tempo, workspace, shell incl. RTL rule and live language switch, 15 goldens).
- `cargo test` (native/mm6_engine): 1 passed.
- `flutter build windows --release`: succeeded (Rust engine compiled by cargokit; `mm6_engine.dll` shipped next to the exe).
- Smoke run of the release exe: window "Music Maker 6" opens and `mm6_engine.dll` is loaded into the process.

### Next: stage 1
cpal/WASAPI output with lock-free command/telemetry queues, transport with sample-accurate scheduling (PPQ 960), metronome, sampler, synthesized default drum kit, Channel Rack + step sequencer; Rust DSP tests; collected Rust licences.
