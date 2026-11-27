// Misst das gespielte Tempo aus den Zeitpunkten richtig gespielter Schritte.
//
// BPM = 60 · (Abstand in Vierteln) / (Abstand in Sekunden), geglättet mit
// einem exponentiellen Mittelwert. Lange Pausen (z. B. Nachdenken im
// Warte-Modus) werden ignoriert, damit sie das Tempo nicht verfälschen.

class TempoPunkt {
  final double beat;
  final double bpm;
  const TempoPunkt(this.beat, this.bpm);
}

class TempoTracker {
  /// Glättung: 0 = keine Anpassung, 1 = nur letzter Wert.
  final double glaettung;

  /// Plausibler Bereich für einzelne Messungen.
  final double minBpm;
  final double maxBpm;

  double? _letzterBeat;
  Duration? _letzteZeit;
  double? _bpm;
  final List<TempoPunkt> verlauf = [];

  TempoTracker({this.glaettung = 0.35, this.minBpm = 15, this.maxBpm = 320});

  /// Aktuelles (geglättetes) Tempo oder null, solange noch nichts messbar ist.
  double? get bpm => _bpm;

  /// Meldet einen richtig gespielten Schritt.
  void schritt(double beat, Duration zeit) {
    final lb = _letzterBeat, lz = _letzteZeit;
    _letzterBeat = beat;
    _letzteZeit = zeit;
    if (lb == null || lz == null) return;
    final dBeat = beat - lb;
    final dSek = (zeit - lz).inMicroseconds / 1e6;
    if (dBeat <= 0 || dSek <= 0.03) return;
    final messung = 60 * dBeat / dSek;
    if (messung < minBpm || messung > maxBpm) return; // Pause oder Fehlmessung
    _bpm = _bpm == null ? messung : _bpm! + glaettung * (messung - _bpm!);
    verlauf.add(TempoPunkt(beat, _bpm!));
  }

  /// Durchschnitt aller Messungen (0, wenn keine).
  double get durchschnitt => verlauf.isEmpty
      ? 0
      : verlauf.map((p) => p.bpm).reduce((a, b) => a + b) / verlauf.length;

  /// Nach einer Unterbrechung (Schleifenstart) keine Brücke über die Lücke.
  void unterbrechung() {
    _letzterBeat = null;
    _letzteZeit = null;
  }

  void zuruecksetzen() {
    unterbrechung();
    _bpm = null;
    verlauf.clear();
  }
}
