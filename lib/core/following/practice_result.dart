// Ergebnisse einzelner Schritte und eines ganzen Durchgangs.

import 'tempo_tracker.dart';

/// Bewertung eines Schritts (Akkord/Einzelton).
class SchrittErgebnis {
  final int schrittIndex;
  final int taktIndex;
  final double beat;

  /// Richtig gespielte Töne (grün).
  final Set<int> richtig;

  /// Nicht gespielte Töne (gelb = verpasst).
  final Set<int> fehlend;

  /// Gespielte, aber nicht erwartete Töne (rot).
  final Set<int> falsch;

  /// true, wenn die Akkord-Schwelle erreicht wurde.
  final bool erfuellt;

  const SchrittErgebnis({
    required this.schrittIndex,
    required this.taktIndex,
    required this.beat,
    required this.richtig,
    required this.fehlend,
    required this.falsch,
    required this.erfuellt,
  });

  int get fehler => fehlend.length + falsch.length;

  /// Farben für das Notenblatt (MIDI → Hex-Farbe).
  /// Fehlende Töne sind gelb (verpasst) – oder rot, wenn an dieser Stelle
  /// stattdessen falsche Töne gespielt wurden ("vergriffen").
  Map<String, String> farben() => {
        for (final m in richtig) '$m': Farben.richtig,
        for (final m in fehlend) '$m': falsch.isEmpty ? Farben.verpasst : Farben.falsch,
      };
}

/// Farben als Hex-Strings für WebView und Flutter.
class Farben {
  static const richtig = '#2E7D32';
  static const falsch = '#D32F2F';
  static const verpasst = '#F9A825';
  static const erwartet = '#1E88E5';
}

/// Auswertung eines kompletten Durchgangs.
class DurchgangsErgebnis {
  final List<SchrittErgebnis> schritte;
  final List<TempoPunkt> tempoVerlauf;
  final double durchschnittBpm;
  final double tempoFaktor;

  /// Taktnummern (wie im Notenblatt) je Takt-Index.
  final List<int> taktNummern;

  const DurchgangsErgebnis({
    required this.schritte,
    required this.tempoVerlauf,
    required this.durchschnittBpm,
    required this.tempoFaktor,
    required this.taktNummern,
  });

  int get erwarteteToene =>
      schritte.fold(0, (s, x) => s + x.richtig.length + x.fehlend.length);

  int get richtigeToene => schritte.fold(0, (s, x) => s + x.richtig.length);

  int get falscheToene => schritte.fold(0, (s, x) => s + x.falsch.length);

  int get verpassteToene => schritte.fold(0, (s, x) => s + x.fehlend.length);

  /// Trefferquote: richtige / erwartete Töne, falsche Töne als Abzug.
  double get trefferquote {
    final basis = erwarteteToene + falscheToene;
    return basis == 0 ? 0 : richtigeToene / basis;
  }

  /// Fehler pro Takt-Index.
  Map<int, int> get fehlerProTakt {
    final m = <int, int>{};
    for (final s in schritte) {
      if (s.fehler > 0) m[s.taktIndex] = (m[s.taktIndex] ?? 0) + s.fehler;
    }
    return m;
  }

  /// Die schwierigsten Takte (Taktnummern), meiste Fehler zuerst.
  List<int> schwierigsteTakte({int anzahl = 3}) {
    final eintraege = fehlerProTakt.entries.toList()
      ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
    return [
      for (final e in eintraege.take(anzahl))
        e.key < taktNummern.length ? taktNummern[e.key] : e.key + 1,
    ];
  }
}
