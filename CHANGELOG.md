## 0.2.1

- Fixed Web WASM engine initialization and pitch detection stability issues in `engine_web.dart`.

## 0.2.0

- Added Flutter Web support powered by the compiled Emscripten WebAssembly backend (`sfe_wasm.js` / `sfe_wasm.wasm`) via `dart:js_interop`.
- Split native `dart:ffi` and Web WASM implementations using conditional exports (`dart.library.js_interop`).
- Replaced named `library` directive with unnamed `library;` for clean static analysis.

## 0.1.1

- Added full dartdoc API documentation across all public classes, fields, and methods.
- Fixed GitHub repository and homepage URLs in `pubspec.yaml`.

## 0.1.0

- Initial release of yin_pitch_ffi.
- Native C++17 YIN fundamental frequency estimation engine with CMNDF, parabolic sub-sample interpolation, and median smoothing.
- Zero-copy dart:ffi bridge supporting Float32 and Int16 PCM streams across Android, iOS, Windows, macOS, and Linux.