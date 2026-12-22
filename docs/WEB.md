# Edner records 6 in a web browser

The same app, built for the browser: anyone opens it at an address, nothing is installed. The sound is made by the same Rust engine as on Windows and Android, compiled to WebAssembly, on the visitor's own computer. The server only hands out files.

## What works, and what does not

Works as in the desktop app: channel rack, piano roll, playlist, mixer with every built-in effect, built-in instruments and sounds, SoundFonts, automation, undo, projects (`.mm6`), import of MIDI and of other programs' projects, export to WAV and FLAC (also stems), Persian and English, both themes.

Different in a browser:

| | Desktop app | Browser |
|---|---|---|
| Files | the disk | kept by the browser for this site (IndexedDB). **Download** what you want to keep: clearing the site's data removes them. |
| Open | a file dialog | the file is uploaded into the browser's storage first |
| Save | anywhere | into the browser's Projects folder; File › Download project saves a copy on the computer |
| Export | into a folder | the files are downloaded when the export is done |
| Browser panel, "+" | adds a folder | uploads sounds (they appear under Uploads) |
| Sound | the chosen device, any buffer | the browser's output, about 25 ms behind. While an export or a download is being made, playback may skip for a few milliseconds; a larger buffer in Settings › Audio (2048) prevents that, on a slow computer too |
| MIDI keyboards | yes | yes in Chrome and Edge (Web MIDI); Firefox asks first; not in Safari |

Not in the browser, because a web page may not do it: VST/CLAP plug-ins, recording from an audio input, folders of the computer in the browser panel, syncing with phones, the MCP server for other programs, VoiceStudio narration, and MP3 export (it needs ffmpeg). The AI assistant and online voices are left out of this first web version: their requests go through `dart:io`, which a browser does not have.

## Requirements of the browser

A recent Chrome, Edge, Firefox or Safari (Chrome/Edge 92+, Firefox 79+, Safari 15.2+) on a computer. The page must be **cross-origin isolated**: the engine runs on several threads that share memory (`SharedArrayBuffer`), which browsers allow only then. That takes two headers from the server (below), and HTTPS (except on `localhost`).

## Building

Needs, once: the Rust nightly toolchain with `rust-src` and the `wasm32-unknown-unknown` target, and wasm-pack:

```
rustup toolchain install nightly --profile minimal --component rust-src --target wasm32-unknown-unknown
cargo install wasm-pack --locked
```

Then:

```
powershell -ExecutionPolicy Bypass -File tool\build_web.ps1
```

It builds the engine into `web\pkg`, the app into `build\web`, and zips that into `build\EdnerRecords6-<version>-web.zip`. When the engine did not change, `-SkipEngine` saves a minute. For an app that lives in a folder of a site (`https://example.com/studio/`) add `-BaseHref /studio/`.

Try it on this computer before uploading:

```
python tool\serve_web.py
```

and open <http://localhost:8606>.

## Putting it on a server

Upload **what is inside** the zip (not the zip itself, and not a folder around it) to the folder the address points at. Every response must carry:

```
Cross-Origin-Opener-Policy: same-origin
Cross-Origin-Embedder-Policy: require-corp
```

and `.wasm` files must be served as `application/wasm`.

- **Apache, cPanel and most shared hosting:** the zip has a `.htaccess` that does both. It needs `mod_headers`, which nearly every host has. Some upload tools hide files whose names start with a dot: make sure `.htaccess` arrived.
- **Netlify, Cloudflare Pages:** the zip has a `_headers` file that they read.
- **IIS, Azure App Service:** the zip has a `web.config`.
- **Nginx:** add to the `server` or `location` block:

  ```
  add_header Cross-Origin-Opener-Policy same-origin always;
  add_header Cross-Origin-Embedder-Policy require-corp always;
  types { application/wasm wasm; }
  ```

- **A host that cannot send headers** (GitHub Pages, for one): the page installs a small service worker (`mm6_isolation.js`) that adds them, and reloads once. That works over HTTPS. The first visit then takes one reload longer.

When something is missing, the page says so instead of starting (in English and Persian).

## How it works

- **Engine threads** are web workers. Each loads the engine's script (`pkg/mm6_engine.js`) and runs the same WebAssembly module on the same shared memory (`native/mm6_engine/src/web.rs`, `threads.rs`). The page's own thread never waits for a lock: there it spins (`threads::lock`), and the controller is made while the engine starts, so nothing waits for that either.
- **Sound:** the page makes the `AudioContext` (only it may) and an `AudioWorkletNode` (`web/mm6_audio.js`). An engine thread renders 128 frames at a time into a ring in the engine's memory, 1024 frames ahead unless Settings › Audio says otherwise; the worklet copies from the ring to the speakers, never waits, and wakes the thread after each quantum (`Atomics.notify`). Browsers keep a new page silent until it is clicked or a key is pressed; the first one starts the sound (`lib/engine/web_audio_web.dart`).
- **Files:** `lib/core/fs.dart` gives the app a file system: the disk on a computer, memory in a browser. In a browser the files are written to IndexedDB every two seconds and when the page is hidden, and read back at the start (`disk_mirror.dart`, `web_disk.dart`). When the engine needs a file (a sound, a SoundFont), it is handed over just for that call; exports go the other way (`engine_api.dart`, `vfs.rs`).
- **Autosave** knows which sessions are still open through Web Locks instead of file locks (`session_lock_web.dart`), so a tab that was closed without saving leaves its work for the next visit.
