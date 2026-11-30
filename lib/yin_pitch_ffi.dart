/// High-performance real-time fundamental frequency (pitch) estimation
/// powered by a native C++17 YIN algorithm via `dart:ffi` and WebAssembly.
library;

export 'src/pitch_result.dart';
export 'src/engine_native.dart'
    if (dart.library.js_interop) 'src/engine_web.dart';
