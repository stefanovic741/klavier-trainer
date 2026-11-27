// Live-Erkenner, die das Mikrofon auswerten.

import 'dart:async';
import 'dart:typed_data';

import 'package:tflite_flutter/tflite_flutter.dart';

import 'audio_input.dart';
import 'basic_pitch_postprocessor.dart';
import 'detection.dart';
import 'fft_chord_analyzer.dart';

/// FFT-/Chroma-Erkennung: sehr geringe Latenz (~23 ms Raster), läuft
/// überall ohne KI-Modell.
class FftMicDetector implements NoteDetector {
  static const hop = 512;

  final AudioInput _audio = AudioInput();
  final FftChordAnalyzer _analyzer = FftChordAnalyzer(sampleRate: AudioInput.sampleRate);
  final RingPuffer _puffer = RingPuffer(8192);
  final _out = StreamController<DetectionFrame>.broadcast();
  StreamSubscription<Float64List>? _sub;
  final Stopwatch _uhr = Stopwatch();
  int _seitAnalyse = 0;
  late final Float64List _fenster = Float64List(_analyzer.fensterGroesse);

  @override
  String get name => 'FFT/Chroma';

  @override
  Stream<DetectionFrame> get frames => _out.stream;

  @override
  Future<void> start() async {
    _analyzer.zuruecksetzen();
    _uhr
      ..reset()
      ..start();
    _sub = _audio.bloecke.listen((block) {
      _puffer.schreibe(block);
      _seitAnalyse += block.length;
      // Bei großen Blöcken nur einmal analysieren (Latenz vor Vollständigkeit).
      if (_seitAnalyse >= hop) {
        _seitAnalyse = 0;
        _puffer.letzte(_fenster.length, _fenster);
        _out.add(_analyzer.analysiere(_fenster, _uhr.elapsed));
      }
    });
    await _audio.start();
  }

  @override
  Future<void> stop() async {
    await _sub?.cancel();
    await _audio.stop();
    _uhr.stop();
  }

  @override
  Duration get zeit => _uhr.elapsed;

  @override
  Future<void> dispose() async {
    await stop();
    await _audio.dispose();
    await _out.close();
  }
}

/// Basic Pitch (Spotify, Apache-2.0) als TensorFlow-Lite-Modell auf dem
/// Gerät. Polyphon und genauer als FFT, aber mit höherer Latenz
/// (~150–250 ms). Die Inferenz läuft in einem eigenen Isolate, damit die
/// Oberfläche flüssig bleibt. Ist das Modell gerade beschäftigt, wird ein
/// Durchlauf übersprungen statt sich aufzustauen.
class BasicPitchMicDetector implements NoteDetector {
  static const modellAsset = 'assets/models/basic_pitch.tflite';

  /// Neue Inferenz alle ~93 ms.
  static const hop = 2048;

  final AudioInput _audio = AudioInput();
  final BasicPitchPostprocessor _post;
  final RingPuffer _puffer = RingPuffer(BasicPitchPostprocessor.fensterSamples * 2);
  final _out = StreamController<DetectionFrame>.broadcast();
  final Stopwatch _uhr = Stopwatch();

  Interpreter? _interpreter;
  IsolateInterpreter? _isolate;
  StreamSubscription<Float64List>? _sub;
  int _seitInferenz = 0;
  bool _beschaeftigt = false;
  Set<int> _vorherKlingend = {};

  // Indizes der Ausgänge (über die Tensornamen bestimmt).
  int _noteIdx = 1, _onsetIdx = 2, _contourIdx = 0;

  BasicPitchMicDetector({BasicPitchPostprocessor? post})
      : _post = post ?? BasicPitchPostprocessor();

  @override
  String get name => 'Basic Pitch';

  @override
  Stream<DetectionFrame> get frames => _out.stream;

  /// Lädt das Modell. Wirft eine Ausnahme, wenn TFLite auf dem Gerät nicht
  /// funktioniert – dann wechselt die App auf den FFT-Fallback.
  Future<void> laden() async {
    if (_interpreter != null) return;
    final options = InterpreterOptions()..threads = 2;
    final interpreter = await Interpreter.fromAsset(modellAsset, options: options);
    final ausgaenge = interpreter.getOutputTensors();
    // Im Modell: StatefulPartitionedCall:0 = contour, :1 = note, :2 = onset.
    for (var i = 0; i < ausgaenge.length; i++) {
      final name = ausgaenge[i].name;
      final letzteDim = ausgaenge[i].shape.last;
      if (letzteDim == 264) {
        _contourIdx = i;
      } else if (name.endsWith(':1') || name.contains('note')) {
        _noteIdx = i;
      } else if (name.endsWith(':2') || name.contains('onset')) {
        _onsetIdx = i;
      }
    }
    _interpreter = interpreter;
    _isolate = await IsolateInterpreter.create(address: interpreter.address);
  }

  @override
  Future<void> start() async {
    await laden();
    _uhr
      ..reset()
      ..start();
    _vorherKlingend = {};
    _sub = _audio.bloecke.listen((block) {
      _puffer.schreibe(block);
      _seitInferenz += block.length;
      if (_seitInferenz >= hop && !_beschaeftigt) {
        final neueFrames = (_seitInferenz / 256).ceil();
        _seitInferenz = 0;
        _inferenz(neueFrames);
      }
    });
    await _audio.start();
  }

  Future<void> _inferenz(int neueFrames) async {
    _beschaeftigt = true;
    // Die ausgewerteten Frames liegen in der Vergangenheit: Randframes plus
    // die Hälfte der neuen Frames (je ≈ 11,6 ms). Diese Verzögerung wird
    // vom Zeitstempel abgezogen, damit der Mitlauf-Modus fair bewertet.
    final verzoegerungMs = ((_post.randFrames + neueFrames / 2) * 1000 / BasicPitchPostprocessor.fps).round();
    final jetzt = _uhr.elapsed - Duration(milliseconds: verzoegerungMs);
    final zeit = jetzt.isNegative ? Duration.zero : jetzt;
    try {
      final samples = _puffer.letzte(BasicPitchPostprocessor.fensterSamples);
      final input = [
        [for (final s in samples) [s]],
      ];
      List<List<List<double>>> matrix(int breite) => [
            List.generate(BasicPitchPostprocessor.frames, (_) => List.filled(breite, 0.0)),
          ];
      final outputs = <int, Object>{
        _contourIdx: matrix(264),
        _noteIdx: matrix(88),
        _onsetIdx: matrix(88),
      };
      await _isolate!.runForMultipleInputs([input], outputs);
      final note = (outputs[_noteIdx]! as List<List<List<double>>>)[0];
      final onset = (outputs[_onsetIdx]! as List<List<List<double>>>)[0];
      final r = _post.auswerten(note, onset, neueFrames);
      // Neu klingende Töne ohne erkannten Onset trotzdem als Anschlag werten.
      final anschlaege = {...r.anschlaege, ...r.klingend.difference(_vorherKlingend)};
      _vorherKlingend = r.klingend;
      if (!_out.isClosed) {
        _out.add(DetectionFrame(zeit: zeit, klingend: r.klingend, anschlaege: anschlaege));
      }
    } finally {
      _beschaeftigt = false;
    }
  }

  @override
  Future<void> stop() async {
    await _sub?.cancel();
    await _audio.stop();
    _uhr.stop();
  }

  @override
  Duration get zeit => _uhr.elapsed;

  @override
  Future<void> dispose() async {
    await stop();
    await _isolate?.close();
    _interpreter?.close();
    await _audio.dispose();
    await _out.close();
  }
}
