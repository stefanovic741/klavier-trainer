// Gemeinsame Schnittstelle aller Ton-Erkenner (Basic Pitch, FFT/Chroma,
// später MIDI-Keyboard). Der Score Follower kennt nur diese Klassen und
// ist dadurch unabhängig von der Erkennungsmethode.

import 'dart:async';

/// Ergebnis eines Analyse-Schritts.
class DetectionFrame {
  /// Zeitpunkt des Frames relativ zum Start der Aufnahme.
  final Duration zeit;

  /// Aktuell klingende Töne (MIDI-Nummern).
  final Set<int> klingend;

  /// Töne, die in diesem Frame neu angeschlagen wurden.
  final Set<int> anschlaege;

  /// true, wenn der Erkenner nur Tonklassen zuverlässig liefert
  /// (Chroma-Modus): dann wird oktavunabhängig verglichen.
  final bool nurTonklassen;

  const DetectionFrame({
    required this.zeit,
    required this.klingend,
    required this.anschlaege,
    this.nurTonklassen = false,
  });

  static const leer = DetectionFrame(zeit: Duration.zero, klingend: {}, anschlaege: {});
}

/// Verfügbare Erkennungsmethoden.
enum DetectorTyp {
  basicPitch,
  fftChroma;

  String get bezeichnung => switch (this) {
        DetectorTyp.basicPitch => 'Basic Pitch (KI, genauer)',
        DetectorTyp.fftChroma => 'FFT/Chroma (schneller, robuster)',
      };
}

/// Abstrakter Ton-Erkenner.
abstract class NoteDetector {
  /// Startet die Erkennung (z. B. Mikrofon an).
  Future<void> start();

  /// Stoppt die Erkennung und gibt Ressourcen frei.
  Future<void> stop();

  /// Laufende Ergebnisse.
  Stream<DetectionFrame> get frames;

  /// Kurzer Name für die Anzeige.
  String get name;

  /// Aktuelle Zeit seit [start] – dieselbe Zeitbasis wie [DetectionFrame.zeit].
  Duration get zeit;

  /// Gibt alle Ressourcen frei (danach nicht mehr verwendbar).
  Future<void> dispose();
}
