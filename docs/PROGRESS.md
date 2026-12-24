# Edner records 6 — progress log

Spec: `docs/SPEC.md` · Architecture & stage plan: `docs/ARCHITECTURE.md`

| Stage | Status |
|---|---|
| 0 — Setup, design system, shell | done (design approved) |
| 1 — Engine core, Channel Rack, step sequencer | done |
| 2 — Piano roll, synths, MIDI | done |
| 3 — Playlist, song mode, audio clips | done |
| 4 — Mixer, effects, routing, sidechain | done |
| 5 — Automation, audio recording | done |
| 6 — Project files, undo/redo, browser, export | done |
| 7 — VoiceStudio narration | done |
| 8 — Polish, installer | **done** |
| 9 — Optional: plug-ins, projects of other programs, mobile layouts | part 1 (CLAP) and part 2 (VST, installing, other programs' projects) **done** |
| AI — assistant, MCP server, online voices (asked for by the user) | **done** |
| More project formats and the tour (asked for by the user) | **done** |
| Devices and sync, and the app on Android (asked for by the user) | **done** |
| Store listing material for Microsoft Store and Google Play (asked for by the user) | **done** |
| MSIX package for the Microsoft Store (asked for by the user) | **done** |
| Signed app bundle for Google Play (asked for by the user) | **done** |
| The app in a web browser (asked for by the user) | **done** |
| Studio features list: generate, mix, master, analyse, offline assistant, amp models (asked for by the user) | **done** (models that need training or large downloads: next stage) |
| New name: Edner records 6, for the Microsoft Store (asked for by the user) | **done** |

---

## Version 1.0.3 (code 4) — 2026-12-24

Asked for by the user: Google Play had already used version code 3. `pubspec.yaml` 1.0.2+3 → 1.0.3+4; nothing else changed.
- `flutter build appbundle --release`: `build\store\EdnerRecords6-1.0.3-code4.aab` (91 MB), versionName 1.0.3, versionCode 4, signed with the upload key; `jarsigner -verify`: jar verified. Tests were not run again and no MSIX was made for this version.

## Version 1.0.2 (code 3) — 2026-12-22

Asked for by the user: a new version with an MSIX and an app bundle. `pubspec.yaml` 1.0.1+2 → 1.0.2+3; nothing else changed.
- `tool/build_msix.ps1`: `build\msix\EdnerRecords6-1.0.2.0-x64.msix` (21.8 MB), identity `6arshid.MusicMaker6`, version 1.0.2.0, signed with `CN=44315FA5-…`. SHA-256 `96cb561222501ec0547fd146ef61e6a3b091ae46dc294e7e4b67c699d5702d70`.
- `flutter build appbundle --release`: `build\app\outputs\bundle\release\app-release.aab` (91 MB), versionName 1.0.2, versionCode 3; `jarsigner -verify`: jar verified.

## New name: Edner records 6 — 2026-12-22

Asked for by the user: the Microsoft Store turned the product (9N06KB39FKXR) down under its earlier name, "Music Maker 6" (policy 10.1.1.1: the name holds another program's title; 10.1.3: "music maker" is another publisher's product title). The app is now **Edner records 6** everywhere; Dart package and program `edner_records_6`; repository `edner-records-6`. Version 1.0.1+2 (MSIX 1.0.1.0).

### Changed
- Every name the user sees: window title, About, start page, tour, menus, file-type name, both languages, Windows resources (`Runner.rc`), MSIX display name, installer, Android label, iOS, macOS (product name, Xcode project, scheme), Linux, web (title, manifest), Rust engine (MIDI port, the host name plug-ins see), the MCP server name (`edner-records-6`), the HTTP user agent (`EdnerRecords6`), build outputs (`EdnerRecords6-<version>-…`), README, docs, store texts.
- **The logo**: the earlier one had the old name painted on its plate. `tool/make_logo.py` emptied the plate (kept as `tool/branding/logo_plate.png`) and sets "Edner records" on it in IBM Plex Serif (OFL, `store/fonts`); the numeral stays. Every icon, MSIX picture and store picture was made again from it.
- **Store texts**: `store/listing_en.md` and `store/listing_fa.md` (name, short and full descriptions, 20 features, 7 search terms), and `store/store_listing.html`; no other product is named, the search terms are beat, sequencer, piano roll, mixer, synth, drums, audio editor (and their Persian ones).

### Users' files carried over (`features/project/former_name.dart`)
The folders were named after the app: `%APPDATA%`, `%LOCALAPPDATA%` and `Music\…` on Windows (and the same on macOS, Linux, Android and the web), and the settings file of Windows lies under `%APPDATA%\6arshid\<ProductName>`. At the first start under the new name, before anything is read, every old folder whose new place does not exist is copied (through a `.partial` folder, so an interrupted copy is made again). Then the paths the app keeps are pointed at the copies: settings (recent projects and other paths), setlists, and the folders of each project's history. The old folders are not changed or deleted. Tests: `test/features/former_name_test.dart`.

### Kept as they were (and why)
- MSIX identity `6arshid.MusicMaker6`, publisher, application id `MusicMaker6`: they must match Partner Center; the id keeps pinned tiles working.
- Android `applicationId`/namespace `com.sixarshid.musicmaker6` (Google Play updates) and the JNI name that follows it; the iOS/macOS bundle id and the Linux application id, the same.
- File formats `music-maker-6`, `-autosave`, `-version`, `-setlist` and the sync handshake `app: music-maker-6`: older files and devices must still be understood.
- Installer: `AppId` (a GUID), the mutex `MusicMaker6.Running` (an installed older version holds it) and the ProgId `MusicMaker6.Project`. The installer now removes the old `music_maker_6.exe` and its shortcuts; an update stays in the folder it was installed in.
- The signing files `MusicMaker6.pfx`/`.cer` in `%USERPROFILE%\.mm6-signing`: they already exist there.
- "Special thanks to Edner Magby" in About: a person's name, not the app's.

### Verification
- `flutter analyze`: no issues. `flutter test`: 1064 passed, 3 skipped; the 45 golden images differed only by the name and the logo (about 80 px for the logo in the top bar, 1 % for About) and were made again after looking at them; then all 47 golden tests pass. `former_name_test.dart`: 12 passed. `cargo test`: 345 passed.
- `flutter build windows --release`: `edner_records_6.exe`. `tool/build_msix.ps1`: `build\msix\EdnerRecords6-1.0.1.0-x64.msix`, signed; its manifest has identity `6arshid.MusicMaker6`, version 1.0.1.0 and display name "Edner records 6".
- `flutter build appbundle --release`: `build\app\outputs\bundle\release\app-release.aab` (91 MB), signed with the upload key; label "Edner records 6", id `com.sixarshid.musicmaker6`, version 1.0.1 (code 2). (A stale `GeneratedPluginRegistrant.java` listed the test-only plugin `integration_test`; deleted, the build made it again.)
- The release program ran on a desktop of its own with a home folder of its own holding the folders of "Music Maker 6" (settings in Persian, a recent project, a log): the window was titled "بی‌نام — Edner records 6"; the settings, log and project were in the new folders, the recent project pointed at the copy, the old folders were unchanged, and the user's own folders were not touched. About and the start page: golden images (`about_*`, `phone_*`).
- Store screenshots made again (`tool/store/store_shots_test.dart`).
- Not tried here: macOS, iOS and Linux builds (no such computer).

## Studio features list — 2026-12-20

Asked for by the user: a list of 15 feature areas, checked first (exists / partial / missing), then the missing and partial ones added. Everything must stay offline, in both languages and both themes, without changing the look. The user chose **features without downloaded models first**; heavy models (Demucs, MusicGen, RVC, Basic Pitch) are a separate stage that waits for the user's yes.

### Built
- **Song lanes** (`model/song_lanes.dart`, `playlist/song_lanes_view.dart`): a chord track, a lyrics track and timeline comments above the playlist (Lanes button); chords also come from audio (below).
- **Sections** (`model/sections.dart`): the stretches between markers are sections, which can be moved, copied or deleted as a whole (clips, automation, chords, lyrics).
- **Unlimited undo**: the 500-step limit is gone (`History(limit: 0)`).
- **Version history** (`project/versions.dart`, `version_history_dialog.dart`): a version at every save and every few minutes; listen to one, bring it back (one undo step, later versions stay), or save it as a new project. File › History….
- **Setlists** (`features/setlist/`): songs in order with notes, exported all at once (mix, stems, MIDI per song). File › Setlists….
- **DAWproject export** (`services/export/dawproject_writer.dart`): tracks, clips, notes, audio, tempo, markers.
- **Take lanes and comping** (`model/comping.dart`, `playlist/comp_dialog.dart`): each recording pass over a track is a take; drag across a lane to use that take there.
- **Several MIDI channels at once**: every selected rack channel plays and records what the keyboard plays.
- **319 factory presets** (`model/preset_library.dart`): 177 for Trio and 142 for Orbit in 12 families, built from the factory patches with modifiers (Dark, Bright, Wide…); variations that change nothing are left out. The add menu and the editor's preset menu show them by family.
- **Part generator** (`model/part_maker.dart`, `music_theory.dart`, `part_place.dart`, `generate/`): drums, bass, chords, melody and pad in 58 styles; the key comes from the chord track or the notes, chords from the chord track or a progression; a prompt in English or Persian; Match picks a style for the tempo and what the song has; a range (loop, a section, the song, 4/8/16 bars); a new track or replacing a section of one (another take = another seed); notes, or audio rendered by the engine. Tools › Generate….
- **Sample maker** (`model/sample_maker.dart`): a one-shot or a loop from a description, in the song's key and tempo, made by the built-in synths and drums; saved as WAV and MIDI under Documents/Edner records 6/Generated and added to the song.
- **Auto-mix** (`model/automix.dart`, `mixing/`): 20 styles; each source gets its own insert with EQ and compression, reverb and delay buses, panning and width; levels come from a measured render (BS.1770 loudness, `services/loudness.dart`). One undo step.
- **Mastering** (`model/mastering.dart`): 6 styles and 5 targets (streaming −14, loud −10, club −8, podcast −16, dynamic −18 LUFS); a chain on the master driven until the measured mix is on target (true peak checked). Tools › Mix and master….
- **Audio analysis in the engine** (`native/.../mir/`, `api/analysis.rs`): tempo, key (with a second guess), chords, loudness, true peak and clipping of an audio clip; repairing clipped stretches into a new file; audio to MIDI (melody, chords or drums); stems without a model (vocals, drums, bass, other; kick, snare, hi-hat) by signal processing. In the playlist: right-click an audio clip › Audio tools…, or Tools › Audio tools for the selected clip.
- **Kiln, an amp modeler** (effect kind 18; `fx/kiln/`, `api/fx_models.rs`, `mixer/kiln_editor.dart`): plays `.nam` files (WaveNet, LSTM, linear) at any engine rate (resampled when needed), or a built-in amp without a file. The model file is kept in the project file like samples (`media.dart`), loaded again when a project opens, and swapped with a 20 ms crossfade, without allocating in the audio thread (tested with a counting allocator). **Tone** sets the amp and an EQ after it from words in English or Persian (`model/amp_tone.dart`); **Match a reference** compares the band levels of a recording and of the track (`band_levels` in the engine) and moves that EQ toward it.
- **Offline assistant** (`assistant/offline_assistant.dart`, `studio_tools.dart`, `app_help.dart`): two new choices besides the cloud services.
  - *Built-in*: no model and no network, always there. It understands short requests in English and Persian, runs the same tools a model would, tells what came out, offers the next step (drums → bass → chords → melody → pad → mix → master → export) and runs it only after a yes; it answers "how does … work?" from 20 help topics.
  - *Local model*: any OpenAI-compatible server on the computer (Ollama, llama.cpp, LM Studio); its address is set in Settings › AI. The app installs and downloads nothing.
  - New tools for every model: generate_part, make_sample, auto_mix, master_song, analyze_audio, audio_to_midi, separate_stems, app_help.
- Tests: part generator, presets, automix/mastering, loudness, sections, comping, versions, setlist, DAWproject, audio tools, the generate dialog, the built-in assistant (10), amp tone and its edit, amp models in project files and in the engine sync, the Kiln window; 52 new engine tests (analysis, Kiln, band levels).

### How to try
- Tools › Generate…: write "a busy funk bass, 8 bars" or press Match, then Generate; Another take for a different one.
- Tools › Mix and master…: pick a style, Auto-mix; then a target and Master.
- Import a song, right-click its clip › Audio tools…: tempo, key and chords appear; Write chords, Audio to MIDI, Separate.
- Mixer: put Kiln in a slot, Load model… (a `.nam` file), or type "tight metal" in Tone.
- Open the assistant (F12) without any key: it is the built-in one. Try "درام و بیس بساز، بعد میکس لوفای کن", then answer "بله" to what it offers.

### Deviations (and why)
1. **No downloaded models in this stage** (the user's choice). Stems are separated by signal processing, so there are no guitar or piano stems and no Hi-Fi mode, and vocals and "other" are rough; text-to-music and stem generation are pattern-based (notes in 58 styles, played by our synths), not a neural audio model. A model stage (Demucs, MusicGen, Basic Pitch) with consented downloads and a model manager comes next, after the user agrees.
2. **Voice conversion (RVC) is not built**: it needs a PyTorch model and training on the user's voice, which belongs to the model stage. VoiceStudio has no voice-to-voice conversion to call.
3. **No `.als` (Ableton) export**: its format is undocumented, and a file that Live rejects could not be checked without Live. DAWproject export covers Cubase, Studio One and Bitwig.
4. **AU plug-ins on macOS are not added**, and the macOS build could not be tried on this Windows computer; nothing new is Windows-only (the engine code is portable Rust, the Dart code uses no Windows API).
5. **Online collaboration**: only proposed, as asked (a sync server for the project files already exists under Devices & sync).
6. Kiln's mono amp: L+R are summed; its latency from rate conversion (40–130 samples) is not yet reported to delay compensation.
7. The top bar hides its optional parts 40 px earlier, to make room for the Tools menu.

### Verification
- `flutter analyze`: no issues. `flutter test`: 1100 passed, 1 failed: `mcp_server_test` "what takes long is kept alive and answered in a stream" (or the progress test after it, by turns). It fails the same way on the last commit (checked in a separate worktree) and passes alone; the two MCP tests disturb each other on this computer, so this work did not cause it, and it is left for later.
- `cargo test`: 344 passed; `cargo clippy --all-targets`: clean. Kiln runs a standard WaveNet 3.4–7× faster than real time on one core; its audio thread allocates nothing (counting allocator, 400 blocks with four model swaps).
- `flutter build windows --release`: succeeded; the three tests that load the real engine pass with it.
- Golden images: looked at before they were replaced. The top bar has the Tools menu; the assistant shows the built-in assistant; AI settings have the local model and built-in rows; the playlist toolbar has Lanes. Nothing else moved.
- Not tried: the macOS build (no Mac here), a real `.nam` file played by ear in the running app (the engine tests use generated models checked against slow reference code), and a local Ollama server (the client is the DeepSeek one, tested against a fake server).

---

## The app in a web browser — 2026-12-19

Asked for by the user: a web build to upload to a site, so that people use the app by its address. The user chose the full studio in the browser (not a download page), with the tools that needs (nightly Rust, the wasm32 target, wasm-pack).

### Built
- **`tool\build_web.ps1`** builds the Rust engine to WebAssembly with threads (nightly, atomics, shared memory; wasm-pack into `web\pkg`), then `flutter build web`, and zips `build\web` into `build\EdnerRecords6-<version>-web.zip`, with the server settings for Apache (`.htaccess`), Netlify/Cloudflare (`_headers`) and IIS (`web.config`). `tool\serve_web.py` serves it on this computer the same way. How to host it, and what differs: **`docs/WEB.md`**.
- **Engine** (`native/mm6_engine`): `threads.rs` (threads are web workers; the page's thread never blocks on a lock; time and waiting that work in a browser), `web.rs` (workers on the same memory, the sound ring), `vfs.rs` (files in memory in a browser, the disk elsewhere), `device::browser` (renders 128 frames at a time ahead of an AudioWorklet), `api/web.rs`, `midi_feed`. Natively nothing changed in behaviour.
- **Sound**: `web/mm6_audio.js` plays the ring; it starts at the first click or key (browsers keep a new page silent until then).
- **Files** (`lib/core/fs.dart`): every file the app touches goes through `package:file`: the disk elsewhere, memory in a page, kept in IndexedDB every 2 s and when the page is hidden (`disk_mirror.dart`, `web_disk.dart`). Opening a file uploads it into `Uploads`; saving asks for a name, like on a phone; **File › Download project** saves and downloads the `.mm6` (sounds inside); exports and MIDI files are downloaded when done; the browser panel's **+** uploads sounds; "Show in folder" becomes Download.
- **ZIP files** (projects, packed songs, DAWproject) are read and written through `fs` in a page (`services/zip_streams.dart`): `archive_io`'s file streams use `dart:io`, which a page does not have. Ableton and LMMS projects are unpacked with `archive`'s decoders everywhere (`dart:io`'s gzip is not in a page either).
- **Sound without gaps**: the render thread is woken by the worklet after every quantum instead of sleeping (a browser on Windows may let a 1 ms sleep last 15.6 ms), 1024 frames ahead (23 ms). The worklet counts every gap in the ring: none while playing; in two runs of start, play, export, Download project and MIDI export, 0 and 16 gaps of 3 ms, all while an export or a download was being made. A larger buffer in Settings › Audio (2048) had none in any run. Tests in a headless browser need Windows' power throttling off for its processes (a window-less process is put on slow cores, which made gaps no visible tab has).
- **CPU readout**: in a page it shows the average load of the engine, not each block's peak: the browser pauses its worker now and then, which made the figure jump to several hundred per cent while the sound went on without gaps.
- **MIDI keyboards** through Web MIDI (`lib/engine/web_midi_web.dart`), chosen in Settings › Audio as on Windows.
- **Autosave** in a page tells open tabs from closed ones by Web Locks (`session_lock_web.dart`).
- **The page** (`web/index.html`): our own loading screen in both languages; a message instead of a broken app when the browser lacks something; `web/mm6_isolation.js` adds the two headers where the server cannot (GitHub Pages).
- Tests: `test/core/disk_mirror_test.dart` (what is stored, changed, deleted and restored), `threads` and `vfs` tests in the engine.

### Verification
- `flutter analyze`: no issues. `flutter test`: 1032 passed (the three that load the real engine after `flutter build windows`). `cargo test`: 292 passed; `cargo clippy --all-targets`: clean. The wasm build compiles with nightly.
- `flutter build windows --release`: succeeded. `tool\build_web.ps1`: `build\EdnerRecords6-1.0.0-web.zip` (16.9 MB, 61 files).
- In a headless Chrome (own profile, muted, served by `tool\serve_web.py`): the page is cross-origin isolated; the engine starts (`ENGINE 0.1.0 · 44.1 kHz`); clicking steps and Play plays the pattern (meters move, the ring's play counter goes on at 44,100 frames a second, CPU 2 %); File › Save asks for a name and the project is in IndexedDB; after reloading the page it is still under Projects; export, Download project and Export MIDI each hand the browser a file, checked by their first bytes (WAV `RIFF`, 488 KB; `.mm6` `PK`; MIDI `MThd`). The File menu has Download project and no Sync or Exit.
- Not tried: Safari and Firefox, a real MIDI keyboard through Web MIDI, uploading sounds through the browser panel (the browser's file picker cannot be driven headless), and hosting on a public server.

### How to try
`powershell -ExecutionPolicy Bypass -File tool\build_web.ps1`, then `python tool\serve_web.py` and open <http://localhost:8606>. To put it online, upload what is inside the zip; the server must send the two headers in `docs/WEB.md` (the zip does it for Apache, Netlify, Cloudflare and IIS).

### Deviations (and why)
1. **Not in the web version**: VST/CLAP plug-ins, recording from an input, the computer's folders, devices & sync, the MCP server, VoiceStudio narration, the AI assistant and MP3 export. A web page may not load native code, open sockets, start programs or read folders; the assistant and the voice services talk HTTP through `dart:io`, which could be moved to `fetch` later (the services would also have to allow requests from a browser).
2. **Files live in the browser** of each visitor, for that site. Clearing the site's data removes them; the app says to download what is to be kept.
3. **wasm-bindgen 0.2.92 → 0.2.130** (and js-sys, web-sys, wasm-bindgen-futures) in `Cargo.lock`: flutter_rust_bridge's web loader starts the module the way only newer versions accept. MIT/Apache-2.0 like before.
4. Engine threads that end in a browser keep their stack (wasm-bindgen cannot free it): a few short threads per session, so it stays small.

---

## Signed app bundle for Google Play — 2026-12-18

- `android/app/build.gradle.kts` signs release builds with the upload key when its properties are found (`MM6_ANDROID_KEY_PROPERTIES`, `android/key.properties`, or `%USERPROFILE%\.mm6-signing\android-key.properties`), else with the debug key as before.
- An upload key was made for the owner (RSA 4096, PKCS12, alias `upload`, valid 30 years) in `%USERPROFILE%\.mm6-signing`, outside the repository. Certificate SHA-256 `62:98:A9:EE:8A:0A:4F:12:C5:47:F6:F5:30:A2:35:F1:1A:64:22:3B:E2:AF:FA:BE:CC:3D:5C:C0:E1:65:AA:15`.
- `flutter build appbundle --release`: `build\app\outputs\bundle\release\app-release.aab` (87.5 MB; arm64-v8a, armeabi-v7a and x86_64, each with the engine), version 1.0.0 (code 1), `jarsigner -verify` passes. Play delivers only the part each phone needs.

**Not tried**: the bundle on a device (the release APK of the same code ran on the emulator before).

---

## MSIX package for the Microsoft Store — 2026-12-18

- `tool/build_msix.ps1` builds `build\msix\EdnerRecords6-<version>.0-x64.msix`: release build, the Visual C++ runtime beside it, `windows/msix/AppxManifest.xml` (identity from Partner Center: `6arshid.MusicMaker6`, publisher `CN=44315FA5-4878-44FB-9167-723357EE983C`, display publisher `6arshid`), one `resources.pri` made by MakePri, MakeAppx, SignTool. Full trust desktop app; capabilities internetClient, privateNetworkClientServer (sync, MCP), microphone, runFullTrust; `.mm6` opens with the app. Windows 10 1809 and newer, x64.
- `tool/make_msix_assets.py` makes the 74 pictures in `windows/msix/Assets` (Start menu, taskbar with unplated sizes, tiles, file icon).
- **Signing**: the Store signs again with its own certificate. For a test install the script signs with a self-signed certificate for the same publisher, kept outside the repository in `%USERPROFILE%\.mm6-signing` (pfx, cer, password); `-Pfx`/`-PasswordFile` or `MM6_SIGN_PFX`/`MM6_SIGN_PASSWORD` name another. `*.pfx` and `*.p12` are ignored by git.
- Listing: the Microsoft Store category is Multimedia design › Music production (Music is for listening apps).

**Not tried**: installing the package. That needs the test certificate trusted in Local Machine › Trusted People (administrator), or Partner Center's own signing. The Windows App Certification Kit was not run.

---

## Store listing material — 2026-12-18

Asked for by the user: screenshots of Windows and Android, store texts, icons and a privacy policy, in English and Persian, in one folder.

- **`store/`**: `store_listing.html` (every field of Play Console and Partner Center in both languages, with live character counts against each limit and copy buttons; Data safety, content rating and permission answers; a checklist), `privacy_policy.html` (English and Persian, written from what the code does), `screenshots/`, `icons/`, and the fonts the two pages use (OFL, with their licences).
- **Screenshots** are drawn by the app itself, like the goldens: `tool/store/store_shots_test.dart`, outside the test suite (`flutter test --update-goldens tool/store/store_shots_test.dart`). Windows 1920 × 1080 (sample song, piano roll, Trio and automation, effects, assistant, narration, devices), Android 1080 × 1920 upright and 1920 × 1080 for the studio on its side. English in the dark theme, Persian in the light one. Fake services as in the goldens; no real voices or devices.
- **Icons and art**: `tool/store/make_store_art.py` (Pillow with raqm) makes the Microsoft Store logos 300/150/71, box art 1080 × 1080, poster art 720 × 1080, the Play icon 512 × 512 and the Play feature graphic 1024 × 500 (English and Persian).

**Deviations:** the request asked for a focus on "fal va talebini" (fortune telling), which this app does not do; the texts focus on making music instead. The store texts name no other DAW: other programs' projects are listed by file extension. Memory and display requirements in the listing are suggestions, not measured.

---

## New logo everywhere — 2026-12-18

The owner supplied a new logo picture (vinyl record, note, headphones, "Edner records 6"). It replaces the drawn knob-"6" mark everywhere.

- Master: `assets/branding/logo_master.png`. `tool/make_icons.py` (needs Pillow) makes everything from it: the in-app mark `assets/branding/logo.png`, `icon_16…256.png` (installer), `windows/runner/resources/app_icon.ico`, the Android adaptive-icon foreground, the iOS icons (on the dark `#131211` plate, no alpha) and the macOS icons. It replaces `tool/make_ico.py`.
- `Logo6` now shows `logo.png` (top bar, About, tour, phone screen, design board). `Logo6Painter` and the icon goldens that drew it are gone.
- Android: the monochrome (themed) layer was removed — a silhouette of this picture is only a blob, so themed launchers show the full-colour icon.
- Goldens under `docs/design/` re-rendered.

**Deviation (owner's choice):** the logo is a rendered, metallic picture with an orange glow, which the design rules otherwise forbid (no glow, our own flat SVG language). The owner asked for this exact logo everywhere; the rest of the UI keeps the rules. At 16–24 px the detailed picture is hard to read; a simplified small-size variant could be added later if wanted.

## Devices and sync, and the app on Android — 2026-12-17

Asked for by the user: keep every song and every other file the same on a phone and a computer, or on two computers, over the same Wi‑Fi or by a QR code.

### Built
- **File › Devices & sync…** (and the SYNC field in the status bar; `lib/features/sync/`): switch it on, give the device a name, add a device, choose what is kept the same. Off until it is switched on.
- **What is kept the same**: Projects, Exports, Recordings, Shared (any kind of file), Templates, and Narration (off at first). Both ways, folders inside them too. A file changed on both sides is kept twice, with the name of the device in one of them. A file deleted on one side stays on the other, unless that is wanted. What is replaced or deleted goes to "Older versions" for 30 days and can be put back. A new name does not send the file again. A file cut off in the middle goes on where it stopped, also after the app was closed or updated.
- **Adding a device**: the phone scans the code on the computer's screen (one time, it holds the address and the fingerprint of the computer), or two computers find each other on the network and both show the same six digits. A link `mm6://pair…` from outside the app asks first. Strangers can only ask while "Devices & sync" is open.
- **Safety** (`lib/services/sync/`): every device makes its own certificate, and the other one is recognised by its fingerprint. Everything goes over TLS, straight from one device to the other: no account, no server. The private key is kept with DPAPI on Windows, and in the app's own storage on a phone.
- **The project that is open** is not replaced under the hands of the user: a bar says a newer version came, and offers to load it.
- **A phone without the app** (also an iPhone): a page in its browser to listen to songs, save them and send files to the computer. Its address holds a secret and is shown as a QR code. It is not encrypted, and the panel says so.
- **Edner records 6 on Android** (Android 10 and newer): on a phone it opens on its own page with three tabs, Songs (play, search, share, open in the studio), Devices and Options. The studio opens on its side, with one panel at a time and a rail of panel keys on the side. Our engine plays through AAudio, and stops when the app goes to the background. A tablet gets the window of the computer.
- **Fixed on the way**: a project saved over by renaming (as our own save does) was not noticed; two dialogs could fight over the same provider and leave an empty answer, so the second version of a song never came; the camera was started twice when Android asked whether it may be used, and then never read a code; dialogs were hidden by the keyboard of a phone on its side.

### How to try
1. On the computer: File › Devices & sync…, switch it on. A QR code appears.
2. On the phone: install `build/app/outputs/flutter-apk/app-release.apk`, open it, Devices › switch on › Scan a code, point it at the computer.
3. Save a song on either side: after a few seconds it is on the other one. Or drop any file into `Music\Edner records 6\Shared`.
4. Two computers: switch it on on both; each finds the other under "Nearby". Compare the six digits and say yes on both.

### Deviations from the spec, and limits
1. **None of this is in the spec**, which plans layouts for phones as an optional part of stage 9.
2. **Only while the app is open on both devices.** Android does not let an app listen on the network in the background without a lasting notification; that was not wanted.
3. **No cloud and no internet**: both devices must reach each other on the same network (or a phone hotspot). Networks that keep devices apart (guest Wi‑Fi, some office networks) do not work; adding by address is there for networks without broadcast.
4. **On a phone**: no recording and no plug-ins (CLAP and VST are desktop formats). MIDI devices on a phone were not tried. The studio is the computer's, made to fit a screen of 932 × 480; that is small, but complete.
5. **iOS**: the code is ready for it (camera and network texts, the `mm6` scheme), but it was not built or tried; that needs a Mac.
6. **The browser page is not encrypted**: a browser would not trust our own certificate. It is off until it is switched on, and its address holds a secret.
7. **Windows asks once** whether the app may use the network, the first time sync is switched on. That is Windows' own question.
8. **Tested on an emulator, not on two real devices**: the phone part ran on the Android 16 emulator, reaching the computer over `10.0.2.2`. The camera read the code from a picture in the emulator's virtual room. Real Wi‑Fi between two separate devices, and a real camera, were not tried here.
9. **arm64**: the app was built for x86_64 (the emulator) and for arm64 (real phones); only the first was run.
10. **Installed for the build**: the Rust targets for Android (`rustup target add`, about 420 MB for three of them). The Android SDK and NDK were there already.

### Verification
- `flutter analyze`: no issues. `cargo test`: 286 passed, 2 ignored. `flutter build windows --release`: succeeded. `flutter build apk --release`: succeeded for x86_64 and for arm64 (41 MB).
- `flutter test`, one full run of 1035 tests: all passed but the four pictures of the design board, which show the five new icons. They were looked at and updated, and passed afterwards. New tests: two and three devices with real files and real TLS on this computer, the planner, the store, the beacon, the browser page, the view of the devices, the pages of the phone, and the dialog above the keyboard.
- **Phone and computer, for real** (release build on the Android 16 emulator, a desk on this computer reached at `10.0.2.2`): the camera read the code from a picture in the emulator's virtual room and the devices were paired; a project, a WAV with a Persian name and a file of 80 MB arrived; the 80 MB file went on where it stopped after the app was closed by force and after it was updated; the song and the WAV played on the phone while the big file was still coming; a beat made in the studio of the phone and saved there was on the computer a few seconds later; the unsaved beat was offered back after the app had been killed; the app closes its audio output in the background and opens it again in front.
- **Real Windows app** (release build, on a desktop of its own, with separate user folders): starts, opens no network port while sync is off, writes no error, and closes normally.

### Next
Trying it between two real devices on a real Wi‑Fi, then the layout for tablets.

---

## More project formats, and the tour — 2026-12-17

Asked for by the user: read `.flp`, `.zip`, `.fst`, `.fsc`, `.flm`, Ableton Live, GarageBand and Cubase too, and a first tour that teaches which formats are supported, with "Skip tour" and "Don't show again".

### Built
- **FL Studio Mobile songs** (`.flm`), **DAWproject** (`.dawproject`, which Cubase, Studio One and Bitwig Studio export) and **a project with its sounds in a ZIP file** open as new projects, like the formats that were there before.
- **FL Studio presets** (`.fst`) become channels or effects in the open project, in one undo step. **FL Studio scores** (`.fsc`) come in like MIDI files.
- **Cubase, GarageBand, Logic Pro, Pro Tools, Studio One**: choosing or dropping one of their own files opens a page that says, for that program, what to export and how to bring it here.
- **The tour** (`lib/features/help/tour.dart`): ten steps, eleven with narration on. It lights up the real part of the window, opens the panel it talks about, and puts everything back at the end. One step is the table of formats. Skip tour, Don't show again, the arrow keys, Enter and Esc. It is in the Help menu, and so is the table.
- The quick guide no longer opens by itself. It has a new step about bringing projects.
- **Fixed on the way**: panel headers ran over their edge in narrow panels; the bar numbers of the piano roll were not in our Persian font.

### How to try
- Start the app: the tour opens. Or Help › Take the tour.
- Help › Supported file formats. Then File › Open with one of them, or drop it on the window.

### Deviations from the spec, and limits
1. **None of this is in the spec**, beyond a help for the first start.
2. **`.cpr`, `.band`, `.logicx`, `.ptx` and `.song` cannot be read.** They are closed formats without a description. The way over is an export.
3. **The tour comes back at every start** until "Don't show again" is ticked. Its last step ticks it by itself, unless the user has touched it. It stays away when a file is opened at the start or work of a crash is offered.
4. **FL Studio Mobile**: muted and solo tracks were not found in the format, so they all play. Its synths, samplers with presets and effects are replaced by our nearest ones, and the report says so.
5. **DAWproject**: settings of CLAP plug-ins are not taken over; those of VST plug-ins are.
6. **Never tried with a real file: `.dawproject` and `.fsc`.** None was at hand. The tests use files made from the description of the format. The menu path in the page for Cubase is taken from its documentation, not from the program.

### Verification
- `flutter analyze`: no issues. `cargo test`: 286 passed, 2 ignored. `flutter build windows --release`: succeeded.
- `flutter test`, one full run of 956 tests: all passed but five. Four were pictures that had to change (the new step of the guide; a ring that stayed on the "Back" button, fixed after they were taken). They were looked at and updated. The fifth, closing with unsaved changes, waited forever for an answer from the window because the computer was busy; the test now waits as long as it takes. All five passed afterwards.
- **Real files of FL Studio on this computer** (read only, not in the repository): all 11 `.flm` demo songs and about 600 `.fst` presets were read without an error.
- **Real app** (release build, separate user folders): the tour opens at the first start and can be walked through with the keys, "Don't show again" is remembered, and an `.flm` demo song opens when it is given on the command line.

### Next
The layout for tablets and phones.

---

## AI: the assistant, the MCP server and online voices — 2026-12-17

Asked for by the user: an MCP section that connects to ChatGPT, Claude, DeepSeek, Grok, Gemini and ElevenLabs, with a separate API key for each, and that makes narration as well as music.

### Built
- **Settings › AI · MCP**: a key for each of the six services, checked at once without cost, encrypted with DPAPI and never shown again. The model can be chosen for each service that chats.
- **AI Assistant** (panel 07, F12; `lib/features/assistant/`): say what you want to hear. The model works with 17 tools in the open project: tempo, channels with our own sounds, patterns, arrangement, markers, levels, reverb and echo, narration text, speaking it, ducking. Everything stays editable, and each step can be undone, except tempo and time signature, which were never part of the undo history. It can be stopped, tried again, and handed to another service in the middle.
- **MCP server** (`lib/services/mcp/`): the same tools for AI programs on this computer. Off until it is switched on. One button each copies the setup for Claude Code, Codex, Gemini CLI and others.
- **Online narration voices**: ElevenLabs, Gemini, ChatGPT and Grok, next to VoiceStudio (Settings › Narration › Speech service).
- **`make_audio`**: with an ElevenLabs key, the assistant or an MCP program can have a song (also with singing) or a sound effect made. It lands on the playlist, and its file in the recordings folder.

### How to try
1. Settings (Ctrl+,) › AI · MCP: paste a key, press Save, wait for "Works".
2. F12, then for example: "Make a calm lo-fi beat, 16 bars, and a short spoken intro".
3. For Claude Code: switch on the MCP server, press "Claude Code" and run the copied line in a terminal.

### Deviations from the spec, and limits
1. **None of this is in the spec.** It only asks that other narration services can be added later.
2. **"MCP" alone would not do what was asked.** The chat websites cannot reach a program on this computer, and an API key is not used by MCP. So there are two ways in: keys for the assistant inside the app, and the MCP server for programs outside.
3. **Claude and DeepSeek have no voices; ElevenLabs has no chat model.** The settings say so for each.
4. **ChatGPT speaks through the Realtime API**, because OpenAI ends the older speech route in January 2027. That is a conversation model, so the length of what it said is compared with the text.
5. **Persian**: promised by ElevenLabs (model v4) and Gemini, not by Grok. The panel says so.
6. **The ElevenLabs v4 model takes no speed**, so that knob is off for it. Its music needs a paid plan there.
7. **Claude**: when its safety check declines a request, the service may answer with another Claude model (`fallbacks`).
8. **Not a secret store for shared computers**: on systems other than Windows the keys are kept as plain text in the preferences.

### Verification
- `flutter analyze`: no issues. `flutter test`: all 921 tests passed. Ten goldens changed because of the new icon, shortcut, guide step and settings section; they were looked at and updated. `flutter build windows --release`: succeeded.
- New tests: every service against a server on this computer that speaks its protocol (streams, tools, errors, cancelling), the MCP server in the current protocol revision and two older ones, every tool, the conversation, the panel and the settings. They found three real mistakes, all fixed: Enter did not send the message, closing the settings without MCP threw an error, and the introduction promised undo for the tempo.
- **Real app** (release build, separate user folders, behind all other windows): the installed Claude Code connected with the copied command ("Connected"), the installed Codex read its setup, and a song of 16 bars was written over MCP.
- **Not tested: real answers of the paid services.** There was no key. Only the addresses and the error format of ElevenLabs were checked against the real service, with a key that is not one.
- Rust was not touched, so `cargo test` was not run again.

### Next
The layout for tablets and phones.

---

## Stage 9, part 2: VST plug-ins, installing them, projects of other programs — 2026-12-17

Asked for by the user: install plug-ins from inside the app, use the plug-ins of FL Studio, open projects of FL Studio, REAPER, Ableton Live and LMMS.

### Built
- **VST3 and VST2 plug-ins** next to CLAP (`native/mm6_engine/src/plugins/vst3/`, `vst2.rs`), with all that CLAP has: own window, automation, sidechain, delay compensation, settings in the project, export.
- **Installing**: Settings › Plug-ins › Install a plug-in, or drop the file on the window. Takes `.vst3` (file or folder), `.dll`, `.clap` and `.zip`. Each is examined by a process of its own before it is copied to the user's own plug-in folders. An `.exe` or `.msi` is started after a question. 32-bit plug-ins and files without a plug-in are explained.
- **Projects of other programs** (`lib/services/import/`): `.flp`, `.rpp`, `.als`, `.mmp`, `.mmpz`, through File › Open, by drop, or from the browser. They become new, unsaved projects; the original is only read. What comes along: tempo and its changes, notes, patterns, clips with fades, stretch and warp markers, sounds, mixer with folders, groups, sends and sidechains, plug-ins with their settings, automation, markers.
- **A report** after opening: plug-ins that are missing, what was replaced by what, what was left out. Then the sounds that were not found, with a search.

### How to try
- File › Open, and choose a project of one of the four programs. Or drop it on the window.
- Options › Settings › Plug-ins › Install a plug-in.

### Deviations from the spec, and limits
1. **VST2 is not in the spec.** FL Studio projects are full of VST2 plug-ins, so it was added. Steinberg no longer licenses its SDK, so the interface definitions are our own and nothing of the SDK is in the code.
2. **The instruments and effects that belong to another program cannot run outside it.** The nearest of ours take their place, with settings taken over where the file format is known (equalizer, reverb, delay, limiter, compressor and others of FL Studio; most of Live's). Such a song sounds different, and the report says so.
3. **Projects of the trial version of FL Studio are locked**, and are refused with an explanation. The lock is not worked around.
4. **Automation of VST3 and CLAP parameters** in FL Studio and REAPER projects is left out (those files number the parameters differently); that of VST2 is taken over. The report lists it.
5. **Tracks whose notes nobody played** (no instrument, or a device outside) are imported switched off.
6. **No "VST Compatible" logo** is shown, only the trademark note in About and the README. The logo would have to be downloaded under Steinberg's own terms.
7. **No plug-in of others was tried**: none is installed on this computer. The tests use plug-ins of our own in all three formats, as real files.

### Verification (stage 9, part 2 gate)
- `flutter analyze`: no issues. `flutter test`: 796 tests; in the full run all passed but two goldens of the settings dialog, which has a new row. They were looked at and updated, and passed afterwards. `cargo test`: 286 passed, 2 ignored. `cargo clippy --all-targets`: clean.
- **Integration test** (real app, engine and audio device, master muted): 5 passed. The new one installs a VST3 and a VST2 plug-in from a ZIP file, opens a REAPER project that uses both, exports it and checks that it sounds where its notes are.
- **Real projects of others**, about 50 files of the four programs from public test collections (not in the repository): all open except one that is empty. Those with clips were rendered with the engine. This showed two things that were then fixed: tracks nobody played made noise, and our substitutes were 6 dB too loud.
- The user's own FL Studio files (read only): the trial's autosaves are refused as locked, the others open.
- `flutter build windows --release`: succeeded. One build in between failed without a message that explains it; the same build passed three times afterwards. Smoke run with separate user folders: starts and closes cleanly.

### Next
The layout for tablets and phones.

---

## Stage 9, part 1: CLAP plug-ins — 2026-12-17

### Built
- **CLAP plug-ins** play as effects in the mixer's slots and as instruments in channels (`native/mm6_engine/src/plugins/`, `lib/features/plugins/`). They get notes and parameters on the exact frame, the song position, the tempo and the sidechain input.
- **Finding them:** Settings › Plug-ins, or the last entry of the effect and channel menus. Nothing is looked for until the user asks. Each file is examined by a process of its own, so a broken plug-in is only listed as unreadable. Unchanged files are not opened again.
- **Windows:** the plug-in's own window opens above the app. A window of ours shows every parameter, also for plug-ins without a window: with search, groups, typed values and choices.
- **Automation and MIDI learn** work for every parameter the plug-in allows, from our window and from its own.
- **Projects** keep the plug-ins' settings. A plug-in that is missing on another computer is marked red and keeps its settings. Autosave includes them, and the unsaved mark follows what is turned in a plug-in.
- **Export** plays copies of the plug-ins with their present settings. If one did not start, the report names it.
- **Delay compensation** for plug-ins and for our own Ember: paths that lag no longer drift apart, and an export starts on time. This was promised in stage 4.
- **Safety:** a plug-in during whose start the app went down is switched off at the next start and can be allowed again in the settings.

### Found and fixed along the way (from earlier stages)
- **Relay** (the delay) went to sleep between two echoes when nothing else played in its insert, and the later echoes were lost. It now stays awake until its echoes have died away.
- **Ember** shifted the sound by 23 samples against the other inserts, and smeared it when its slot mix was below 100 %.

### How to try
- Install a CLAP plug-in (many free ones exist), or use our test one: `cd native/mm6_engine && cargo test`, then copy `target/debug/examples/mm6_test_clap.dll` as `test.clap` into a folder of your own.
- Options › Settings › Plug-ins › Look for plug-ins (and "Add folder…" for a folder of your own).
- Mixer: click an empty slot › Plug-ins. Channel Rack: the add button › Plug-ins.
- Right-click a parameter for an automation clip or a MIDI controller.

### Deviations from the spec, and limits
1. **Plug-ins run inside the app.** One that crashes while playing takes the app down; autosave brings the work back. A process for each plug-in would add latency and a second window system, which is a project of its own.
2. **Windows only.** The window part exists for Windows; the rest builds elsewhere but is switched off.
3. **Turning a parameter inside a plug-in is not an undo step.** Its settings live in the plug-in. Adding, removing, moving and cloning plug-ins can be undone.
4. **Only the first stereo output** of a plug-in is heard. The loop range is not told to plug-ins, and neither are a note's own pan and slide.
5. **The playhead and automation are not shifted by the delay compensation.** With very slow plug-ins (look-ahead of 50 ms and more) they run ahead of the sound by that much.
6. **No known plug-in of others was tried yet:** none is installed on this computer, and nothing was installed without asking. The tests use small plug-ins of our own, also as a real file.

### Verification (stage 9, part 1 gate)
- `flutter analyze`: no issues. `flutter test`: 753 passed. `cargo test`: 267 passed, 2 ignored (real device; a helper process of the scan test). `cargo clippy --all-targets`: clean.
- **Integration test** (real app, engine and audio device, master muted): 4 passed. The new one scans a folder with our test plug-in as a real file and a broken file, plays an instrument plug-in through an effect plug-in, exports it at two settings and compares the levels, opens and closes the plug-in's window, and saves and reopens the project with the same sound.
- `flutter build windows --release`: succeeded. Smoke run with separate user folders: the program examined a plug-in file in its scan mode, the app started and closed cleanly.
- Goldens: new ones for the plug-in windows; the settings dialog was updated after looking at it (new section 6).

### Next
VST3 on the same base, with the official "VST Compatible" logo and the trademark note in About, the README and the docs. After that the layout for tablets and phones.

---

## Stage 8 — 2026-12-16

### Built
- **Shortcuts** (`lib/features/shortcuts/`): every command has a key that can be changed in Options › Settings › Keyboard shortcuts. The dialog has a search, records a key as it is pressed, warns about conflicts and lists all mouse gestures. Menus and hints show the keys in use.
- **Cut, copy, paste** for notes, clips and steps, also between patterns and channels.
- **Editor windows**: effects, instruments, audio clips and automation open as movable windows over the panels, several at once. A window closes when what it edits is deleted.
- **Speed**: the interface was measured with 100 channels, 13 000 notes in one pattern, 120 tracks and 3000 clips, and reworked until hardly a frame came late (numbers in `docs/ARCHITECTURE.md`, "Drawing"). The playhead now glides between the engine's reports.
- **Accessibility**: everything can be reached and used with the keyboard and has a name for screen readers, down to single steps, notes and clips. Values can be typed (Enter on a knob or fader). High contrast in both themes. Animations stop when Windows has them switched off.
- **Sample song** (Help › Open the sample song): an original piece in D minor, 104 BPM, 36 bars. It shows patterns, melody, arrangement, effects, sends, sidechain and automation, with our own instruments only. The names in it follow the language of the interface.
- **Quick guide** (F1): opens by itself at the first start only, and leads to the sample song.
- **Windows installer** (`installer/`, `tool/build_installer.ps1`, Inno Setup): for the current user without administrator rights, English and Persian, optional desktop icon and `.mm6` files. It does not replace files while the app runs, and uninstalling leaves the user's projects alone.
- **Settings › Storage**: shows the room taken by sounds from opened projects and by narration takes, and deletes what nothing needs any more. Left over from stages 6 and 7.
- **Files from Explorer**: sounds and SoundFonts can be dropped on the Channel Rack, sounds on a sampler row or the Playlist, projects and MIDI files anywhere. Several at once work too.
- **The app remembers** its panel layout and the place of its window.
- **The API key for VoiceStudio is encrypted** (DPAPI). This ends deviation 4 of stage 7. A key that was already saved is encrypted at the next start.
- **Error log** on this computer, with a button in Settings › Storage. Nothing is sent.
- **README** in English and Persian.

### Found and fixed along the way (from earlier stages)
1. **The ruler of the piano roll had no height**: no bar numbers, and clicks on it did nothing.
2. **Deleting a channel while its window was open** threw errors.
3. **An older project could overtake a newer one** on its way to the engine, which then played the wrong one until the next edit.
4. **A control moved just before stop** could lose its last recorded value.
5. **The numbers under faders did not follow their automation.**
6. **Screen readers could not press any button.**

### How to try
1. Run `build\installer\EdnerRecords6-1.0.0-x64-setup.exe`, or `build\windows\x64\runner\Release\edner_records_6.exe` without installing.
2. Help › Open the sample song, then Space. Double-click a clip to see its notes.
3. Drag a WAV file from Explorer onto the Channel Rack, then onto the Playlist.
4. Options › Settings › Keyboard shortcuts: give a command another key.
5. Press Tab through the window and watch the hint bar. Press Enter on a knob and type a value.
6. Move the window and a panel, close the app and start it again.

### Deviations from the spec (and why)
1. **On screens faster than 90 Hz the playhead follows the engine's reports** (about 60 a second) instead of a `Ticker`. A ticker would draw the whole window up to four times as often, for a line that moves a pixel at a time.
2. **Panels and editors cannot leave the main window.** Flutter's API for several system windows is still experimental. They float inside the main window.
3. **The installer is not signed.** There is no certificate, so Windows SmartScreen warns about an unknown publisher.
4. **The API key is encrypted on Windows only.** The other platforms need a store of their own when they are built.
5. **The layout is saved when the app closes**, not while it runs. After a crash the one before comes back.

### Verification (stage 8 gate)
- `flutter analyze`: no issues. `flutter test`: 706 passed, none skipped. The sample song is rendered with the engine library of the release build: 85.2 s, peak −1.0 dBFS, −15 LUFS, not clipped.
- `cargo test`: 244 passed, 1 ignored (real device). `cargo clippy --all-targets`: clean.
- **Integration test** (`integration_test/app_test.dart`; real app, engine and audio device, master muted): 3 passed. A pattern is made with the mouse, played and exported, and the WAV has a kick on every beat, is not silent and does not clip. A file is dropped through the same OLE interface Explorer uses and becomes a channel. The sample song opens and exports. It ran as a debug program built with `-t integration_test/app_test.dart`.
- `flutter build windows --release`: succeeded. Smoke run with separate user folders: the window comes back to its saved place, also maximized; a place that is on no screen is ignored; an API key in plain text is encrypted; the app closes cleanly.
- **Installer**: silent install, start, refusal while the app runs, uninstall. Afterwards no registry entry, Start menu entry or program file was left. The wizard was looked at in both languages.
- **Frame times** measured again in the finished app: no slow frame in any scene of the table, on a 240 Hz screen.
- Alt and F10 alone no longer send the keyboard to the window menu; Alt+Space still opens it.
- Goldens: new ones for the guide, the sample song, shortcuts, editor windows and high contrast. Older ones were updated after looking at them.
- Not tested: a drag with a real mouse from a real Explorer window, and a full session with a screen reader. Both need someone at the computer.

### Next: stage 9 (optional)
CLAP and VST3 plugins, and a layout for tablets and phones. Before it starts: a report on the licences of both SDKs.

---

## Stage 7 — 2026-12-15

### Built
- **Narration panel** (Settings › Narration turns it on; `lib/features/narration/`). Text becomes speech made by VoiceStudio and lands on the playlist. It docks opposite the browser and can float, be maximized or closed like every panel.
  - **Script**: typed or pasted text becomes lines: one per line of text, one per sentence, or everything in one piece. Every field takes the direction of what is typed in it. Ctrl+Enter adds the text.
  - **Voice**: voice (the user's own first, then samples), language (Auto, Persian, English), effect preset (default Broadcast), speed 0.5–2×, quality 4–64 steps (default 32), random or fixed seed.
  - **Takes**: every line keeps all its takes. Each can be played before it is placed, and one is chosen. "New take" makes another for that line only. A line whose text changed after its take is marked.
  - **Placing**: at the playhead one after another with a chosen gap, or one per marker. Lines never start on top of something the narrator already says. Once a line is on the playlist, choosing another take (or making a new one) switches its clips.
  - **Everything at once**: Generate all, Place all, Cancel all, New take for every line.
  - **While it works**: progress with the time left, waiting in line, retries of a busy service with a countdown, and cancel. Takes go on being made while the panel is closed.
  - The script, takes and voice settings are saved in the `.mm6`, with the audio, and every edit can be undone.
- **Mix**: the first placed line makes a "Narrator" track with an insert of its own: high-pass at 80 Hz, gentle compressor, de-esser. "Duck the music" sets up a "Music" bus with a sidechain compressor keyed by the narrator, 1–30 dB (default 10). The panel says when something still bypasses the bus, and fixes it with one button.
- **VoiceStudio connection** (`lib/services/narration/`), behind the `NarrationProvider` interface, so other services can be added.
  - Routes and fields are read from the running service's `/openapi.json`. `/generate` is preferred, the ElevenLabs-compatible route is the fallback.
  - 503 and 429 answers are retried when `Retry-After` says. Long texts get long timeouts. Cancelling works at every point, also when the network hangs.
- **Settings › Narration**: the switch; the state (not installed, installed but off, loading, running with version and device, refusing the key); Start (waits until it is ready); the program found or picked by hand; address and API key for a VoiceStudio on another computer.
- **Installing VoiceStudio** only happens after the user has read and confirmed size, license and the non-commercial model. Then: the official installer (downloaded from the latest GitHub release, checked against its SHA-256, opened as a wizard), the official script in a visible PowerShell window without administrator rights, or the Store page. Homebrew commands on macOS and the official script on Linux are shown to copy. A VoiceStudio that is already there is found and not installed again.

### Found and fixed along the way (from earlier stages)
1. **Space in a text field started the song** instead of typing a space (in the browser's search). Text fields now come before the app's shortcuts.
2. **The app's shortcuts stopped working** after a click next to a text field.
3. **The buttons of every panel header sat in the middle** instead of at the edge.
4. **In windows narrower than about 1300 px, or at a large interface scale, controls were cut off**, the settings button among them. The layout now adapts, and the window has a smallest size.
5. **Slow start and high memory use**: 7.1 s until the window appeared and about 550 MB. The cause was Flutter's Impeller renderer on Windows. With Skia it is 0.4 s and about 210 MB (see `docs/ARCHITECTURE.md`).
6. **The engine could be loaded from the wrong place**: started from the project folder, the app picked up an old engine library there and had no sound ("Not loaded"). It now loads the one next to the program.
7. **The app used 44 % of a processor core while doing nothing**, because the engine's 60 reports a second redrew the window each time. Reports that say nothing new no longer reach the interface (`lib/engine/quiet_telemetry.dart`): now about 6 %.

### How to try
1. Settings (Ctrl+,) › Narration › On. The panel opens; its first line says whether VoiceStudio is running. If it is installed but off, press Start.
2. Write two or three lines, press "Add to the script", then "Generate all". Play a take with ▶.
3. "Place all" puts them on the Narrator track at the playhead. Press play.
4. "New take" on one line: the clip on the playlist switches to it. Click 1 or 2 to go back.
5. Build a beat, press "Duck the music" and play the song. Turn the knob beside it to change the amount.

### Deviations from the spec (and why)
1. **Skia instead of Impeller on Windows.** Flutter's default drew frames three times slower here and used far more memory. The numbers are in `docs/ARCHITECTURE.md`.
2. **Narration is off until it is switched on.** The spec asks for a switch but not for its first state. Off fits "no trace anywhere" for people who never need it.
3. **Takes are saved in `Music\Edner records 6\Narration`**, because a project is one `.mm6` file and has no folder of its own. Saving the project puts the takes inside it. Takes deleted from a project stay on disk.
4. **The API key is stored unencrypted** in the app's settings, and the field says so. An encrypted store needs a plugin for every platform; it can come with the installer stage.
5. **The progress bar is an estimate while VoiceStudio speaks**, because it reports no progress. It follows the time earlier takes needed and stops at 95 % until the audio arrives.
6. **Placing lines uses the song's base tempo.** With tempo automation, lines placed one after another can end up with larger or smaller gaps than chosen.
7. **Ducking reroutes the music.** Everything that fed the master directly goes through the new "Music" bus, which is how one compressor can duck all of it. Narrator and bus each take one free insert.
8. **A Store install is recognized only by its Start menu entry**, since it has no uninstall entry. It starts from there.
9. **Installing was not run end to end**, because VoiceStudio is already installed here and must not be installed again. Finding the real release and its files on GitHub was checked; download, checksum and cancelling are tested against a local server, the script and the administrator check with a stand-in for the process calls.
10. **The ElevenLabs-compatible route takes no quality steps and no effect preset**, so those controls are disabled when only that route exists.
11. **The playhead has no `Ticker` yet** (a gap from earlier stages, noticed while measuring). It is on its own layer as the spec asks, but moves with the engine's 60 position reports a second instead of being drawn between them. It comes with the performance work of stage 8.

### Verification (stage 7 gate)
- `flutter analyze`: no issues. `flutter test`: 549 passed. New:
  - Script: splitting into lines and sentences (Persian and English punctuation), saving and loading, undo, takes embedded in the project file and relinked.
  - Mix: the narrator's insert and chain, a free insert is found or the user is told, ducking on, off and its amount, rerouting the music without touching the narrator's own sends, placing at the playhead, in gaps and on markers, clips following the chosen take.
  - VoiceStudio client, against a real HTTP server on this computer that answers like the service: states, discovery from `/openapi.json`, voices and presets, the multipart form, the fallback route, 503 with `Retry-After` in seconds and as a date, long waits, cancelling while sending, waiting, speaking and receiving, errors in the service's own words, answers that are not WAV files.
  - Finding, starting and installing: registry entries, usual folders, the Start menu, administrator rights, the release's files, download, checksum, cancelling.
  - Jobs: one at a time and in order, failures and retries, a line deleted or a project closed meanwhile, switching narration off.
  - The panel in the full shell: from text to the playlist, progress, starting VoiceStudio, the install dialog (nothing happens before the confirmation), ducking, Persian, and no trace of it when it is off.
  - Keys while typing, window sizes and scales in both languages, which engine library loads, and which engine reports reach the interface.
  - Goldens: eight new pictures (panel, settings, install dialog). Twelve older ones were updated after checking them: the panel header buttons moved to the edge.
- `cargo test`: 243 passed, 1 ignored (real device). `cargo clippy --all-targets`: clean. The engine did not change in this stage.
- **With the real VoiceStudio 0.5.10 on this computer** (default voice only): found through the registry, state, voices and presets read, eight takes made through `/generate`. They are valid 24-bit WAV files at 24 kHz. A sentence of 78 characters took 11.9 s at 32 steps; the first take took 25.9 s, because the model was loaded first. These test takes are still in VoiceStudio's own history.
- `flutter build windows --release`: succeeded. Two attempts failed in MSBuild's `flutter_assemble` step without a message (MSB8066), as in stages 4 and 6, and the same build was clean when repeated. The cause is not known yet; builds now keep a full log, to have the message next time.
- Smoke run of the release exe, started from two different folders: the window appears after 0.4 s, the engine next to the program is loaded, private memory is about 210 MB, an idle app uses about 6 % of one core, and it closes with exit code 0.
- Playing a song of 128 clips on 16 channels: 63 frames a second, 1.2 ms to build and 4.4 ms to draw each, on Intel UHD graphics.

### Next: stage 8
Final polish: configurable shortcuts, profiling with 100+ tracks and thousands of notes, accessibility, a sample project and the Windows installer. Left over for it from earlier stages: a "clear cache" setting for extracted project files and for narration takes that no project uses, and the `Ticker` for the playhead.

---

## Stage 6 — 2026-12-15

### Built
- **Project files (`.mm6`)** (`lib/services/project_file.dart`). A `.mm6` is a zip archive. It holds `project.json` (the project, its song settings, the app version and a table of embedded files) and every file the project plays, stored as is under `audio/` and `soundfonts/`: samples, audio clips, recordings, Kitbox pads and SoundFonts.
  - Saving writes a new archive next to the file and moves it over the old one only when complete, so a failed save keeps the previous version.
  - Opening extracts the embedded files into the media cache. There is one folder per file content, shared between projects and reused by the next open.
  - Saving and opening run off the UI isolate.
  - Files that are neither in the archive nor on disk are listed in a "Missing files" dialog. It can search a folder (any depth) for them by name, and relinks every reference in one undo step.
  - A file that cannot be used is refused with the reason: not found, damaged, not a project, saved by a newer version, or could not be written.
  - A `.mm6` passed on the command line opens at startup. Double-clicking project files needs the file type registered, which the installer does in stage 8.
- **File menu**: New, New from template, Open…, Open recent (newest first, at most ten, Clear list), Save, Save as…, Save as template…, Import MIDI…, Export MIDI…, Export audio….
  - Unsaved changes are tracked against the undo history, so undoing back to the saved state counts as saved.
  - New, Open and closing the app ask first (Save / Don't save / Cancel).
  - The window title shows the project name, with `*` while there are unsaved changes.
- **Templates**: Basic (four drum channels; what File › New gives), Empty, Starter beat, Synths and drums, and Vocal recording. They are named in the UI language. User templates are `.mm6` files in the templates folder, listed by name.
- **Autosave and crash recovery** (`lib/features/project/autosave.dart`).
  - Every running app holds a session lock in the autosave folder and writes its unsaved work there every few minutes (Settings › General › Autosave: off, 1, 2, 5 or 10 minutes; default 2), with absolute file references.
  - A clean exit removes both files.
  - At startup, work left by a session that crashed or was killed is offered back (Recover / Discard / Not now), and recovered work stays unsaved until it is saved. Work of a session that is still running is left alone.
- **Undo history** (Edit › History…): every step with its name and time. Clicking one jumps back or forward to the state right after it.
- **Audio export** (File › Export audio…, Ctrl+R; engine side in `src/export.rs`). The song is rendered offline by an engine of its own, on its own thread, with progress and cancel.
  - Range: whole song, loop range, or the current pattern (with repeats).
  - Formats, several at once:
    - WAV 16-bit (dithered), 24-bit or 32-bit float;
    - FLAC 16 or 24-bit (`src/flac.rs`);
    - MP3 at 192, 256 or 320 kbps through ffmpeg, when it is installed.
  - Sample rate: 44.1 or 48 kHz.
  - Options:
    - normalize (loudest peak at −0.1 dBFS; −1 dBFS for MP3);
    - keep the tail (note releases, reverbs and delays ring out);
    - stems (one file per mixer insert in use, besides the mix).
  - Audio is rendered to temporary files first, so normalization knows the peak before anything is written.
  - Existing files are replaced only after asking.
  - The result lists the files, length, peak and normalization gain, and warns about clipping or a silent range.
- **MIDI** (`lib/services/midi_file.dart`, `lib/features/project/midi_exchange.dart`): our own Standard MIDI File reader and writer.
  - Export: the current pattern, or the whole song as the engine plays it (clip offsets, loops, cuts, mutes). Drums are on channel 10 with General MIDI notes, swing is applied, and tempo and tempo automation become tempo changes.
  - Import: a dialog sums up the file (parts, notes, bars) and can take its tempo and time signature. Each part becomes a channel: drums on a Kitbox, other parts on one of our synths chosen from the General MIDI program family. All notes go into a new pattern, placed on the playlist.
- **Browser** (F8; on the left, on the right in Persian; `lib/features/browser/`).
  - **Tree**: built-in sounds, favorites, folders the user adds (Add folder…, Remove, Refresh), recordings and projects. Folders come first, then natural order ("Kick 2" before "Kick 10", Persian digits read as numbers). System files and files the app cannot use are left out. Every root starts closed.
  - **Preview**:
    - A click plays a sound (auto preview can be turned off) and Space plays or stops it. The preview has its own volume knob, which is saved.
    - The strip at the bottom shows the name, length, sample rate, mono/stereo and a waveform with the play position.
    - The engine plays previews after the master (`src/engine/preview.rs`), so they are heard with the master muted and never end up in an export.
    - A 2 ms fade-in and a 12 ms fade-out mean replacing or stopping a preview never clicks.
    - Decoded previews are cached. A previewed sound that is then used in the project is taken over, not decoded again.
  - **Drag and drop**:
    - onto the Channel Rack: a new channel (a SoundFont gets a channel on its first preset);
    - onto a sampler channel's row: replaces its sound;
    - onto the Playlist: an audio clip where it is dropped, snapped to the grid, with an outline of where it will land.
    - The hint bar says what dropping will do.
  - **Double click or Enter**: a sound or SoundFont adds a channel, a project opens, a MIDI file imports.
  - **Context menu**: preview, add to the Channel Rack, replace the sound of the selected sampler, place in the Playlist, favorites, show in the browser tree, show in folder.
  - **Favorites**: the star on a row (or the menu) keeps a file, folder or built-in sound under Favorites.
  - **Search** covers built-in sounds, favorites and every folder root. It runs breadth-first in a worker isolate, with at most 400 results and 16 levels deep. A result must contain every typed word, ignoring case, Arabic letter forms, Persian digits and ZWNJ. Results say where they are; a folder result opens in the tree.
  - **Keyboard**: arrows (mirrored in Persian), Home/End, Enter, Space, Escape.
  - AIFF files are now decoded too.
- **Bug found by the new browser tests**: importing a MIDI file failed in the app. The decode ran in a worker isolate through a closure that carried widget state, which cannot be sent to an isolate. It is now a top-level function, tested inside and outside widget tests. The folder search uses a top-level function for the same reason.

### How to try
1. Program a beat, then File › Save as… → `my song.mm6`. Restart the app: File › Open recent lists it. The window title shows `*` after any edit.
2. File › New from template → Starter beat. Edit › History… → click an older step.
3. Make an edit, wait for an autosave (Settings › General › Autosave), end the app from Task Manager, and start it again: it offers the work back.
4. File › Export audio… (Ctrl+R): tick WAV 24-bit, FLAC and (with ffmpeg installed) MP3, plus Normalize and Stems, then Export.
5. File › Export MIDI…, then File › New and File › Import MIDI… with that file.
6. Browser: open "Built-in sounds" and click sounds to hear them. Use + (Add folder…) for your sample folder and type "kick" in the search field. Drag a sound onto the Channel Rack, onto a channel's row, or onto the Playlist. Right-click → Add to favorites.

### Deviations from the spec (and why)
1. **file_selector instead of file_picker** for the open, save and folder dialogs. On Windows, file_picker's save dialog writes the file as soon as a path is chosen, so it could overwrite a file before the app asked. file_selector (BSD-3-Clause, maintained by the Flutter team) only returns the path.
2. **MP3 needs ffmpeg on the system**, as planned in stage 0: there is no permissively licensed MP3 encoder to link (LAME is LGPL). Without ffmpeg the MP3 option is disabled, with a note saying why.
3. **FLAC uses an encoder written for this project** (`src/flac.rs`) instead of the `flacenc` crate named in the plan. It adds no dependency and is verified by decoding its output with symphonia, which the app already ships. It uses fixed predictors only (no LPC), so files are lossless but somewhat larger than a reference encoder's best setting.
4. **MIDI export samples tempo automation once per 16th note** (as tempo-change events) instead of writing the curve continuously.
5. **Stems are post-fader and post-mute** (what each insert plays into the mix). Normalization applies one common gain to the mix and every stem, so the stems still add up to the mix.
6. **The tail** ends when the output stays below −100 dBFS for 2 seconds, and lasts at most 30 seconds.
7. **The media cache** (files extracted from opened projects) grows without cleanup. A "clear cache" setting comes with stage 8.
8. **Browser preview limits**:
   - A preview decodes the whole file into memory, and files longer than 3 minutes preview only their first 3 minutes (the strip says so).
   - The preview cache holds at most 16 files and 24 million samples.
   - Previews play after the master, so master effects are not heard on them (common DAW practice).
   - The tree's open folders are not kept between sessions. The added folders, favorites, auto preview and the volume are kept.
9. **The integration test runs in the engine** (`export::tests::pattern_exports_to_a_sane_wav`: a pattern rendered offline to WAV is not silent and does not clip). The export dialog and its options are tested in Flutter with the fake engine. A test that drives the real app needs a sound device; it comes with the stage 8 profiling run.

### Verification (stage 6 gate)
- `cargo test`: 243 passed, 1 ignored (real device), in debug and release builds. New:
  - FLAC: MD5 and CRC reference values, UTF-8 frame numbers, lossless 16 and 24-bit round trips (decoded by symphonia), short streams, tones compress.
  - Export: a pattern exports to a sane WAV (not silent, no clipping); normalize reaches −0.1 dBFS; the tail keeps the reverb after the end; held notes release naturally at the end; song mode exports the whole song or a range; an empty playlist is an error; stems split the mix by insert; cancelling leaves no files; invalid jobs are refused; dither and quantization.
  - Preview: plays at the file's own sample rate and ends; stopping and replacing never click; the volume glides and refuses nonsense; the preview is heard after a muted master; previews decode once and join the bank when used; the preview cache stays bounded.
  - `cargo clippy --all-targets`: clean.
- `flutter analyze`: no issues. `flutter test`: 349 passed. New:
  - Project files: media references cover channels, pads, clips and SoundFonts; save and open round trip with extracted files; reopening reuses them; the archive layout; bad files are refused with the reason; a failed save keeps the previous file; the background API.
  - MIDI files: write and read back; notes of one key never overlap; running status, zero-velocity note-offs, sysex and open notes; unknown chunks; broken files refused. MIDI exchange: General MIDI drums with swing; song export plays clips like the engine; tempo automation; import adds channels, a pattern and a clip; a melodic part survives the round trip; decoding in a worker isolate.
  - Document: templates; unsaved-change tracking; save, save as and open; edits made while saving stay unsaved; recovered work; recent projects; autosave writes, cleans up, finds work left by a crash and leaves running sessions alone; missing files found by name and relinked in one undo step.
  - Shell: New asks first; Save on an untitled project; cancelling; closing with unsaved changes; the history list jumps to any step.
  - Export: song end and ranges; stems; options round trip; Ctrl+R exports the pattern; closing while rendering cancels; replacing asks; MP3 needs ffmpeg; song, loop range and stems.
  - Browser model: file kinds, natural order with Persian digits, folding; listing and search (breadth-first order, limits, overlapping roots, hidden and unusable files, worker isolate); tree rows (reading, empty, error); preferences.
  - Browser widgets, in the full shell:
    - preview on click with facts, and Space stops it;
    - auto preview off; volume; a failed decode;
    - an added folder in natural order, saved, refreshed;
    - search with its status, and Escape;
    - showing results in the tree;
    - favorites from the menu and the star;
    - a double click adds channels (built-in sound, SoundFont, file);
    - a project opens and a MIDI file imports through the real dialog;
    - drops on the Channel Rack, on a sampler row, and on the Playlist;
    - keyboard in a Persian shell.
  - Goldens: the shell (now with the browser) and the effect editors, updated after checking the images.
- `flutter build windows --release`: succeeded. Two attempts failed in MSBuild's `flutter_assemble` step without a message (MSB8066). The verbose rerun and the next two builds were clean with no change in between, so the failure was transient (as in stage 4).
- Smoke run of the release exe: it starts with the title "Untitled — Edner records 6", stays responsive (private memory near 640 MB in the first seconds, settling near 590 MB; profiled in stage 8), and closes with exit code 0.

### Next: stage 7
VoiceStudio narration: the `NarrationProvider` interface and the VoiceStudio provider over HTTP. Settings will show its status, launch it, and install it only after your approval (with its size and license shown first). Then the narration panel: takes, regenerating a single line, a Narrator track with a high-pass filter, compressor and de-esser, and ducking through the sidechain.

---

## Stage 5 — 2026-12-15

### Built
- **Automation clips.** The playlist's automation clips of one parameter form a lane.
  - Points hold knob positions (0..1). Each segment is linear, step or smooth (cosine). A value map turns positions into the parameter's real value exactly as its knob does (linear, logarithmic, square, stepped, or table values such as the FM ratios), so a curve sounds the way it looks.
  - Lane rules, the same in the engine (`src/automation.rs`) and the UI (`lib/model/automation.dart`): inside clips, the clip that starts last wins; between clips, the value at the end of the clip that ended last holds; before the first clip, its start value. Muted clips and muted tracks do not play.
  - Automatable: channel volume and pan, and the sampler's pitch, envelope and filter; every synth parameter; drum-machine pads; insert fader, pan and width; send levels; every effect parameter and slot mix; swing; tempo.
  - The engine sets every lane once per block while the song plays (the count-in included). A lane is re-applied when its value changes or an edit overwrites the parameter. Effect lanes follow their effect when it moves to another slot.
- **On every automatable control:**
  - Right-click → "Create automation clip". The new clip holds the current value and covers the loop range (or four bars from the playhead). It goes on a free track, preferring one that already automates that parameter, and its editor opens.
  - While the song plays, an automated knob or fader moves with its lane and is marked automated. Grabbing it wins over the lane (touch) until you let go.
  - When playback stops, the project keeps the values the lanes set, without an undo step.
- **Automation editor**: a floating window. Double-click adds a point; drag moves points (snapped to the grid, Shift for free); right-click a point to change its curve or delete it. It shows the parameter's real values on its scale. Double-clicking an automation clip in the playlist (or its menu → "Edit automation…") opens it. The playlist draws the curve inside each automation clip.
- **Live automation recording**: in song mode with record on and "Automation" in the record filter, moving any automatable control while playing writes a clip. It replaces the range it covers, and each loop pass replaces the previous one. Recorded moves are thinned (corners kept, points on straight lines dropped) and become one undo step.
- **MIDI learn**: right-click a control → "MIDI learn", then move a knob, fader or the pitch wheel on a MIDI device. Links (CC or pitch bend → parameter) are saved with the project. A linked controller moves its parameter, and on an automated parameter it acts as touch. "Forget MIDI link" removes it.
- **Audio input** (`src/input.rs`):
  - WASAPI capture through cpal at the device's own format, converted to float.
  - The engine reads the input through a lock-free ring and converts it to the output sample rate (Hermite interpolation). A small controller follows the clock drift between the two devices (at most ±0.2 % rate change, inaudible).
  - Underruns give silence and re-prime; a stall backlog is skipped.
  - The input opens only while some insert has an input, and reopens with the output device.
- **Mixer strips: input, arm and monitor.**
  - Each insert can take a mono input channel or a stereo pair (up to 16 channels), shown with a live input level.
  - Arm records the insert's input.
  - Monitor plays the input through the insert's effects and fader (a mono input goes to both sides).
  - All three are project edits with undo, saved with the project.
- **Audio recording** (`src/engine/input.rs`, `src/recorder.rs`):
  - In song mode with record on and "Audio" in the record filter, Play records every armed insert. Each take is one continuous stream; loop passes and punch cuts become regions of it, sample-accurate.
  - A writer thread saves one 32-bit float WAV per armed insert into the recordings folder (default `Music\Edner records 6\Recordings`) without touching the audio thread.
  - After Stop, the recording runs on briefly (latency + 0.25 s) so the end is not cut off. Stop, Pause, moving the playhead, switching mode or disarming closes the open region where it is.
- **Placing takes**: every region becomes an audio clip on the first track routed to the insert (or a new track named after it). It is shifted by the measured latency plus the manual offset. A new take replaces what it covers on that track: earlier clips are split at the take's edges, and the covered parts are muted and kept as alternative takes (unmute one to bring it back). The whole take is one undo step.
- **Punch in/out**: with "Punch in/out at the loop range" on, only the loop range is recorded, both audio and automation. Loop recording with punch stacks passes.
- **Latency compensation**: the round trip is measured from the device clocks (WASAPI capture and playback timestamps), smoothed, and shown in Settings › Recording together with the output latency. A manual offset (±250 ms) is added on top.
- **Record filter**: the arrow next to the record button chooses what recording captures: notes (pattern mode), automation and audio (song mode), and punch.
- **Settings › Recording**: input device (system default, a device, or None), status (device, rate, channels or the error), recordings folder (Choose…), measured latency, and manual offset.
- **Notices** in the hint bar:
  - recording with an input but nothing armed;
  - armed but no input open;
  - a take that could not be saved;
  - audio lost because saving fell behind (that part is silent).
- **Value readouts** (effects, synths, channel settings, automation editor) choose their unit and decimals on the value as it prints. A knob or lane that hands back 999.9999 Hz now reads "1.00 kHz", not "1000 Hz", and zero never shows as "-0.0".

### How to try
1. **Automation**: in song mode, place a pattern in the playlist. Right-click the Channel Rack volume knob of a channel → "Create automation clip". In the editor, double-click to add points and right-click a point to make it step or smooth. Press Play and watch the knob follow.
2. **Live automation**: turn on record (the dot), open its arrow menu and keep "Automation" on. Play in song mode and move a filter or effect knob; stop and a new automation clip holds your moves.
3. **MIDI learn**: with a MIDI controller chosen as MIDI input (Settings › Audio), right-click any knob → "MIDI learn" and move a controller knob.
4. **Audio recording**: in Settings › Recording, choose the input device. On a mixer strip, open the microphone menu and pick "In 1" (or a stereo pair). Press its arm button (dot), and its headphones button if you want to hear yourself (use headphones). In song mode, turn on record and press Play. After Stop, the take appears on the track routed to that insert, and the WAV is in the recordings folder.
5. **Punch**: set a loop range in the playlist ruler, enable "Punch in/out at the loop range" in the record arrow menu, and record over an earlier take. Only the range is replaced; the old part is muted and kept.
6. If takes land early or late, adjust "Manual offset" in Settings › Recording.

### Deviations from the spec (and why)
1. **What records where**: notes record in pattern mode (into the pattern, as in stage 2). Automation and audio record only in song mode, because they land in the playlist.
2. **Punch in/out uses the loop range** instead of separate punch markers: one range to set, and loop recording with punch works the same way.
3. **Latency compensation uses the device clocks plus a manual offset**, with no loopback calibration (that needs a cable from output to input). The measurement is the round trip WASAPI reports, so a device that reports wrong timestamps needs the manual offset.
4. **WASAPI shared mode only** (no ASIO or exclusive mode). Monitoring through the app has the device's shared-mode latency (typically tens of milliseconds); recorded takes are still placed correctly. ASIO stays optional (see stage 0).
5. **The input is resampled in the engine**, because WASAPI capture runs at the device's own format. This needs drift control between the two clocks (at most ±0.2 % rate change).
6. **Limits**: 16 input channels, 16 armed channels per take. One 32-bit float WAV per armed insert; the WAV format caps a file at 4 GB (about 3 hours of stereo at 48 kHz).
7. **Take file names** are "Recording - Take NNN - Insert II.wav", because projects have no names until stage 6. Stage 6 project files will gather the audio they use.
8. **A stalled input records silence in place** instead of stopping: the take keeps its timing and the user is told about any lost audio.
9. **Solo does not silence automation**: soloing a track to hear it should not freeze other parameters' moves. Muting an automation clip or its track does stop it.
10. **Tempo automation**: the tempo lane changes the tempo once per block. Tempo-locked audio clips follow it; other audio clips keep their own speed. The playlist still draws and edits audio clips at the project tempo, so under a tempo lane an unlocked clip's drawing can differ from what plays.
11. **Automation resolution** is one value per engine block (256 frames, about 5 ms at 48 kHz). The parameters' own smoothing removes steps, so moves never click.

### Verification (stage 5 gate)
- `cargo test`: 219 passed, 1 ignored (real device). New:
  - Automation: curves interpolate by shape; equal ticks jump; the later start wins and gaps hold; equal starts take the later clip; empty clips are dropped; value maps match the knobs; target keys resolve; setters clamp like the sync.
  - Lanes in the engine: a channel lane follows the playhead; lanes wait while touched and outside song mode; a lane re-applies after a command overwrites its parameter; insert and tempo lanes; effect lanes follow their unit between slots.
  - Input: same-rate input passes through after priming; unmonitored input stays silent; a different input rate is resampled; underrun gives silence and primes again; drift control follows a fast input clock; the round trip is measured from the clocks; the input feed converts formats, stamps and counts overruns.
  - Capture: a take from Play to Stop plus the tail; punch cuts regions sample-accurately; Stop inside the punch range ends the region there; loop passes become regions of one stream; no capture in pattern mode, unarmed, or with audio off; arming another input starts a new capture; closing the input ends the capture.
  - Writer: mono and stereo takes with regions; data of the next capture waits for its start; gaps become silence in place; the engine going away mid-capture keeps the audio; an unwritable folder reports an error; the file prefix is made file-safe.
  - `cargo clippy --all-targets`: clean.
- `flutter analyze`: no issues. `flutter test`: 275 passed. New:
  - Automation model: value maps, targets (channel, synth, pads, inserts, sends, effects, swing, tempo, malformed keys), lane rules, trimmed clips keep their curve, mute and solo, absolute ticks, the arrangement sync carries the lanes, stop applies lanes but not the tempo, curve thinning, recorded passes, punching cuts the range, track choice, JSON and MIDI links.
  - Automation widgets: a new clip holds the current value; stopping keeps the lanes' values without an undo step; recording replaces the range; nothing is recorded in pattern mode or when filtered out; MIDI learn and MIDI touch; an automated knob follows its lane and a drag holds it; the right-click menu creates a clip and opens the editor.
  - Recording: take placement (new track, latency shift, reuse of the insert's track, loop passes, punch-in replaces only the covered part, several inserts, slivers dropped, failed takes); the controller (collecting takes with the manual offset, lost-audio notice, record filter and punch to the engine, input open/close lifecycle, arm and monitor, notices); the mixer strip input menu, arm and monitor.
  - Mixer model: inputs, arm and monitor saved; bad ones dropped.
  - Value readouts: round-off never changes the unit or decimals; zero has no sign.
  - Goldens: the shell (mixer strips with the input row; the record filter arrow in the transport) and the effect editors, updated after checking the diffs.
- `flutter build windows --release`: succeeded. The release exe starts and stays responsive (private memory settles near 535 MB, with a peak of about 640 MB in the first seconds; memory is profiled in stage 8).

### Next: stage 6
Project and output: `.mm6` project files (zip with the project and its audio, recordings included), autosave and crash recovery, recent projects, templates, undo history panel, the browser (tree, preview, drag-and-drop, favourites, search), and export (WAV 16/24/32-bit float at 44.1/48 kHz, FLAC, MP3 via ffmpeg, stems, MIDI import/export, normalize, reverb tail).

---

## Stage 4 — 2026-12-15

### Built
- **Mixer engine** (`native/mm6_engine/src/mixer.rs`): the master and 32 inserts, ten effect slots each.
  - Per insert: fader (unity at 0.8, up to +3.9 dB), pan, stereo width (mono … 200 %), polarity, mute and solo (exclusive; Ctrl adds). Every knob is smoothed, so moves never click; mute fades.
  - Signal chain: polarity → ten effects → width → fader and pan → sidechain sends → mute/solo → meter → audio routes.
  - Routing: an insert can send audio to any number of inserts, each with its own level (0–200 %), or feed another insert's sidechain input. The graph is processed in dependency order and is always loop-free: the UI never offers a route that would loop, and the engine drops loops and duplicates from damaged files.
  - Silent inserts sleep and wake on signal (cheap with 33 buses). Peak and RMS meters with peak-hold for every bus reach the UI at 60 Hz.
  - Effects are created and freed off the audio thread; a moved effect keeps running (its reverb tail, filter state). Bypass crossfades; every slot has its own dry/wet mix.
- **18 effects under our own names** (`src/fx/`). One table (`tool/gen_fx_specs.py`) generates the parameter lists for Rust and Dart, with English and Persian labels:
  - **Contour**: 8-band parametric EQ. Bell, low/high shelf, low/high cut (12–48 dB/oct, resonance), notch, band-pass. The curve on screen is the exact digital response, drawn over a live spectrum.
  - **Press**: compressor with soft knee, peak/RMS detection, makeup and mix, and a sidechain key with high-pass.
  - **Ceiling**: limiter (input gain, ceiling, release, stereo link), zero latency.
  - **Sluice**: gate with range, hold and hysteresis, and a sidechain key with filters and listen.
  - **Nave**: algorithmic reverb (pre-delay, size, decay, damping, diffusion, modulation, early reflections, cuts, width).
  - **Relay**: stereo / ping-pong delay with tempo divisions or milliseconds, filters, tape warmth and wow.
  - **Tandem** (chorus, up to 4 voices), **Jet** (flanger), **Swirl** (phaser, 2–12 stages).
  - **Ember**: saturation and distortion (tape, tube, hard clip, fold), 2× oversampled.
  - **Mosaic**: bit and sample-rate reduction.
  - **Sweep**: multimode filter (LP/HP 12 and 24, band-pass, notch) with drive, envelope and an LFO with tempo sync.
  - **Span**: stereo widener with width, mono bass and a Haas widener.
  - **Tide**: sidechain compressor / ducker, either keyed by another insert or pumping in tempo.
  - **Prism**: spectrum analyzer, up to 16384-point FFT; mid / side / left / right; slope, floor and hold.
  - **Trace**: oscilloscope with trigger, and vectorscope.
  - **Fork**: tuner with A4 reference and output mute.
  - **Tame**: de-esser, split band or wide band, with listen. Prepared for the narration chain in stage 7.
- **Mixer panel** (F9):
  - Strips: header (number, name, colour; double-click renames, right-click for name and colour), effect-slot dots, pan and width knobs, fader with a live LED meter, dB readout, and mute / solo / polarity.
  - The selected insert's ten slots sit beside the strips. An empty slot opens the effect picker, grouped by category. A filled slot shows power, name, slot mix and a menu (open, replace, move up/down, reset, remove). Effects drag between slots.
  - Routing: every strip has a route switch for the selected insert. A click toggles an audio send, the knob next to it sets the level, and right-click offers sidechain or "route only here". A blocked route (one that would loop) is shown disabled.
  - The routing column lists the sends (level, remove, add-route menu), warns when an insert reaches no output, and shows what feeds the insert (runs fold, e.g. "Inserts 1–32").
- **Effect editors**: movable, resizable windows over the workspace. Several can be open; a click brings one to the front.
  - The header has power, title, insert, slot mix and close. A window follows its effect when it moves and closes itself when the effect is removed or undone.
  - Contour: draggable band handles (frequency and gain), wheel for Q, double-click toggles a band.
  - Dynamics (Press, Sluice, Ceiling, Tide, Tame): transfer curve or pump shape, gain-reduction and level meters, gate LED, and sidechain status ("Sidechain from Kick" / how to connect one).
  - Prism: analyzer with peak hold. Trace: scope. Fork: tuner needle with note and cents.
  - Every other effect gets a knob grid that hides parameters with no effect, for example delay time when tempo sync is on.
  - Each editor has a minimum size; on a workspace smaller than that it scrolls.
- **Insert names** are used in the playlist track menu and headers, and in the channel's insert-box hint.
- Every mixer edit is a project edit with undo/redo; a knob drag is one step. Knob moves take fast paths to the engine (insert parameters, send level, one effect slot); structural edits send the mixer, which the engine diffs. The mixer is saved in the project; effects are saved by parameter name, so later versions open old projects.

### How to try
1. The mixer sits at the bottom of the window (**F9** shows or hides it). Program a beat in the Channel Rack and set the kick's insert box to 1, the snare's to 2 (drag or scroll the small box next to the volume knob).
2. Click strip 1. In the slot list on the right, click "Empty" → Dynamics → Press. The compressor window opens: lower the threshold and watch the gain-reduction meter while it plays.
3. Click "Empty" → Space → Nave on insert 2 for a snare reverb. Drag the window by its header and resize it from the corner.
4. Sidechain: add **Tide** to insert 3 (route a bass channel there). Select insert 1 (kick), right-click the route switch at the bottom of strip 3 → "Sidechain to this insert". The bass now ducks under the kick. Tide's "Tempo" source pumps without a key.
5. On the master, add **Contour**, drag its points, and watch the spectrum behind the curve. Add **Prism**, **Trace** or **Fork** to look at and tune any insert.

### Deviations from the spec (and why)
1. **Arming an insert for recording from an input moves to stage 5**, with audio recording itself (devices, monitoring, latency compensation). An arm button without recording would be a placeholder.
2. **No delay compensation yet.** Every effect is zero-latency except Ember (23 samples, from 2× oversampling; its editor says so), and Ceiling limits without look-ahead. Compensation arrives when latency-adding processing does: audio-input latency in stage 5, plug-ins in stage 9.
3. **Effect editors are floating windows inside the main window**, not separate OS windows (the same reason as the detachable panels, see stage 0).
4. **One connection per pair of inserts:** a route is either audio or sidechain, not both. This matches the engine's routing graph, and the route menu converts one into the other.
5. **Sidechain sends are taken before mute/solo**, so a muted kick still ducks the bass, as in common DAW practice. Audio sends are post-fader; there are no pre-fader sends yet.
6. **Effect parameter labels** (English and Persian) live in the generated effect table, next to their ranges, rather than in the ARB files; the rest of the mixer UI is in the ARB files.

### Verification (stage 4 gate)
- `cargo test`: 184 passed, 1 ignored (real device).
  - New, mixer: default routing into the master; insert → insert → master with send level; cycles and self-routes dropped; fader / pan / width / polarity; mute fade and solo keeps the chain; effects run in slot order and reorder; send-level ramps; sidechain ducks the target and adds no audio; silent inserts sleep and wake; commands reach the audio thread (a limiter on an insert, freed effects go to the garbage queue, fader ratio); controller sync moves, updates and removes effects; master effects shape an offline render.
  - New, filters, delay lines and oversampler: bell / shelf / cut / notch response matches measurement; one-pole and DC blocker; fractional delay reads; LFO shapes; half-band oversampler is flat, rejects images and has the stated latency.
  - New, every effect: builds with defaults, stays finite under abuse, clamps parameters; bypass crossfades; slot mix; the analysis tap. Plus per-effect behaviour (EQ bands and slopes, compressor curve / attack / external key / makeup, limiter never exceeds the ceiling and releases, gate hold / range / key, reverb RT60 and width, delay timing / ping-pong / tempo sync, chorus / flanger / phaser, saturation harmonics and bounds, bitcrusher, filter slopes / LFO / envelope, widener, ducker key and tempo pump, de-esser).
  - New, analysis: a full-scale sine reads 0 dB at its frequency; silence is the floor; a 440 Hz pitch is detected within a cent, including the fundamental of a rich low tone; noise has no pitch.
  - `cargo clippy --all-targets`: clean.
- `flutter analyze`: no issues. `flutter test`: 224 passed. New:
  - Mixer model: defaults, JSON round trip, compact defaults, loading drops loops / duplicates / unknown effects and clamps settings, loop checks through sidechains, engine description, structure vs. settings.
  - Effect parameters: every table default in range, clamping, knob mapping on every curve, value texts.
  - EQ curve: flat defaults, bell gain at centre, 24 dB/oct cut at −3 dB / −24 dB, shelves, notch, output gain.
  - Routing text; project edits (fader drag is one undo step, solo, routes and conversion, route-only, effect add / edit / move / reset / undo, mixer saved with the project).
  - Engine sync fast paths vs. full mixer sync, including a refused fast path falling back.
  - Mixer widget tests: selection, switches, fader, picker → editor, slot drag, route and sidechain, rename, window follows / closes, window stacking and dragging.
  - Every effect editor in English and Persian at its default and its smallest size.
  - Goldens: the shell (now with the mixer) and the new `docs/design/effects_{dark,light}_{en,fa}.png`.
- `flutter build windows --release`: succeeded (the first attempt hit a transient MSBuild crash; the rerun was clean). The release exe starts and stays responsive (≈ 510 MB private memory at start-up).

### Next: stage 5
Automation (clips with linear / step / smooth curves, "Create automation clip" on every knob, live recording, MIDI learn) and audio recording (input devices, arming inserts, punch in/out, monitoring, latency compensation).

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
- Run `build\windows\x64\runner\Release\edner_records_6.exe` (or `flutter run -d windows`). Sound plays through the system default output; change it in Options → Settings → Audio.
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
- **Project:** `edner_records_6`, id `com.sixarshid.musicmaker6` on Android/iOS/macOS/Linux (Windows has no bundle id). Window title "Edner records 6", 1440×900, own icon.
- **Rust crate** `native/mm6_engine` wired through flutter_rust_bridge v2 + cargokit (built inside `flutter build windows`). Stage 0 API: `engine_info()` (name, version, PPQ = 960). The app loads the native library at start-up and shows the result in About and the hint bar; if loading fails the UI still runs and says "Not loaded".
- **Design tokens** (`lib/core/theme/mm6_colors.dart`) as a `ThemeExtension`, dark and a separately designed light theme; type scale 11/12/13/15/20/28 (`mm6_type.dart`); 4 px grid, 3/6 px radii, 120–180 ms motion, no springs; Material ripple/elevation/AppBar disabled in `theme.dart`.
- **Fonts bundled** (no runtime download), each with its OFL licence registered on the licences page: Estedad 8.5, IBM Plex Sans Condensed 2.3.1, IBM Plex Mono 2.5.0.
- **Localisation:** English + Persian ARB files, live switching, persisted. Persian digits throughout the Persian UI, with a setting to keep Latin digits in time displays.
- **Components:** button (momentary/latching/accent/record), segmented control, knob (vertical drag, Shift fine, double-click default, wheel, arrow keys, screen-reader slider), fader, segmented LED meter with RMS/peak/peak-hold, seven-segment readout, logo, editorial panel header ("01 — CHANNEL RACK"), dialog frame, link, key cap, background grain, `LtrEditor` (RTL rule), 65 own SVG icons (1.5 px stroke, 20 px grid; generated by `tool/gen_icons.py`).
- **Shell:** transport bar (pattern/song, play/stop/record, time readout switchable bar:beat:tick ↔ min:sec, tempo readout with drag/Shift/wheel/double-click, Tap Tempo, time signature, metronome/count-in/loop toggles, CPU/memory, theme quick toggle, settings); menus; workspace with resizable splits, Playlist/Piano Roll tabs, maximize, floating panels, close; F5–F9 panel toggles; hint bar that explains whatever is under the pointer; UI scale 80–150 % (Ctrl +/−/0).
- **Settings** (language, theme dark/light/system, scale, display digits) and **About** (logo, version via package_info_plus, 6arshid, mailto link, website link, engine version, open-source licences, VoiceStudio credit without affiliation claim) in both languages.
- **Design Board** (debug builds: View → Design board) + golden renders in `docs/design/` (board and shell × dark/light × en/fa).

### How to try
- `flutter run -d windows`, or run `build\windows\x64\runner\Release\edner_records_6.exe`.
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
- Smoke run of the release exe: window "Edner records 6" opens and `mm6_engine.dll` is loaded into the process.

### Next: stage 1
cpal/WASAPI output with lock-free command/telemetry queues, transport with sample-accurate scheduling (PPQ 960), metronome, sampler, synthesized default drum kit, Channel Rack + step sequencer; Rust DSP tests; collected Rust licences.
