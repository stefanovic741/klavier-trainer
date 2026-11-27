// Internes Notenmodell des Klavier-Trainers.
//
// Egal ob ein Stück aus MusicXML oder MIDI kommt: Beides wird in dieses
// Modell übersetzt. Score Following, Hand-Filter, Schleifen und Auswertung
// arbeiten ausschließlich darauf.
//
// Zeitangaben sind in Vierteln ("Beats") ab Stückbeginn angegeben.

/// Welche Hand eine Note spielt. Abgeleitet aus dem Notensystem:
/// System 1 (Violinschlüssel) = rechts, System 2 (Bassschlüssel) = links.
enum Hand { rechts, links }

/// Auswahl, welche Hand bzw. Hände geübt werden.
enum HandSelection {
  beide,
  rechts,
  links;

  /// Prüft, ob eine Note dieser Hand in der aktuellen Auswahl erwartet wird.
  bool umfasst(Hand hand) => switch (this) {
        HandSelection.beide => true,
        HandSelection.rechts => hand == Hand.rechts,
        HandSelection.links => hand == Hand.links,
      };

  String get bezeichnung => switch (this) {
        HandSelection.beide => 'Beide Hände',
        HandSelection.rechts => 'Rechte Hand',
        HandSelection.links => 'Linke Hand',
      };
}

/// Eine einzelne Note im Stück.
class ScoreNote {
  /// MIDI-Tonhöhe (60 = c', 21 = A0, 108 = c'''''').
  final int midi;

  /// Einsatzzeit in Vierteln ab Stückbeginn.
  final double beat;

  /// Dauer in Vierteln.
  final double duration;

  /// Index des Takts (0-basiert), in dem die Note beginnt.
  final int measureIndex;

  /// Hand, die die Note spielt.
  final Hand hand;

  const ScoreNote({
    required this.midi,
    required this.beat,
    required this.duration,
    required this.measureIndex,
    required this.hand,
  });

  @override
  String toString() =>
      'ScoreNote(midi: $midi, beat: $beat, dur: $duration, takt: $measureIndex, $hand)';
}

/// Ein "Schritt" im Stück: alle Noten, die gleichzeitig angeschlagen werden
/// (ein Einzelton oder ein Akkord, beide Hände zusammen). Der Cursor springt
/// von Schritt zu Schritt.
class ScoreStep {
  final double beat;
  final int measureIndex;
  final List<ScoreNote> notes;

  const ScoreStep({
    required this.beat,
    required this.measureIndex,
    required this.notes,
  });

  /// Tonhöhen, die bei der gegebenen Hand-Auswahl erwartet werden.
  Set<int> erwarteteToene(HandSelection auswahl) => {
        for (final n in notes)
          if (auswahl.umfasst(n.hand)) n.midi,
      };
}

/// Ein Takt mit Startzeit und Länge (beides in Vierteln).
class Measure {
  /// Taktnummer, wie sie im Notenblatt steht (Auftakt oft 0).
  final int number;
  final double startBeat;
  final double lengthBeats;

  const Measure({
    required this.number,
    required this.startBeat,
    required this.lengthBeats,
  });

  double get endBeat => startBeat + lengthBeats;
}

/// Ein komplettes, importiertes Stück.
class Score {
  final String title;
  final List<Measure> measures;
  final List<ScoreNote> notes;

  /// Tempo aus der Datei (Viertel pro Minute), sonst 90.
  final double bpm;

  /// MusicXML-Text für die Darstellung mit OpenSheetMusicDisplay.
  final String musicXml;

  /// Nach Einsatzzeit gruppierte Noten, wird einmalig berechnet.
  late final List<ScoreStep> steps = _bildeSchritte(notes);

  Score({
    required this.title,
    required this.measures,
    required this.notes,
    required this.bpm,
    required this.musicXml,
  });

  /// Gruppiert Noten mit (nahezu) gleicher Einsatzzeit zu Schritten.
  static List<ScoreStep> _bildeSchritte(List<ScoreNote> notes) {
    final sortiert = [...notes]
      ..sort((a, b) {
        final c = a.beat.compareTo(b.beat);
        return c != 0 ? c : a.midi.compareTo(b.midi);
      });
    final schritte = <ScoreStep>[];
    var aktuell = <ScoreNote>[];
    double? startBeat;
    for (final n in sortiert) {
      // Kleine Toleranz für Rundungsfehler bei Triolen usw.
      if (startBeat == null || (n.beat - startBeat).abs() > 1e-4) {
        if (aktuell.isNotEmpty) {
          schritte.add(ScoreStep(
              beat: startBeat!,
              measureIndex: aktuell.first.measureIndex,
              notes: aktuell));
        }
        aktuell = [n];
        startBeat = n.beat;
      } else {
        // Doppelte Tonhöhe (z. B. beide Hände gleiche Taste) nur einmal.
        if (!aktuell.any((x) => x.midi == n.midi)) aktuell.add(n);
      }
    }
    if (aktuell.isNotEmpty) {
      schritte.add(ScoreStep(
          beat: startBeat!,
          measureIndex: aktuell.first.measureIndex,
          notes: aktuell));
    }
    return schritte;
  }

  /// Index des Takts, der den gegebenen Beat enthält.
  int taktFuerBeat(double beat) {
    for (var i = measures.length - 1; i >= 0; i--) {
      if (beat >= measures[i].startBeat - 1e-6) return i;
    }
    return 0;
  }

  /// Tiefste und höchste Tonhöhe (für die Klaviatur-Ansicht).
  (int, int) get tonumfang {
    if (notes.isEmpty) return (48, 84);
    var lo = 127, hi = 0;
    for (final n in notes) {
      if (n.midi < lo) lo = n.midi;
      if (n.midi > hi) hi = n.midi;
    }
    return (lo, hi);
  }
}

/// Ausnahme bei fehlerhaften oder nicht unterstützten Dateien.
class ImportException implements Exception {
  final String message;
  const ImportException(this.message);
  @override
  String toString() => 'ImportException: $message';
}
