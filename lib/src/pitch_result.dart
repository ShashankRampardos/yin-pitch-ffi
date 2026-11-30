/// Acoustic pitch estimation telemetry returned by `YinPitchEngine`.
class PitchResult {
  /// Estimated fundamental frequency in Hertz (Hz), or `0.0` if unvoiced.
  final double frequency;

  /// Harmonic periodicity confidence score in the range `0.0` to `1.0`.
  final double clarity;

  /// Root-mean-square signal amplitude in the range `0.0` to `1.0`.
  final double rms;

  /// Native C++ or WebAssembly execution time in microseconds.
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
