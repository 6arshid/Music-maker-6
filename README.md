# Edner records 6

[فارسی](README.fa.md)

A studio for making music on Windows, with an app for Android phones: write beats and melodies, arrange them into a song, record, mix, and export the result. The interface is in English and Persian and the sound comes from an audio engine of its own, written in Rust.

![The sample song in the Playlist](docs/design/sample_song_dark_en.png)

## What it does

- **Channel Rack:** step sequencer with velocity, pan and pitch for each step, swing, groups.
- **Piano Roll:** chords, scales, ghost notes, slides, quantize, strum, arpeggio.
- **Playlist:** patterns, audio and automation on as many tracks as you need; stretch, split, fade, markers.
- **Instruments:** Trio (subtractive), Orbit (FM), Kitbox (drum pads), a sampler, and a player for `.sf2` SoundFonts. All built-in sounds are made by the engine; there are no third-party samples.
- **Mixer:** 32 inserts and a master, ten effects each, sends, sidechain, meters.
- **Plug-ins:** VST3, VST2 and CLAP instruments and effects, with their own windows, automation and latency compensation. They can be installed from inside the app.
- **Recording:** audio and MIDI, punch in and out, monitoring, latency compensation. The computer keyboard plays notes too.
- **Opens projects** of FL Studio, REAPER, Ableton Live and LMMS.
- **Automation** of knobs and faders, drawn or recorded.
- **Files:** projects keep their sounds in one `.mm6` file; autosave and recovery after a crash; export to WAV, FLAC, MP3 (with ffmpeg installed), stems and MIDI.
- **Narration (off until you switch it on):** turns text into speech with [VoiceStudio](https://github.com/debpalash/VoiceStudio), a separate program on your computer, or with the voices of ElevenLabs, Gemini, ChatGPT or Grok.
- **AI assistant:** say what you want to hear, and ChatGPT, Claude, Gemini, Grok or DeepSeek writes it into your project as notes, patterns and narration you can edit. It needs an API key of your own.
- **MCP server (off until you switch it on):** lets AI programs on your computer, such as Claude Code or Codex, work in the open project.
- **Devices & sync (off until you switch it on):** songs and any other files stay the same on your phone and your computers, straight over your own Wi‑Fi, encrypted. A phone joins by scanning a QR code.
- Every shortcut can be changed, and everything is open to the keyboard and to screen readers.

## Install from GitHub, step by step

The app needs 64-bit Windows 10 (version 1809 or later) or 11. The phone app needs Android 10 or newer. Nothing else has to be installed.

### Windows

1. Open the app's page: <https://github.com/6arshid/edner-records-6>
2. In the right-hand column, under **Releases**, click the newest version. (Shortcut: <https://github.com/6arshid/edner-records-6/releases/latest>)
3. At the bottom of that release, under **Assets**, click `EdnerRecords6-1.0.0-x64-setup.exe` to download it. The version number in the name may be newer. You don't need the "Source code" files.
4. If the browser says the file isn't commonly downloaded, choose **Keep**.
5. Open the downloaded file. It is not signed, so Windows shows a blue "Windows protected your PC" box: click **More info**, then **Run anyway**.
6. Choose the language of the installer (English or فارسی).
7. Choose **Install for me only**. It needs no administrator rights. "Install for all users" asks for the computer's administrator password.
8. Leave the folder as it is and click **Next**.
9. Under **Additional tasks** you can add a desktop shortcut and open `.mm6` files with the app. Then click **Next** and **Install**.
10. On the last page, with **Launch Edner records 6** ticked, **Finish** starts the app. Later you find it in the Start menu.

A tour shows what is where at every start, until **Don't show again** is ticked or it was watched to the end. **Skip tour** ends it, and **Help › Take the tour** brings it back. **Help › Open the sample song** loads a finished song to listen to and take apart.

**A newer version:** download its installer from the same Releases page and run it, with the app closed. Projects and settings stay as they are.

**Uninstall:** in Windows **Settings › Apps › Installed apps**, find Edner records 6 and click **Uninstall**. Your projects, exports and settings are not deleted.

### Android phone

1. On the phone itself, open <https://github.com/6arshid/edner-records-6/releases/latest> in the browser.
2. Under **Assets**, tap the file that ends in `.apk`.
3. When it has downloaded, open it. The first time, Android asks whether this browser may install apps: go to **Settings**, switch on **Allow from this source**, and come back.
4. Tap **Install**. If Play Protect warns, tap **Install anyway**.
5. Open the app. To connect it to your computer, see [Your phone and your other computers](#your-phone-and-your-other-computers).

### In a web browser

The app also runs in a browser on a computer, from any web server: nothing is installed. `tool\build_web.ps1` makes `build\EdnerRecords6-<version>-web.zip`; upload what is inside it, and the site serves the studio. Recent Chrome, Edge, Firefox or Safari.

In a browser, files are kept by the browser for that site: **File › Download project** and every export land in your downloads. VST/CLAP plug-ins, recording from an input, folders of your computer, devices & sync, the AI assistant, narration and MP3 export are not in the web version. Hosting (the two headers it needs), building and how it works: [docs/WEB.md](docs/WEB.md).

## Plug-ins

Edner records 6 plays 64-bit VST3, VST2 and CLAP plug-ins.

- **Install one:** drop its file on the window, or use **Settings › Plug-ins › Install a plug-in…**. That takes `.vst3`, `.dll`, `.clap` and a `.zip` with any of them. A plug-in with an installer of its own (`.exe`, `.msi`) is installed with that.
- **Find those you have:** **Settings › Plug-ins › Look for plug-ins**. The app looks for them only when you ask. Folders other than the standard ones can be added there.

Afterwards they are in the effect menu of every mixer slot and in the menu that adds a channel. 32-bit plug-ins do not work.

Plug-ins run inside the app, so one that crashes takes the app down with it. Autosave brings the project back, and a plug-in that crashed while it was starting is switched off until you allow it again.

## Projects of other programs

**File › Open** takes all of these, and they can be dropped on the window as well. The same table is in the app under **Help › Supported file formats**.

| File | From | What happens |
|---|---|---|
| `.flp` | FL Studio | opens as a new project |
| `.flm` | FL Studio Mobile | opens as a new project |
| `.als` | Ableton Live | opens as a new project |
| `.rpp` | REAPER | opens as a new project |
| `.mmp`, `.mmpz` | LMMS | opens as a new project |
| `.dawproject` | exported by Cubase 15 (Pro and Artist from 14.0.20), Studio One Pro, Bitwig Studio | opens as a new project |
| `.zip` | a project of any of these programs with its sounds | opens as a new project |
| `.fst` | FL Studio presets | added to the open project |
| `.fsc` | FL Studio scores | notes added to the open project |
| `.mid`, `.midi` | any program | notes added to the open project |

Notes, clips, sounds, tempo, mixer, sends, plug-ins with their settings and most automation come along. A report lists what could not. The original file is not changed.

**Cubase (`.cpr`), GarageBand (`.band`), Logic Pro (`.logicx`), Pro Tools (`.ptx`) and Studio One (`.song`)** keep their projects in closed formats, so these cannot be opened directly. The app says so and shows, for each program, what to export there and how to bring it here.


- Instruments and effects that are part of the other program only run there. The nearest ones here take their place, so the song will sound different. To keep a sound, export it as audio there.
- Plug-ins have to be installed on this computer too. Until then they stay in the song, silent, with their settings.
- Projects saved by the trial version of FL Studio are locked. Open them in the full version and save them again.

## AI

Everything here is in **Options › Settings › AI · MCP**.

**With an API key.** Enter the key of one or more services, then open the assistant with **F12**. Each service is paid on its own site; a subscription to its chat website is something else and usually has no API key.

| Service | Music and narration text | Narration voices |
|---|---|---|
| ChatGPT, Gemini, Grok | yes | yes |
| Claude, DeepSeek | yes | no, use the voices of another service or VoiceStudio |
| ElevenLabs | no, it does not chat | yes, Persian included |

With an ElevenLabs key the assistant can also have finished recordings made: songs with singing (a paid plan is needed) and sound effects. They land on the playlist, and their files in the recordings folder.

The voices are made by AI. Some services ask you to tell your listeners so.

**With an AI program you already use.** Switch on the MCP server, press the button with the name of the program, and paste what was copied where the app says. The program can then read and change the open project. Only programs on this computer that have the secret can connect. Chat websites cannot.


## Your phone and your other computers

**File › Devices & sync…** keeps your projects, exports, recordings, shared files and templates the same on all your devices, while the app is open on them. Files go straight from one device to the other over your own network, encrypted; there is no account and no cloud.

1. On the computer, open **Devices & sync** and switch it on. A QR code appears.
2. On an Android phone (Android 10 or newer), install the app, open **Devices**, switch it on and scan the code. A second computer finds the first one under **Nearby**; both show the same six digits, and you say yes on both.
3. Save a song on either side: a few seconds later it is on the other one. Any file put in `Music\Edner records 6\Shared` goes along too.

A file changed on both sides is kept twice. A file deleted on one side stays on the other, unless you want deletions followed. Replaced and deleted files are kept for 30 days under **Older versions**. The song that is open is never replaced under your hands: a bar offers the newer version.

On the phone, **Songs** lists everything with a play button, and **Studio** opens the full studio on its side, one panel at a time. Recording and plug-ins are only on the computer.

**A phone without the app**, such as an iPhone, can open a page in its browser to listen to songs, save them and send files to the computer. That page is not encrypted: use it on your own Wi‑Fi and switch it off afterwards.

Windows asks once whether the app may use the network. Both devices must be on the same network; guest networks that keep devices apart do not work.

## Your files

| What | Where |
|---|---|
| Projects, exports, recordings, narration | `Music\Edner records 6` |
| Autosave, templates, the error log | `%APPDATA%\Edner records 6` |
| Sounds unpacked from projects | `%LOCALAPPDATA%\Edner records 6` |

The app sends nothing to anyone, with two exceptions. Devices & sync sends your files to the devices you added yourself, and to no one else. And what you write to the AI assistant, a description of the project, and text to be spoken or made into sound go to the AI service you chose. Without a key, nothing does. A program connected over MCP reads the project too, and may pass it on to its own service. API keys are stored encrypted for your Windows account. The error log stays on your computer; **Settings › Storage** shows where it is.

## Build it

This is for anyone who wants the newest code or wants to help build the app. To just use it, [Install from GitHub](#install-from-github-step-by-step) is enough. It takes a few gigabytes of downloads and disk space.

1. Install **Git** from <https://git-scm.com/download/win>. The installer's defaults are fine.
2. Get **Visual Studio Build Tools 2022** from <https://visualstudio.microsoft.com/downloads/> (bottom of the page, Tools for Visual Studio). In its installer tick **Desktop development with C++** and install.
3. Install **Rust** with `rustup-init.exe` from <https://rustup.rs>. When it asks, choose 1 (the default installation).
4. Install **Flutter** (stable) as <https://docs.flutter.dev/get-started/install/windows> describes. Its folder must have no spaces in the name, for example `C:\src\flutter`. Add its `bin` folder to PATH.
5. Switch on Windows **Developer Mode**: **Settings › System › For developers**. Without it Flutter's plug-ins are not built.
6. Open a new PowerShell window and run `flutter doctor`. The **Flutter** and **Visual Studio** lines must have a green tick. The Android and Chrome lines don't matter for Windows.
7. Get the code and go into its folder:

   ```
   cd C:\src
   git clone https://github.com/6arshid/edner-records-6.git
   cd edner-records-6
   ```

   Without Git: the green **Code** button on the app's page, then **Download ZIP**. But then there is no easy way to get later changes.
8. Build and run it. The first time, the Rust audio engine is built too, which takes a few minutes:

   ```
   flutter pub get
   flutter run -d windows --release
   ```
9. For an installer, this makes one in `build\installer`. `-GetInnoSetup` downloads Inno Setup 7 into the `build` folder only and installs nothing in Windows:

   ```
   powershell -ExecutionPolicy Bypass -File tool\build_installer.ps1 -GetInnoSetup
   ```

**Getting new changes:** `git pull` in the same folder, then step 8 again.

A release build without the installer: `flutter build windows --release` (in `build\windows\x64\runner\Release`).

For Android you also need the Android SDK with its NDK, and the Rust targets `aarch64-linux-android`, `armv7-linux-androideabi` and `x86_64-linux-android` (`rustup target add …`):

```
flutter build apk --release                                    # every phone
flutter build apk --release --target-platform android-arm64    # smaller, for most phones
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

VST is a registered trademark of Steinberg Media Technologies GmbH. FL Studio, REAPER, Ableton and LMMS are names of their owners. Edner records 6 is not affiliated with or endorsed by any of them.
