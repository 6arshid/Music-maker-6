# Music Maker 6

A digital audio workstation built with Flutter and a native Rust audio engine.
Developer: **6arshid** · info@6arshid.com · https://www.6arshid.com

- Spec: [docs/SPEC.md](docs/SPEC.md)
- Architecture and stage plan: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- Progress: [docs/PROGRESS.md](docs/PROGRESS.md)
- Design review renders: [docs/design/](docs/design/)

## Requirements (Windows)
- Flutter (stable) with Visual Studio Build Tools 2022 (C++ workload)
- Rust stable, `x86_64-pc-windows-msvc`
- `cargo install flutter_rust_bridge_codegen --version 2.12.0` (only to regenerate bindings)

## Common commands
```
flutter run -d windows
flutter analyze
flutter test                              # runs serially, see dart_test.yaml
flutter test --update-goldens test/golden # refresh docs/design/*.png
cd native/mm6_engine && cargo test
flutter_rust_bridge_codegen generate      # after changing native/mm6_engine/src/api
python tool/gen_icons.py                  # regenerate the SVG icon set
python tool/make_ico.py                   # pack the app icon from assets/branding
flutter build windows --release
```
