// Tests der Akkorderkennung mit synthetischen Klaviertönen.
//
// Die Testsignale bestehen aus Grundton plus abklingenden Obertönen
// (ähnlich einem Klavier), damit die Obertonunterdrückung wirklich
// gefordert ist.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:klavier_trainer/core/recognition/audio_input.dart';
import 'package:klavier_trainer/core/recognition/basic_pitch_postprocessor.dart';
import 'package:klavier_trainer/core/recognition/fft_chord_analyzer.dart';

const sr = 22050;
const n = 4096;

/// Klavierähnlicher Ton bzw. Akkord: jede Taste mit 6 Obertönen.
Float64List klavier(List<int> toene, {double lautstaerke = 0.2, int start = 0, double rauschen = 0}) {
  final rnd = math.Random(42);
  final out = Float64List(n);
  for (final m in toene) {
    final f0 = FftChordAnalyzer.frequenz(m);
    for (var h = 1; h <= 6; h++) {
      final f = f0 * h;
      if (f > sr / 2) break;
      final amp = lautstaerke / h; // Obertöne werden leiser
      for (var i = 0; i < n; i++) {
        out[i] += amp * math.sin(2 * math.pi * f * (i + start) / sr + h);
      }
    }
  }
  if (rauschen > 0) {
    for (var i = 0; i < n; i++) {
      out[i] += (rnd.nextDouble() * 2 - 1) * rauschen;
    }
  }
  return out;
}

void main() {
  group('FFT/Chroma-Akkorderkennung', () {
    final a = FftChordAnalyzer();

    test('Einzelton c\' ohne Obertöne als Fehltöne', () {
      expect(a.erkenneToene(a.tastenEnergie(klavier([60]))), {60});
    });

    test('Kammerton a\' (440 Hz)', () {
      expect(a.erkenneToene(a.tastenEnergie(klavier([69]))), {69});
    });

    test('C-Dur-Dreiklang c\'-e\'-g\'', () {
      expect(a.erkenneToene(a.tastenEnergie(klavier([60, 64, 67]))), {60, 64, 67});
    });

    test('Akkord über beide Hände: C + c\'-e\'-g\'-c\'\'', () {
      final erkannt = a.erkenneToene(a.tastenEnergie(klavier([48, 60, 64, 67, 72])));
      // Oktavverdopplungen sind schwierig (liegen auf Obertönen): Für die
      // 80-%-Regel reicht es, wenn die Mehrheit erkannt wird und nichts
      // Fremdes dazukommt.
      expect(erkannt.difference({48, 60, 64, 67, 72}), isEmpty);
      expect(erkannt.intersection({48, 60, 64, 67, 72}).length, greaterThanOrEqualTo(4));
    });

    test('Tiefe Basstöne C (C2) und G (G2) einzeln, Tonklasse stimmt', () {
      for (final m in [36, 43]) {
        final erkannt = a.erkenneToene(a.tastenEnergie(klavier([m], lautstaerke: 0.3)));
        expect(erkannt, isNotEmpty, reason: 'MIDI $m');
        // Im Bass genügt die richtige Tonklasse (Chroma-Vergleich).
        expect(erkannt.map((x) => x % 12).toSet(), {m % 12}, reason: 'MIDI $m: $erkannt');
      }
    });

    test('Mollakkord mit schwarzer Taste: a-c\'-e\' und f\'-as\'-c\'\'', () {
      expect(a.erkenneToene(a.tastenEnergie(klavier([57, 60, 64]))), {57, 60, 64});
      expect(a.erkenneToene(a.tastenEnergie(klavier([65, 68, 72]))), {65, 68, 72});
    });

    test('Chroma eines C-Dur-Akkords hat C, E und G als stärkste Klassen', () {
      final c = FftChordAnalyzer.chroma(a.tastenEnergie(klavier([60, 64, 67])));
      final staerkste = (List.generate(12, (i) => i)..sort((x, y) => c[y].compareTo(c[x]))).take(3).toSet();
      expect(staerkste, {0, 4, 7});
    });

    test('Stille und leises Rauschen ergeben keine Töne', () {
      expect(a.erkenneToene(a.tastenEnergie(Float64List(n))), isEmpty);
      expect(a.erkenneToene(a.tastenEnergie(klavier([], rauschen: 0.001))), isEmpty);
    });

    test('Akkord bleibt mit Hintergrundrauschen erkennbar', () {
      expect(a.erkenneToene(a.tastenEnergie(klavier([62, 66, 69], rauschen: 0.01))), {62, 66, 69});
    });

    test('Anschlagserkennung: neu, gehalten, Wiederanschlag', () {
      final b = FftChordAnalyzer();
      final f1 = b.analysiere(klavier([60, 64], lautstaerke: 0.2), Duration.zero);
      expect(f1.anschlaege, {60, 64});
      expect(f1.nurTonklassen, isTrue);
      // Gehalten und leicht abklingend: kein neuer Anschlag.
      final f2 = b.analysiere(klavier([60, 64], lautstaerke: 0.15, start: 512), const Duration(milliseconds: 23));
      expect(f2.klingend, {60, 64});
      expect(f2.anschlaege, isEmpty);
      // c' erneut kräftig angeschlagen.
      final f3 = b.analysiere(
          _plus(klavier([64], lautstaerke: 0.12, start: 1024), klavier([60], lautstaerke: 0.5, start: 1024)),
          const Duration(milliseconds: 46));
      expect(f3.anschlaege, contains(60));
      expect(f3.anschlaege, isNot(contains(64)));
    });
  });

  group('Basic-Pitch-Nachverarbeitung', () {
    List<List<double>> matrix() => List.generate(172, (_) => List.filled(88, 0.0));

    test('erkennt klingende Töne und Anschläge in den neuesten Frames', () {
      final note = matrix(), onset = matrix();
      // C-Dur-Akkord ab Frame 150, Onset-Spitze bei 152.
      for (final m in [60, 64, 67]) {
        for (var t = 150; t < 172; t++) {
          note[t][m - 21] = 0.8;
        }
        onset[151][m - 21] = 0.6;
        onset[152][m - 21] = 0.9;
        onset[153][m - 21] = 0.4;
      }
      // Alter Ton weit vorne darf nicht auftauchen.
      for (var t = 10; t < 40; t++) {
        note[t][50 - 21] = 0.9;
      }
      final r = BasicPitchPostprocessor().auswerten(note, onset, 30);
      expect(r.klingend, {60, 64, 67});
      expect(r.anschlaege, {60, 64, 67});
    });

    test('Onset ohne klingenden Ton wird verworfen, Randframes ignoriert', () {
      final note = matrix(), onset = matrix();
      onset[160][70 - 21] = 0.9; // Fehlalarm
      for (var t = 168; t < 172; t++) {
        note[t][72 - 21] = 0.9; // nur im Randbereich
      }
      final r = BasicPitchPostprocessor().auswerten(note, onset, 20);
      expect(r.anschlaege, isEmpty);
      expect(r.klingend, isEmpty);
    });
  });

  group('Audio-Hilfen', () {
    test('PCM16 → Float', () {
      final bytes = Uint8List.fromList([0x00, 0x40, 0x00, 0xC0, 0xFF, 0x7F]);
      final f = pcm16ZuFloat(bytes);
      expect(f[0], closeTo(0.5, 1e-4));
      expect(f[1], closeTo(-0.5, 1e-4));
      expect(f[2], closeTo(1.0, 1e-3));
    });

    test('Ringpuffer liefert die neuesten Samples in richtiger Reihenfolge', () {
      final r = RingPuffer(5);
      r.schreibe(Float64List.fromList([1, 2, 3]));
      expect(r.letzte(5), [0, 0, 1, 2, 3]); // fehlende = Stille
      r.schreibe(Float64List.fromList([4, 5, 6, 7]));
      expect(r.letzte(5), [3, 4, 5, 6, 7]);
      expect(r.letzte(2), [6, 7]);
      expect(r.gesamt, 7);
    });
  });
}

Float64List _plus(Float64List a, Float64List b) =>
    Float64List.fromList([for (var i = 0; i < a.length; i++) a[i] + b[i]]);
