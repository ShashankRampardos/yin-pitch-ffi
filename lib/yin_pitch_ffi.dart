/// High-performance real-time fundamental frequency (pitch) estimation
/// powered by a native C++17 YIN algorithm via `dart:ffi`.
library yin_pitch_ffi;

import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:ffi/ffi.dart';

final class _SfeEngine extends Opaque {}

typedef _CreateC = Pointer<_SfeEngine> Function(
    Int32, Int32, Int32, Double, Double, Double, Int32);
typedef _CreateDart = Pointer<_SfeEngine> Function(
    int, int, int, double, double, double, int);

typedef _UpdateConfigC = Void Function(
    Pointer<_SfeEngine>, Int32, Int32, Int32, Double, Double, Double, Int32);
typedef _UpdateConfigDart = void Function(
    Pointer<_SfeEngine>, int, int, int, double, double, double, int);

typedef _PushFloatC = Void Function(Pointer<_SfeEngine>, Pointer<Float>, Int32,
    Pointer<Double>, Pointer<Double>, Pointer<Double>, Pointer<Uint64>);
typedef _PushFloatDart = void Function(Pointer<_SfeEngine>, Pointer<Float>, int,
    Pointer<Double>, Pointer<Double>, Pointer<Double>, Pointer<Uint64>);

typedef _PushInt16C = Void Function(Pointer<_SfeEngine>, Pointer<Int16>, Int32,
    Pointer<Double>, Pointer<Double>, Pointer<Double>, Pointer<Uint64>);
typedef _PushInt16Dart = void Function(Pointer<_SfeEngine>, Pointer<Int16>, int,
    Pointer<Double>, Pointer<Double>, Pointer<Double>, Pointer<Uint64>);

typedef _VoidEngineC = Void Function(Pointer<_SfeEngine>);
typedef _VoidEngineDart = void Function(Pointer<_SfeEngine>);

/// Acoustic pitch estimation telemetry returned by [YinPitchEngine].
class PitchResult {
  /// Estimated fundamental frequency in Hertz (Hz), or `0.0` if unvoiced.
  final double frequency;

  /// Harmonic periodicity confidence score in the range `0.0` to `1.0`.
  final double clarity;

  /// Root-mean-square signal amplitude in the range `0.0` to `1.0`.
  final double rms;

  /// Native C++ FFI execution time in microseconds.
  final double computeUs;

  /// Monotonically increasing analysis hop counter.
  final int hopIndex;

  /// Creates an immutable [PitchResult] telemetry snapshot.
  const PitchResult({
    required this.frequency,
    required this.clarity,
    required this.rms,
    required this.computeUs,
    required this.hopIndex,
  });
}

/// Stateful native YIN pitch detection engine backed by pre-allocated FFI memory.
///
/// Call [dispose] when finished to release native C++ and heap resources.
class YinPitchEngine {
  static DynamicLibrary _openLib() {
    if (Platform.isAndroid || Platform.isLinux) {
      return DynamicLibrary.open('libyin_pitch_ffi.so');
    }
    if (Platform.isWindows) {
      return DynamicLibrary.open('yin_pitch_ffi.dll');
    }
    return DynamicLibrary.process();
  }

  final DynamicLibrary _lib;
  late final _CreateDart _create;
  late final _UpdateConfigDart _updateConfig;
  late final _PushFloatDart _pushFloat;
  late final _PushInt16Dart _pushInt16;
  late final _PushFloatDart _processFrame;
  late final _VoidEngineDart _reset;
  late final _VoidEngineDart _destroy;

  final int _maxChunkSize;
  late final Pointer<Float> _floatBuffer;
  late final Pointer<Int16> _int16Buffer;
  late final Pointer<Double> _outFreq;
  late final Pointer<Double> _outClarity;
  late final Pointer<Double> _outRms;
  late final Pointer<Uint64> _outIndex;

  Pointer<_SfeEngine>? _engine;
  bool _disposed = false;

  /// Initializes the native YIN engine and allocates reusable FFI buffers
  /// up to [maxChunkSize] samples per call.
  YinPitchEngine({int maxChunkSize = 8192})
      : _maxChunkSize = maxChunkSize,
        _lib = _openLib() {
    _create = _lib.lookupFunction<_CreateC, _CreateDart>('bridge_create');
    _updateConfig = _lib.lookupFunction<_UpdateConfigC, _UpdateConfigDart>(
        'bridge_update_config');
    _pushFloat =
        _lib.lookupFunction<_PushFloatC, _PushFloatDart>('bridge_push_float');
    _pushInt16 =
        _lib.lookupFunction<_PushInt16C, _PushInt16Dart>('bridge_push_int16');
    _processFrame = _lib
        .lookupFunction<_PushFloatC, _PushFloatDart>('bridge_process_frame');
    _reset = _lib.lookupFunction<_VoidEngineC, _VoidEngineDart>('bridge_reset');
    _destroy =
        _lib.lookupFunction<_VoidEngineC, _VoidEngineDart>('bridge_destroy');

    _floatBuffer = calloc<Float>(_maxChunkSize);
    _int16Buffer = calloc<Int16>(_maxChunkSize);
    _outFreq = calloc<Double>();
    _outClarity = calloc<Double>();
    _outRms = calloc<Double>();
    _outIndex = calloc<Uint64>();

    configure();
  }

  /// Updates DSP parameters such as [sampleRate], [frameSize], [hopSize],
  /// frequency bounds ([minFreq]–[maxFreq]), [yinThreshold], and [smoothingWindow].
  void configure({
    int sampleRate = 44100,
    int frameSize = 2048,
    int hopSize = 512,
    double minFreq = 50.0,
    double maxFreq = 4500.0,
    double yinThreshold = 0.15,
    int smoothingWindow = 3,
  }) {
    if (_engine == null) {
      _engine = _create(sampleRate, frameSize, hopSize, minFreq, maxFreq,
          yinThreshold, smoothingWindow);
    } else {
      _updateConfig(_engine!, sampleRate, frameSize, hopSize, minFreq, maxFreq,
          yinThreshold, smoothingWindow);
    }
  }

  /// Pushes normalized `[-1.0, 1.0]` 32-bit float audio [samples] into the
  /// internal ring buffer and returns the latest [PitchResult].
  PitchResult process(Float32List samples) {
    final count = math.min(samples.length, _maxChunkSize);
    _floatBuffer.asTypedList(count).setAll(0, samples.take(count));

    final sw = Stopwatch()..start();
    _pushFloat(_engine!, _floatBuffer, count, _outFreq, _outClarity, _outRms,
        _outIndex);
    sw.stop();

    return PitchResult(
      frequency: _outFreq.value,
      clarity: _outClarity.value,
      rms: _outRms.value,
      computeUs: sw.elapsedMicroseconds.toDouble(),
      hopIndex: _outIndex.value,
    );
  }

  /// Pushes signed 16-bit PCM audio [samples] directly from a microphone
  /// stream and returns the latest [PitchResult].
  PitchResult processInt16(Int16List samples) {
    final count = math.min(samples.length, _maxChunkSize);
    _int16Buffer.asTypedList(count).setAll(0, samples.take(count));

    final sw = Stopwatch()..start();
    _pushInt16(_engine!, _int16Buffer, count, _outFreq, _outClarity, _outRms,
        _outIndex);
    sw.stop();

    return PitchResult(
      frequency: _outFreq.value,
      clarity: _outClarity.value,
      rms: _outRms.value,
      computeUs: sw.elapsedMicroseconds.toDouble(),
      hopIndex: _outIndex.value,
    );
  }

  /// Analyzes a single standalone frame of float [samples] without using
  /// the streaming ring buffer or median smoother.
  PitchResult processFrame(Float32List samples) {
    final count = math.min(samples.length, _maxChunkSize);
    _floatBuffer.asTypedList(count).setAll(0, samples.take(count));

    final sw = Stopwatch()..start();
    _processFrame(_engine!, _floatBuffer, count, _outFreq, _outClarity, _outRms,
        _outIndex);
    sw.stop();

    return PitchResult(
      frequency: _outFreq.value,
      clarity: _outClarity.value,
      rms: _outRms.value,
      computeUs: sw.elapsedMicroseconds.toDouble(),
      hopIndex: _outIndex.value,
    );
  }

  /// Clears the internal ring buffer and median smoother state.
  void reset() {
    if (_engine != null) _reset(_engine!);
  }

  /// Destroys the native C++ engine instance and frees allocated FFI memory.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_engine != null) {
      _destroy(_engine!);
      _engine = null;
    }
    calloc.free(_floatBuffer);
    calloc.free(_int16Buffer);
    calloc.free(_outFreq);
    calloc.free(_outClarity);
    calloc.free(_outRms);
    calloc.free(_outIndex);
  }
}
