# yin_pitch_ffi

[![pub package](https://img.shields.io/pub/v/yin_pitch_ffi.svg)](https://pub.dev/packages/yin_pitch_ffi)
[![Platform](https://img.shields.io/pub/platform/yin_pitch_ffi)](https://pub.dev/packages/yin_pitch_ffi)
[![pub points](https://img.shields.io/pub/points/yin_pitch_ffi)](https://pub.dev/packages/yin_pitch_ffi/score)
[![pub points](https://img.shields.io/pub/points/yin_pitch_ffi)](https://pub.dev/packages/yin_pitch_ffi/score)
[![Native C++17](https://img.shields.io/badge/Native-C%2B%2B17%20dart%3Affi-654FF0.svg)](https://dart.dev/interop/c-interop)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](https://opensource.org/licenses/MIT)

Ultra-fast **native C++17** real-time pitch detection and acoustic telemetry engine for Flutter via zero-copy **`dart:ffi`**, powered by the **YIN fundamental frequency estimator** (de Cheveigné & Kawahara) with parabolic sub-sample interpolation, median smoothing, and three-dimensional acoustic telemetry (`Hz`, `clarity`, and `RMS`).

- **GitHub Repository:** [https://github.com/ShashankRampardos/yin_pitch_ffi](https://github.com/ShashankRampardos/yin_pitch_ffi)
- **WebAssembly Sister Package (`npm`):** [yin-pitch-wasm](https://www.npmjs.com/package/yin-pitch-wasm)

---

## Table of Contents

1. [Key Features](#key-features)
2. [Installation](#installation)
3. [Quick Start](#quick-start)
4. [Signal Tuning Playbook (Frequency, Confidence & RMS)](#signal-tuning-playbook-frequency-confidence--rms)
5. [Real-World Use Cases](#real-world-use-cases)
6. [Project Ideas & Configuration Presets](#project-ideas--configuration-presets)
7. [API Reference](#api-reference)
8. [Technical Glossary & DSP Concepts](#technical-glossary--dsp-concepts)
9. [System Architecture](#system-architecture)

---

## Key Features

- **Native C++17 Execution with Zero MethodChannel Overhead:** Calls compiled C++ routines directly over `dart:ffi` in `~20–50 µs` per chunk, preserving full 120 FPS Flutter UI frame budgets.
- **Zero-GC Pre-Allocated Native Buffer:** Reuses a single `calloc<Float>` native memory block across audio frames so real-time streaming triggers zero Dart garbage collection pauses.
- **Sub-Hz Pitch Resolution:** Combines Cumulative Mean Normalized Difference Function (CMNDF) with parabolic interpolation to eliminate octave errors and achieve fractional-Hz tuning precision.
- **Three-Dimensional Telemetry:** Outputs **Frequency (`Hz`)**, **Confidence/Clarity (`0.0–1.0`)**, **Loudness (`RMS`)**, and **C++ Compute Time (`µs`)** simultaneously on every hop for multi-condition event detection.
- **Cross-Platform Out of the Box:** Ships pre-wired CMake and CocoaPods configurations for **Android, iOS, Windows, macOS, and Linux**.

---

## Installation

Add `yin_pitch_ffi` to your `pubspec.yaml`:

```bash
flutter pub add yin_pitch_ffi
```

Or add it manually:

```yaml
dependencies:
  yin_pitch_ffi: ^0.1.0
```

---

## Quick Start

### 1. Real-Time PCM Stream Processing

Feed mono `Float32List` PCM audio chunks (`-1.0` to `+1.0`) from any Flutter audio capture package (such as `record`, `flutter_sound`, or custom platform audio streams):

```dart
import 'dart:typed_data';
import 'package:yin_pitch_ffi/yin_pitch_ffi.dart';

void main() {
  final engine = YinPitchEngine(maxChunkSize: 8192)
    ..configure(
      sampleRate: 44100,
      frameSize: 2048,
      hopSize: 512,
      minFreq: 50.0,
      maxFreq: 4500.0,
      yinThreshold: 0.15,
      smoothingWindow: 3,
    );

  // Feed incoming mono Float32List PCM chunks
  void onAudioChunk(Float32List pcmSamples) {
    final res = engine.process(pcmSamples);

    // Gate out breath noise and silence using Clarity + RMS
    if (res.clarity > 0.72 && res.rms > 0.008) {
      print(
        'Freq: ${res.frequency.toStringAsFixed(2)} Hz | '
        'Clarity: ${res.clarity.toStringAsFixed(3)} | '
        'RMS: ${res.rms.toStringAsFixed(3)} | '
        'Compute: ${res.computeUs.toStringAsFixed(1)} µs',
      );
    }
  }

  // Example dummy buffer
  onAudioChunk(Float32List(512));

  // Always release native C++ memory when finished
  engine.dispose();
}
```

### 2. Converting Hz to Musical Note, Cents & Indian Sargam

```dart
import 'dart:math' as math;

const westernNotes = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
const sargamNotes  = ['Sa', 're', 'Re', 'ga', 'Ga', 'ma', 'Ma', 'Pa', 'dha', 'Dha', 'ni', 'Ni'];

Map<String, dynamic>? hzToNote(double hz, {int saRootIndex = 7}) {
  if (hz < 30 || hz > 20000) return null;
  final exactMidi = 69 + 12 * (math.log(hz / 440.0) / math.ln2);
  final nearestMidi = exactMidi.round();
  final cents = ((exactMidi - nearestMidi) * 100).round();

  final westernIdx = ((nearestMidi % 12) + 12) % 12;
  final octave = (nearestMidi ~/ 12) - 1;
  final sargamIdx = (westernIdx - saRootIndex + 12) % 12;

  return {
    'western': '${westernNotes[westernIdx]}$octave',
    'sargam': sargamNotes[sargamIdx],
    'cents': cents,
  };
}
```

---

## Signal Tuning Playbook (Frequency, Confidence & RMS)

Accurate real-world audio detection requires combining **all three metrics** (`frequency`, `clarity`, and `rms`) rather than relying on frequency alone.

### 1. Frequency & Window Tuning (`minFreq`, `maxFreq`, `frameSize`, `hopSize`)

YIN requires at least **two complete waveform cycles** inside `frameSize` ($N$) to detect a frequency ($f_{\min} \approx \frac{2 \cdot f_s}{N}$):

| Target Sound | Frequency Range | Recommended `frameSize` (at 48 kHz) | Latency / Window | Why This Setting Works |
| :--- | :--- | :--- | :--- | :--- |
| **Snore / Deep Sub-Bass** | `25 Hz – 300 Hz` | `4096` samples | `~85.3 ms` | Captures two full 25 Hz cycles (`2 × 40 ms = 80 ms`). |
| **Male/Female Vocals & Guitar** | `75 Hz – 1,200 Hz` | `2048` samples | `~42.6 ms` | Best balance between low-E string (`82.4 Hz`) lock and fast note response. |
| **Bansuri / Flute / Violin** | `190 Hz – 3,500 Hz` | `1024` or `2048` | `21–42 ms` | `1024` tracks rapid *taans* and *gamaks*; `2048` stabilizes sustained *alaap* notes. |
| **Whistle / High Harmonics** | `1,000 Hz – 4,500 Hz` | `1024` samples | `~21.3 ms` | Fast response without excess buffer lag. |

- **Why keep `maxFreq <= 4500 Hz`?** At `48 kHz`, an `8,000 Hz` wave spans only `6` samples per cycle (`48000 / 8000 = 6`), causing parabolic interpolation quantization (~1% offset), and mobile mics roll off sharply above `16 kHz`. Restricting `maxFreq` to `4500 Hz` prevents harmonic mislocks and preserves sub-Hz accuracy.
- **Tuning `hopSize`:** Use `256` (`~5.3 ms`) for real-time rhythm games or fast vibrato tracking; use `512` (`~10.6 ms`) for smooth 60/120 FPS UI meters with half the CPU load.

---

### 2. Confidence / Clarity Tuning (`clarity` & `yinThreshold`)

`clarity` ($1 - d'(\tau_{\min})$) measures how periodic (tonal) the sound is on a `0.0` to `1.0` scale, while `yinThreshold` controls how strict the first-dip picker is:

| Clarity Score | Acoustic Meaning | Recommended `yinThreshold` | Action to Take in Your App |
| :--- | :--- | :--- | :--- |
| **`0.85 – 1.00`** | Pure tonal lock (flute, whistle, clean string, sustained vowel) | `0.10 – 0.15` | Display pitch & cents with full confidence. |
| **`0.65 – 0.84`** | Rich harmonic instrument or breathy singing | `0.15 – 0.20` | Valid note; apply `smoothingWindow: 3–5` to steady minor jitter. |
| **`0.20 – 0.64`** | Rough vocal-tract vibration (snoring, growl, creaky voice) | `0.25 – 0.35` | Reject in musical tuners; **accept** in snore/rumble detectors. |
| **`0.00 – 0.19`** | White noise, fan hum, breath hiss, or silence | Any | Discard frequency reading (`0.0` / unvoiced). |

---

### 3. RMS Loudness & Adaptive Noise Floor Tuning (`rms`)

Even in a silent room, air conditioners or ceiling fans create subtle periodic hum (`50 Hz` or `60 Hz` mains hum) with high `clarity`. Always pair `clarity` with an **RMS loudness gate**:

| Environment / Signal | Typical `rms` | Typical `dBFS` | Gating Strategy |
| :--- | :--- | :--- | :--- |
| **Quiet Room Noise Floor** | `0.001 – 0.004` | `-60 to -48 dBFS` | Ignore all frames below `rms = 0.005`. |
| **Ceiling Fan / AC Hum** | `0.005 – 0.015` | `-46 to -36 dBFS` | Use an **Adaptive Noise Floor** (exponential moving average) + require `rms > noiseFloor * 2.5`. |
| **Normal Speaking / Singing** | `0.020 – 0.150` | `-34 to -16 dBFS` | Standard active voice threshold (`rms > 0.015`). |
| **Close Flute / Loud Snore** | `0.080 – 0.600` | `-22 to -4 dBFS` | High-SNR signal; triggers reliably even in noisy rooms. |

#### Adaptive Noise Floor Formula (Recommended Pattern)

```dart
import 'dart:math' as math;

double noiseFloor = 0.005;

bool isSignalActive(double rms, bool isEventActive) {
  final triggerLevel = math.max(0.015, noiseFloor * 2.8);
  if (!isEventActive) {
    // Slowly adapt to ambient fan/room noise when silent (96% old + 4% new)
    noiseFloor = noiseFloor * 0.96 + rms * 0.04;
  }
  return rms > triggerLevel;
}
```

---

## Real-World Use Cases

1. **Musical Instrument & Indian Classical Riyaaz Apps:** Real-time chromatic & Sargam tuners for Bansuri, Sitar, Harmonium, Guitar, Violin, and Vocals with instant flat/sharp `±cents` feedback.
2. **Offline Sleep & Snore Monitoring Apps:** Privacy-first mobile sleep trackers that count snore bursts overnight on-device without uploading bedroom audio to any cloud server.
3. **Speech Therapy & Language Intonation Coaches:** Visualizing pitch contours ($F_0$ curves) to help language learners master tonal languages or help singers control vibrato.
4. **Mobile Audio Games & Interactive Art:** Pitch-controlled Flutter games (e.g., steering a character up/down by humming higher or lower notes) with `< 12 ms` latency.
5. **Acoustic Machinery & Fan Diagnostics:** Measuring rotational speed ($\text{RPM} = \text{Frequency (Hz)} \times 60$) of cooling fans, motors, or engines via a phone microphone.

---

## Project Ideas & Configuration Presets

### 1. Privacy-First Overnight Snore Counter & Sleep Logger
- **How it works:** Runs completely offline on Android/iOS overnight. Uses `4096`-sample frames to detect low-frequency soft-palate rumble (`25–300 Hz`), adapts to ceiling fan noise via an exponential RMS floor, and logs a snore event when a burst lasts between `250 ms` and `3,000 ms`.
- **Preset:** `frameSize: 4096, hopSize: 512, minFreq: 25.0, maxFreq: 600.0, yinThreshold: 0.30, smoothingWindow: 5`
- **Trigger Rule:** `res.rms > math.max(0.02, noiseFloor * 2.8) && res.frequency >= 25 && res.frequency <= 300 && res.clarity >= 0.18`

### 2. Indian Classical Bansuri & Vocal Riyaaz Trainer
- **How it works:** Lets students select their flute scale (`G Base`, `E Base`, `C Natural`) and displays live **Sargam (`Sa Re Ga Ma Pa Dha Ni`)**, **Komal/Tivra** microtonal accuracy (`±15 cents` green zone), and pitch stability graphs during *sargam* and *meend* practice.
- **Preset:** `frameSize: 2048, hopSize: 256, minFreq: 130.0, maxFreq: 2600.0, yinThreshold: 0.15, smoothingWindow: 3`
- **Trigger Rule:** `res.clarity > 0.75 && res.rms > 0.008`

### 3. Pro Guitar / Ukulele / Bass Strobe Tuner
- **How it works:** Locks onto low bass strings (`E1 = 41.2 Hz`) and standard guitar strings (`E2 = 82.4 Hz` to `E4 = 329.6 Hz`) with sub-Hz precision, rendering a smooth CustomPainter needle and cents offset meter.
- **Preset:** `frameSize: 4096 (Bass) / 2048 (Guitar), hopSize: 512, minFreq: 35.0, maxFreq: 1200.0, yinThreshold: 0.12, smoothingWindow: 4`
- **Trigger Rule:** `res.clarity > 0.80 && res.rms > 0.010`

### 4. Voice-Controlled Pitch Flappy / Spaceship Game
- **How it works:** Maps the player's vocal pitch range (`120 Hz – 500 Hz`) to vertical screen coordinates (`Y`-axis) and uses `rms` loudness as a "boost" trigger, running at 120 FPS with zero network or MethodChannel lag.
- **Preset:** `frameSize: 1024, hopSize: 256, minFreq: 90.0, maxFreq: 900.0, yinThreshold: 0.18, smoothingWindow: 2`
- **Trigger Rule:** `res.clarity > 0.65 && res.rms > 0.015`

### 5. Motor / PC Fan Acoustic RPM Tachometer
- **How it works:** Holds a smartphone near a spinning fan or motor; fundamental blade-pass frequency (Hz) multiplied by `60` (divided by blade count) displays live RPM without optical sensors.
- **Preset:** `frameSize: 2048, hopSize: 512, minFreq: 20.0, maxFreq: 1000.0, yinThreshold: 0.20, smoothingWindow: 7`
- **Formula:** `final rpm = (res.frequency * 60) / bladeCount;`

### 6. Singing Vibrato & Pitch Accuracy Scorer
- **How it works:** Records `PitchResult` hops over a song phrase, measures average `cents.abs()` deviation from target notes, and calculates vibrato rate (`5–7 Hz` pitch oscillation) to give users a `0–100%` vocal accuracy score.
- **Preset:** `frameSize: 2048, hopSize: 256, minFreq: 80.0, maxFreq: 1500.0, yinThreshold: 0.15, smoothingWindow: 1` (unsmoothed raw frames preserve vibrato oscillations)

---

## API Reference

### `YinPitchEngine({int maxChunkSize = 8192})`

Loads the platform-specific native C++ shared library (`libyin_pitch_ffi.so`, `yin_pitch_ffi.dll`, or statically linked iOS/macOS symbols) and pre-allocates a reusable native `Pointer<Float>` buffer of `maxChunkSize` samples.

### Instance Methods

- **`configure({...}): void`** — Initializes or updates DSP parameters dynamically at runtime:
  - `sampleRate` (`int`, default `44100`): Audio stream sample rate in Hz.
  - `frameSize` (`int`, default `2048`): Analysis window size in samples (`1024`, `2048`, `4096`).
  - `hopSize` (`int`, default `512`): Step size in samples between consecutive YIN calculations.
  - `minFreq` (`double`, default `50.0`): Minimum fundamental frequency ($F_0$) search bound in Hz.
  - `maxFreq` (`double`, default `4500.0`): Maximum fundamental frequency ($F_0$) search bound in Hz.
  - `yinThreshold` (`double`, default `0.15`): First-dip aperiodicity threshold (`0.05`–`0.40`). Lower values reject harmonics more strictly.
  - `smoothingWindow` (`int`, default `3`): Median filter length in hops (`1` = raw unsmoothed output).
- **`process(Float32List samples): PitchResult`** — Copies mono PCM samples into the pre-allocated native buffer, pushes them into the C++ ring buffer, and returns the latest `PitchResult`.
- **`dispose(): void`** — Frees the pre-allocated `calloc<Float>` native buffer. Always call inside your widget's `dispose()` lifecycle.

### `PitchResult` Object

| Property | Type | Description |
| :--- | :--- | :--- |
| `frequency` | `double` | Detected fundamental frequency ($F_0$) in Hz (`0.0` when unvoiced). |
| `clarity` | `double` | Periodicity confidence score from `0.0` (noise) to `1.0` (pure tone). |
| `rms` | `double` | Root Mean Square signal amplitude (`0.0` to `1.0`). |
| `computeUs` | `double` | Native C++ DSP execution time in microseconds (`µs`) for the last hop. |
| `hopIndex` | `int` | Monotonically increasing counter of processed audio hops. |

---

## Technical Glossary & DSP Concepts

- **YIN Algorithm:** An autocorrelation-based pitch estimation method that minimizes octave errors using a Cumulative Mean Normalized Difference Function (CMNDF).
- **CMNDF ($d'(\tau)$):** Normalizes the squared difference function by its running cumulative mean so periodic dips drop cleanly below `yinThreshold` regardless of signal amplitude.
- **Parabolic Interpolation:** Fits a quadratic curve through the discrete CMNDF minimum $\tau$ and its two neighbors ($\tau - 1, \tau + 1$) to recover sub-sample period accuracy ($f_0 = f_s / \tau_{\text{exact}}$).
- **Circular Ring Buffer:** Lock-free sliding window buffer that reuses overlapping samples (`frameSize - hopSize`) across consecutive hops without shifting memory.
- **Median Filter:** Sliding window filter (`smoothingWindow`) that removes isolated octave-jump spikes without blurring genuine pitch transitions.

---

## System Architecture

```text
Microphone / PCM Source (Dart Float32List)
       │
       ▼  Zero-Copy Pre-Allocated Buffer (calloc<Float>)
dart:ffi C ABI Bridge (ffi_bridge.cpp)
       │
       ▼  Native C++17 Engine (sound_freq_engine.cpp)
┌──────────────────────────────────────────────────────────┐
│  1. Circular Ring Buffer (Sliding frameSize / hopSize)   │
│  2. Difference Function & CMNDF Normalization            │
│  3. First-Dip Threshold Lock + Parabolic Interpolation   │
│  4. 3-Tap Median Smoother + RMS & Microsecond Telemetry  │
└──────────────────────────────────────────────────────────┘
       │
       ▼  PitchResult (frequency, clarity, rms, computeUs, hopIndex)
Flutter UI / CustomPainter (120 FPS, Zero GC Overhead)
```