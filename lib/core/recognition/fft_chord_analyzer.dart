// FFT-/Chroma-basierte Akkorderkennung (Fallback ohne KI-Modell).
//
// Ablauf pro Analysefenster:
// 1. Hann-Fenster und FFT (4096 Punkte bei 22 050 Hz ≈ 186 ms Fenster,
//    neue Analyse alle 512 Samples ≈ 23 ms → geringe Latenz).
// 2. Für jede Klaviertaste (MIDI 21–108) die Energie im Bereich ±40 Cent
//    um die Grundfrequenz bestimmen.
// 3. Obertöne unterdrücken: Von unten nach oben wird jeder erkannte Ton
//    akzeptiert und die erwartete Energie seiner Obertöne (Oktave, Quinte
//    darüber, Doppeloktave …) von den höheren Tönen abgezogen. So wird aus
//    einem einzelnen c' nicht fälschlich ein C-Dur-Akkord.
// 4. Anschläge erkennen: Ein Ton gilt als neu angeschlagen, wenn er neu
//    erklingt oder seine Energie sprunghaft steigt (Wiederholung).
//
// Grenze: Unterhalb von etwa C2 liegen Halbtöne enger als die
// Frequenzauflösung. Dort hilft der Chroma-Vergleich (oktavunabhängig).

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fftea/fftea.dart';

import 'detection.dart';

class FftChordAnalyzer {
  final int sampleRate;
  final int fensterGroesse;

  /// Mindestabstand zur lautesten Taste (relativ), damit ein Ton zählt.
  final double relativeSchwelle;

  /// Absolute Mindestenergie (unterdrückt Rauschen in Stille).
  final double absoluteSchwelle;

  /// Faktor, um den die Energie steigen muss, damit ein Wiederanschlag zählt.
  final double anschlagFaktor;

  late final FFT _fft = FFT(fensterGroesse);
  late final Float64List _hann = Float64List.fromList(
      List.generate(fensterGroesse, (i) => 0.5 - 0.5 * math.cos(2 * math.pi * i / (fensterGroesse - 1))));

  /// Pro Taste: [unterer Bin, oberer Bin] für die Energiesuche. Jeder Bin
  /// gehört genau zu der Taste, deren Frequenz ihm am nächsten liegt –
  /// so können sich Nachbartasten im Bass keinen Spitzenwert teilen.
  /// (-1, -1) = die Taste hat keinen eigenen Bin (sehr tiefe Töne).
  late final List<(int, int)> _binBereiche = _berechneBereiche();

  final Float64List _vorherigeEnergie = Float64List(88);
  Set<int> _vorherKlingend = {};

  FftChordAnalyzer({
    this.sampleRate = 22050,
    this.fensterGroesse = 4096,
    this.relativeSchwelle = 0.12,
    // Ein Sinus der Amplitude A ergibt mit Hann-Fenster etwa A·N/4.
    // 2.0 entspricht damit ca. −54 dBFS.
    this.absoluteSchwelle = 2.0,
    this.anschlagFaktor = 1.8,
  });

  static double frequenz(int midi) => 440.0 * math.pow(2, (midi - 69) / 12);

  List<(int, int)> _berechneBereiche() {
    final binBreite = sampleRate / fensterGroesse;
    final lo = List<int>.filled(88, -1), hi = List<int>.filled(88, -1);
    final maxBin = fensterGroesse ~/ 2;
    for (var b = 1; b <= maxBin; b++) {
      final f = b * binBreite;
      final midi = (69 + 12 * math.log(f / 440) / math.ln2).round();
      if (midi < 21 || midi > 108) continue;
      final k = midi - 21;
      // Nur Bins innerhalb ±40 Cent um die Grundfrequenz zählen.
      final cent = 1200 * math.log(f / frequenz(midi)) / math.ln2;
      if (cent.abs() > 40 && !_istNaechsterBin(b, midi, binBreite)) continue;
      if (lo[k] < 0) lo[k] = b;
      hi[k] = b;
    }
    return [for (var k = 0; k < 88; k++) (lo[k], hi[k])];
  }

  /// true, wenn [bin] der Bin ist, der der Grundfrequenz am nächsten liegt.
  static bool _istNaechsterBin(int bin, int midi, double binBreite) =>
      (frequenz(midi) / binBreite).round() == bin;

  /// Linear interpolierter Betrag an einer beliebigen Frequenz.
  double _interpoliert(Float64List spektrum, double f) {
    final pos = f / (sampleRate / fensterGroesse);
    final i = pos.floor();
    if (i + 1 >= spektrum.length) return 0;
    final t = pos - i;
    return spektrum[i] * (1 - t) + spektrum[i + 1] * t;
  }

  /// Gewichte für die Obertonunterdrückung: (Halbtonabstand, Anteil).
  /// Anteile sind bewusst etwas großzügig, ein Klavierton hat kräftige
  /// Obertöne.
  static const _obertoene = [(12, 0.9), (19, 0.7), (24, 0.6), (28, 0.45), (31, 0.4), (36, 0.3)];

  /// Energie pro Taste (Index 0 = MIDI 21).
  Float64List tastenEnergie(Float64List samples) {
    assert(samples.length == fensterGroesse);
    final fenster = Float64List(fensterGroesse);
    for (var i = 0; i < fensterGroesse; i++) {
      fenster[i] = samples[i] * _hann[i];
    }
    final spektrum = _fft.realFft(fenster).discardConjugates().magnitudes();
    final energie = Float64List(88);
    for (var k = 0; k < 88; k++) {
      final (lo, hi) = _binBereiche[k];
      if (lo < 0) {
        // Kein eigener Bin: Wert direkt an der Grundfrequenz schätzen.
        energie[k] = _interpoliert(spektrum, frequenz(k + 21));
        continue;
      }
      var maxWert = 0.0;
      for (var b = lo; b <= hi && b < spektrum.length; b++) {
        if (spektrum[b] > maxWert) maxWert = spektrum[b];
      }
      energie[k] = maxWert;
    }
    return energie;
  }

  /// Bestimmt die klingenden Töne aus der Tastenenergie (mit
  /// Obertonunterdrückung).
  Set<int> erkenneToene(Float64List energie) {
    var maxE = 0.0;
    for (final e in energie) {
      if (e > maxE) maxE = e;
    }
    if (maxE < absoluteSchwelle) return {};
    final schwelle = math.max(absoluteSchwelle, maxE * relativeSchwelle);
    final rest = Float64List.fromList(energie);
    final toene = <int>{};
    for (var k = 0; k < 88; k++) {
      if (rest[k] < schwelle) continue;
      // Lokales Maximum gegenüber den Nachbartasten im ROHEN Spektrum:
      // So wird das seitliche Leck eines (bereits abgezogenen) Obertons
      // nicht fälschlich zum eigenen Ton.
      final links = k > 0 ? energie[k - 1] : 0.0;
      final rechts = k < 87 ? energie[k + 1] : 0.0;
      if (energie[k] < links || energie[k] < rechts) continue;
      toene.add(k + 21);
      for (final (abstand, anteil) in _obertoene) {
        final h = k + abstand;
        if (h < 88) rest[h] = math.max(0, rest[h] - energie[k] * anteil);
      }
    }
    return toene;
  }

  /// Vollständige Analyse eines Fensters inkl. Anschlagserkennung.
  DetectionFrame analysiere(Float64List samples, Duration zeit) {
    final energie = tastenEnergie(samples);
    final klingend = erkenneToene(energie);
    final anschlaege = <int>{};
    for (final m in klingend) {
      final k = m - 21;
      final neu = !_vorherKlingend.contains(m);
      final sprung = energie[k] > _vorherigeEnergie[k] * anschlagFaktor;
      if (neu || sprung) anschlaege.add(m);
    }
    _vorherigeEnergie.setAll(0, energie);
    _vorherKlingend = klingend;
    return DetectionFrame(
      zeit: zeit,
      klingend: klingend,
      anschlaege: anschlaege,
      nurTonklassen: true,
    );
  }

  /// Chroma-Vektor (12 Tonklassen, normiert auf Maximum 1).
  static List<double> chroma(Float64List energie) {
    final c = List<double>.filled(12, 0);
    for (var k = 0; k < 88; k++) {
      c[(k + 21) % 12] += energie[k];
    }
    final maxC = c.reduce(math.max);
    return maxC == 0 ? c : [for (final x in c) x / maxC];
  }

  void zuruecksetzen() {
    _vorherigeEnergie.fillRange(0, 88, 0);
    _vorherKlingend = {};
  }
}
