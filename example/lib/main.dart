import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:yin_pitch_ffi/yin_pitch_ffi.dart';

void main() {
  runApp(const PitchTunerApp());
}

class PitchTunerApp extends StatelessWidget {
  const PitchTunerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B0F19),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF38BDF8),
          secondary: Color(0xFF34D399),
        ),
      ),
      home: const TunerHomePage(),
    );
  }
}

class TunerHomePage extends StatefulWidget {
  const TunerHomePage({super.key});

  @override
  State<TunerHomePage> createState() => _TunerHomePageState();
}

class _TunerHomePageState extends State<TunerHomePage> {
  static const _westernNotes = [
    'C',
    'C#',
    'D',
    'D#',
    'E',
    'F',
    'F#',
    'G',
    'G#',
    'A',
    'A#',
    'B',
  ];
  static const _sargamNotes = [
    'Sa',
    're',
    'Re',
    'ga',
    'Ga',
    'ma',
    'Ma',
    'Pa',
    'dha',
    'Dha',
    'ni',
    'Ni',
  ];

  late final YinPitchEngine _engine;
  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _micSub;

  bool _isListening = false;
  int _saRootIndex = 7; // Default: G (G Base Bansuri)
  final int _toleranceCents = 15;

  // Raw un-gated values directly from PitchResult
  double _rawFrequency = 0.0;
  double _rawClarity = 0.0;
  double _rawRms = 0.0;

  // Gated musical tuner state
  double _gatedFreq = 0.0;
  String _western = '—';
  String _sargam = '—';
  int _cents = 0;
  bool _hasLock = false;

  final List<double> _pitchHistory = List<double>.filled(
    90,
    0.0,
    growable: true,
  );

  @override
  void initState() {
    super.initState();
    _engine = YinPitchEngine(maxChunkSize: 16384)
      ..configure(
        sampleRate: 44100,
        frameSize: 2048,
        hopSize: 512,
        minFreq: 50.0,
        maxFreq: 4500.0,
        yinThreshold: 0.15,
        smoothingWindow: 3,
      );
  }

  Future<void> _toggleMic() async {
    if (_isListening) {
      await _micSub?.cancel();
      _micSub = null;
      await _recorder.stop();
      setState(() {
        _isListening = false;
        _hasLock = false;
        _rawFrequency = 0.0;
        _rawClarity = 0.0;
        _rawRms = 0.0;
      });
      return;
    }

    if (!await _recorder.hasPermission()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Microphone permission denied')),
      );
      return;
    }

    _engine.reset();
    final stream = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 44100,
        numChannels: 1,
        echoCancel: false,
        noiseSuppress: false,
        autoGain: false,
      ),
    );

    _micSub = stream.listen((bytes) {
      final byteData = ByteData.sublistView(bytes);
      final sampleCount = bytes.length ~/ 2;
      final pcm16 = Int16List(sampleCount);
      for (int i = 0; i < sampleCount; i++) {
        pcm16[i] = byteData.getInt16(i * 2, Endian.little);
      }

      final res = _engine.processInt16(pcm16);
      _updateTelemetry(res);
    });

    setState(() => _isListening = true);
  }

  void _updateTelemetry(PitchResult res) {
    final active =
        res.clarity > 0.72 && res.rms > 0.008 && res.frequency >= 50.0;

    String western = _western;
    String sargam = _sargam;
    int cents = _cents;

    if (active) {
      final exactMidi =
          69.0 + 12.0 * (math.log(res.frequency / 440.0) / math.ln2);
      final nearestMidi = exactMidi.round();
      cents = ((exactMidi - nearestMidi) * 100).round().clamp(-50, 50);

      final wIdx = ((nearestMidi % 12) + 12) % 12;
      final octave = (nearestMidi ~/ 12) - 1;
      final sIdx = (wIdx - _saRootIndex + 12) % 12;

      western = '${_westernNotes[wIdx]}$octave';
      sargam = _sargamNotes[sIdx];
    }

    if (!mounted) return;
    setState(() {
      // 1. Store exact raw values directly from PitchResult
      _rawFrequency = res.frequency;
      _rawClarity = res.clarity;
      _rawRms = res.rms;

      // 2. Store gated values for musical display
      _gatedFreq = active ? res.frequency : 0.0;
      _hasLock = active;
      _western = active ? western : '—';
      _sargam = active ? sargam : '—';
      _cents = active ? cents : 0;

      _pitchHistory.removeAt(0);
      _pitchHistory.add(active ? res.frequency : 0.0);
    });
  }

  @override
  void dispose() {
    _micSub?.cancel();
    _recorder.dispose();
    _engine.dispose();
    super.dispose();
  }

  Color get _tuneColor {
    if (!_hasLock) return Colors.white24;
    if (_cents.abs() <= _toleranceCents) return const Color(0xFF34D399);
    return const Color(0xFFFBBF24);
  }

  String get _tuneStatus {
    if (!_hasLock) return 'LISTENING FOR TONE';
    if (_cents.abs() <= _toleranceCents) return 'IN TUNE';
    return _cents < 0 ? 'FLAT (♭)' : 'SHARP (♯)';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF111827),
        title: const Text(
          'YIN Pitch & Acoustic Telemetry',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        actions: [
          Row(
            children: [
              const Text('Sa Root: ', style: TextStyle(color: Colors.white70)),
              DropdownButton<int>(
                value: _saRootIndex,
                dropdownColor: const Color(0xFF1F2937),
                underline: const SizedBox(),
                items: List.generate(
                  12,
                  (i) =>
                      DropdownMenuItem(value: i, child: Text(_westernNotes[i])),
                ),
                onChanged: (v) {
                  if (v != null) setState(() => _saRootIndex = v);
                },
              ),
              const SizedBox(width: 16),
            ],
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            // 1. Musical Note & Sargam Tuner Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 20),
              decoration: BoxDecoration(
                color: const Color(0xFF111827),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _tuneColor.withValues(alpha: 0.5),
                  width: 1.5,
                ),
              ),
              child: Column(
                children: [
                  Text(
                    _tuneStatus,
                    style: TextStyle(
                      color: _tuneColor,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.4,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        _western,
                        style: const TextStyle(
                          fontSize: 56,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 20),
                      Text(
                        _sargam,
                        style: TextStyle(
                          fontSize: 38,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _hasLock
                        ? '${_gatedFreq.toStringAsFixed(2)} Hz   •   ${_cents >= 0 ? '+' : ''}$_cents cents'
                        : '0.00 Hz   •   0 cents',
                    style: const TextStyle(fontSize: 15, color: Colors.white70),
                  ),
                  const SizedBox(height: 18),
                  _CentsGauge(
                    cents: _cents,
                    active: _hasLock,
                    accentColor: _tuneColor,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 2. Separate Raw Engine Output Panel (frequency, clarity, rms)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF111827),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'RAW ENGINE OUTPUT (PitchResult)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.white54,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _RawValueTile(
                          name: 'frequency',
                          value: '${_rawFrequency.toStringAsFixed(2)} Hz',
                          progress: (_rawFrequency / 1500.0).clamp(0.0, 1.0),
                          color: const Color(0xFFA78BFA),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _RawValueTile(
                          name: 'clarity',
                          value: _rawClarity.toStringAsFixed(4),
                          progress: _rawClarity.clamp(0.0, 1.0),
                          color: const Color(0xFF38BDF8),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _RawValueTile(
                          name: 'rms',
                          value: _rawRms.toStringAsFixed(4),
                          progress: (_rawRms * 4.0).clamp(0.0, 1.0),
                          color: const Color(0xFF34D399),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 3. Live Pitch Contour Graph
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF111827),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: CustomPaint(
                  painter: _PitchContourPainter(_pitchHistory),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // 4. Start / Stop Live Mic Button
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _isListening
                      ? const Color(0xFFEF4444)
                      : const Color(0xFF38BDF8),
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _toggleMic,
                icon: Icon(
                  _isListening ? Icons.stop_rounded : Icons.mic_rounded,
                ),
                label: Text(
                  _isListening ? 'Stop Microphone' : 'Start Live Microphone',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RawValueTile extends StatelessWidget {
  final String name;
  final String value;
  final double progress;
  final Color color;

  const _RawValueTile({
    required this.name,
    required this.value,
    required this.progress,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0F19),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: TextStyle(
              fontSize: 12,
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 15,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              backgroundColor: Colors.white10,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _CentsGauge extends StatelessWidget {
  final int cents;
  final bool active;
  final Color accentColor;

  const _CentsGauge({
    required this.cents,
    required this.active,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final alignmentX = active ? (cents / 50.0).clamp(-1.0, 1.0) : 0.0;
    return Column(
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            Container(
              height: 10,
              decoration: BoxDecoration(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
            Container(width: 2, height: 22, color: Colors.white54),
            AnimatedAlign(
              duration: const Duration(milliseconds: 60),
              alignment: Alignment(alignmentX, 0),
              child: Container(
                width: 16,
                height: 24,
                decoration: BoxDecoration(
                  color: accentColor,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('-50¢', style: TextStyle(fontSize: 11, color: Colors.white38)),
            Text('0¢', style: TextStyle(fontSize: 11, color: Colors.white54)),
            Text('+50¢', style: TextStyle(fontSize: 11, color: Colors.white38)),
          ],
        ),
      ],
    );
  }
}

class _PitchContourPainter extends CustomPainter {
  final List<double> history;
  _PitchContourPainter(this.history);

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = Colors.white10
      ..strokeWidth = 1;

    for (int i = 1; i <= 3; i++) {
      final y = size.height * (i / 4);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final linePaint = Paint()
      ..color = const Color(0xFF38BDF8)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path();
    bool started = false;
    final stepX = size.width / (history.length - 1);

    for (int i = 0; i < history.length; i++) {
      final hz = history[i];
      if (hz < 50.0) {
        started = false;
        continue;
      }
      final norm = ((math.log(hz / 65.41) / math.ln2) / 4.0).clamp(0.0, 1.0);
      final x = i * stepX;
      final y = size.height * (1.0 - norm);

      if (!started) {
        path.moveTo(x, y);
        started = true;
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, linePaint);
  }

  @override
  bool shouldRepaint(covariant _PitchContourPainter oldDelegate) => true;
}
