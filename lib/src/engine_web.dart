import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:web/web.dart' as web;
import 'pitch_result.dart';

/// Web plugin registrar required by Flutter's plugin registry.
class YinPitchFfiWeb {
  /// Registers the Web implementation of `yin_pitch_ffi`.
  static void registerWith(Registrar registrar) {}
}

/// WebAssembly-backed YIN pitch detection engine for Flutter Web.
class YinPitchEngine {
  static Future<JSObject>? _moduleFuture;
  static JSObject? _module;

  final int _maxChunkSize;
  final Float32List _int16Scratch;
  int _floatPtr = 0;
  bool _disposed = false;

  int _sampleRate = 44100;
  int _frameSize = 2048;
  int _hopSize = 512;
  double _minFreq = 50.0;
  double _maxFreq = 4500.0;
  double _yinThreshold = 0.15;
  int _smoothingWindow = 3;

  /// Initializes the WebAssembly YIN engine and asynchronously loads
  /// `sfe_wasm.js` and `sfe_wasm.wasm` from package assets.
  YinPitchEngine({int maxChunkSize = 8192})
      : _maxChunkSize = maxChunkSize,
        _int16Scratch = Float32List(maxChunkSize) {
    _initAsync();
  }

  Future<void> _initAsync() async {
    _module ??= await (_moduleFuture ??= _loadWasmModule());
    if (_disposed) return;

    final mod = _module!;
    _floatPtr = _callInt(mod, '_malloc', [(_maxChunkSize * 4).toJS]);
    _applyConfig(mod);
  }

  static Future<JSObject> _loadWasmModule() async {
    const basePath = 'assets/packages/yin_pitch_ffi/assets/wasm';
    final completer = Completer<JSObject>();

    final moduleObj = JSObject();
    moduleObj['locateFile'] = ((JSString path, JSString prefix) {
      return '$basePath/${path.toDart}'.toJS;
    }).toJS;
    moduleObj['onRuntimeInitialized'] = (() {
      if (!completer.isCompleted) {
        completer.complete(moduleObj);
      }
    }).toJS;

    globalContext['Module'] = moduleObj;

    final script =
        web.document.createElement('script') as web.HTMLScriptElement;
    script.src = '$basePath/sfe_wasm.js';
    script.onerror = ((web.Event _) {
      if (!completer.isCompleted) {
        completer.completeError('Failed to load sfe_wasm.js');
      }
    }).toJS;
    web.document.head?.appendChild(script);

    return completer.future;
  }

  void _applyConfig(JSObject mod) {
    mod.callMethodVarArgs<JSAny?>('_wasm_init'.toJS, [
      _sampleRate.toJS,
      _frameSize.toJS,
      _hopSize.toJS,
      _minFreq.toJS,
      _maxFreq.toJS,
      _yinThreshold.toJS,
      _smoothingWindow.toJS,
    ]);
  }

  static int _callInt(JSObject obj, String method, List<JSAny?> args) {
    return (obj.callMethodVarArgs<JSNumber>(method.toJS, args)).toDartInt;
  }

  static double _callDouble(JSObject obj, String method) {
    return (obj.callMethodVarArgs<JSNumber>(method.toJS)).toDartDouble;
  }

  /// Updates DSP parameters for the WebAssembly YIN engine.
  void configure({
    int sampleRate = 44100,
    int frameSize = 2048,
    int hopSize = 512,
    double minFreq = 50.0,
    double maxFreq = 4500.0,
    double yinThreshold = 0.15,
    int smoothingWindow = 3,
  }) {
    _sampleRate = sampleRate;
    _frameSize = frameSize;
    _hopSize = hopSize;
    _minFreq = minFreq;
    _maxFreq = maxFreq;
    _yinThreshold = yinThreshold;
    _smoothingWindow = smoothingWindow;

    if (_module != null && _floatPtr != 0) {
      _applyConfig(_module!);
    }
  }

  /// Pushes normalized `[-1.0, 1.0]` 32-bit float audio [samples] into the
  /// WebAssembly ring buffer and returns the latest [PitchResult].
  PitchResult process(Float32List samples) {
    if (_module == null || _floatPtr == 0) {
      return const PitchResult(
        frequency: 0,
        clarity: 0,
        rms: 0,
        computeUs: 0,
        hopIndex: 0,
      );
    }

    final mod = _module!;
    final count = math.min(samples.length, _maxChunkSize);
    final heapF32 = (mod['HEAPF32'] as JSFloat32Array).toDart;
    heapF32.setAll(_floatPtr ~/ 4, samples.take(count));

    mod.callMethodVarArgs<JSAny?>('_wasm_push_audio'.toJS, [
      _floatPtr.toJS,
      count.toJS,
    ]);

    return PitchResult(
      frequency: _callDouble(mod, '_wasm_get_freq'),
      clarity: _callDouble(mod, '_wasm_get_clarity'),
      rms: _callDouble(mod, '_wasm_get_rms'),
      computeUs: _callDouble(mod, '_wasm_get_compute_us'),
      hopIndex: _callInt(mod, '_wasm_get_frame_index', []),
    );
  }

  /// Normalizes signed 16-bit PCM audio [samples] to float and processes them
  /// through the WebAssembly YIN engine.
  PitchResult processInt16(Int16List samples) {
    final count = math.min(samples.length, _maxChunkSize);
    for (var i = 0; i < count; i++) {
      _int16Scratch[i] = samples[i] / 32768.0;
    }
    return process(Float32List.sublistView(_int16Scratch, 0, count));
  }

  /// Analyzes a standalone frame of float [samples].
  PitchResult processFrame(Float32List samples) {
    reset();
    return process(samples);
  }

  /// Clears the internal ring buffer and median smoother state.
  void reset() {
    if (_module != null) {
      _module!.callMethodVarArgs<JSAny?>('_wasm_reset'.toJS);
    }
  }

  /// Frees allocated WebAssembly heap memory for this engine instance.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_module != null && _floatPtr != 0) {
      _module!.callMethodVarArgs<JSAny?>('_free'.toJS, [_floatPtr.toJS]);
      _floatPtr = 0;
    }
  }
}
