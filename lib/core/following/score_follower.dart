// Score Following: verfolgt die Position im Stück anhand der erkannten Töne.
//
// Modus "Warten": Der Cursor bleibt stehen, bis der aktuelle Akkord
//   (mindestens Schwelle, z. B. 80 %) gespielt wurde. Danach geht es weiter.
// Modus "Mitlaufen": Der Cursor läuft im eingestellten Tempo weiter. Jeder
//   Schritt hat ein Zeitfenster; was darin gespielt wird, wird bewertet.
//
// Die Klasse ist frei von Flutter, Audio und Uhr: Zeit wird von außen
// übergeben ([verarbeite], [tick]). Dadurch ist sie vollständig testbar.

import '../models/score.dart';
import '../recognition/detection.dart';
import 'note_matcher.dart';
import 'practice_result.dart';
import 'tempo_tracker.dart';

enum FolgeModus {
  warten,
  mitlaufen;

  String get bezeichnung => switch (this) {
        FolgeModus.warten => 'Warten',
        FolgeModus.mitlaufen => 'Mitlaufen',
      };
}

/// Tempostufen für das Schleifen-Üben, z. B. 60 % → 80 % → 100 %.
class TempoStufen {
  final List<double> stufen;

  /// Ab dieser Trefferquote wird zur nächsten Stufe gewechselt.
  final double aufstiegsQuote;
  int _index;

  TempoStufen({this.stufen = const [0.6, 0.8, 1.0], this.aufstiegsQuote = 0.9, int startIndex = 0})
      : assert(stufen.isNotEmpty),
        _index = startIndex.clamp(0, stufen.length - 1);

  double get faktor => stufen[_index];
  int get index => _index;
  bool get istLetzte => _index == stufen.length - 1;

  /// Nach einem Durchgang: bei genügend Treffern eine Stufe höher.
  /// Gibt true zurück, wenn gewechselt wurde.
  bool nachDurchgang(double trefferquote) {
    if (trefferquote + 1e-9 >= aufstiegsQuote && !istLetzte) {
      _index++;
      return true;
    }
    return false;
  }

  void zuruecksetzen() => _index = 0;
}

/// Einstellungen eines Übungsdurchgangs.
class FolgeEinstellungen {
  final FolgeModus modus;
  final HandSelection haende;

  /// Takt-Indizes (inklusive) für das Üben eines Ausschnitts.
  final int? vonTakt;
  final int? bisTakt;

  /// Grundtempo in BPM (Viertel) für den Mitlauf-Modus.
  final double grundBpm;

  /// Toleranz für zu frühe Anschläge im Mitlauf-Modus (Sekunden).
  final double vorlaufSekunden;

  const FolgeEinstellungen({
    this.modus = FolgeModus.warten,
    this.haende = HandSelection.beide,
    this.vonTakt,
    this.bisTakt,
    this.grundBpm = 90,
    this.vorlaufSekunden = 0.15,
  });
}

/// Ein Schritt in der gefilterten Übungsfolge.
class _UebSchritt {
  final int index; // Index in score.steps
  final ScoreStep step;
  final Set<int> erwartet;
  _UebSchritt(this.index, this.step, this.erwartet);
}

class ScoreFollower {
  final Score score;
  final FolgeEinstellungen einstellungen;
  final NoteMatcher matcher;

  /// Aktueller Tempofaktor (z. B. 0.6) – kann zwischen Durchgängen geändert
  /// werden (Tempostufen).
  double tempoFaktor;

  /// Wird bei jedem abgeschlossenen Schritt aufgerufen.
  void Function(SchrittErgebnis)? beiSchritt;

  /// Wird aufgerufen, wenn sich der Cursor bewegt (Index in score.steps).
  void Function(int schrittIndex)? beiCursor;

  late final List<_UebSchritt> _folge;
  final TempoTracker tempo = TempoTracker();
  final List<SchrittErgebnis> _ergebnisse = [];

  int _pos = 0;
  bool _fertig = false;

  // Warte-Modus: gesammelte Töne für den aktuellen Schritt.
  final Set<int> _gesammelt = {};
  final Set<int> _falschGesammelt = {};
  bool _nurTonklassen = false;

  // Mitlauf-Modus: Startzeit des Durchgangs und ob für den aktuellen
  // Schritt schon ein Tempo-Messpunkt gesetzt wurde.
  Duration? _startZeit;
  bool _tempoGemessen = false;

  ScoreFollower({
    required this.score,
    this.einstellungen = const FolgeEinstellungen(),
    this.matcher = const NoteMatcher(),
    this.tempoFaktor = 1.0,
  }) {
    final von = einstellungen.vonTakt ?? 0;
    final bis = einstellungen.bisTakt ?? (score.measures.length - 1);
    _folge = [
      for (var i = 0; i < score.steps.length; i++)
        if (score.steps[i].measureIndex >= von && score.steps[i].measureIndex <= bis)
          if (score.steps[i].erwarteteToene(einstellungen.haende) case final e when e.isNotEmpty)
            _UebSchritt(i, score.steps[i], e),
    ];
  }

  bool get fertig => _fertig;
  bool get istLeer => _folge.isEmpty;
  int get anzahlSchritte => _folge.length;
  int get position => _pos;

  /// Index in score.steps des aktuellen Schritts (oder null am Ende).
  int? get aktuellerSchrittIndex => _pos < _folge.length ? _folge[_pos].index : null;

  /// Erwartete Töne des aktuellen Schritts (für die Klaviatur).
  Set<int> get erwartet => _pos < _folge.length ? _folge[_pos].erwartet : const {};

  List<SchrittErgebnis> get ergebnisse => List.unmodifiable(_ergebnisse);

  /// Tempo des Mitlauf-Modus in BPM.
  double get zielBpm => einstellungen.grundBpm * tempoFaktor;

  /// Beat des ersten geübten Schritts.
  double get startBeat => _folge.isEmpty ? 0 : _folge.first.step.beat;

  /// Mitlauf-Modus: Position im Stück (in Beats) zum Zeitpunkt [zeit].
  /// Vor dem Start (Einzählzeit) liegt sie vor [startBeat], dadurch fallen
  /// die Noten in der Animation schon vorher ins Bild.
  double beatZurZeit(Duration zeit) {
    final start = _startZeit ?? Duration.zero;
    return startBeat + (zeit - start).inMicroseconds / 1e6 * zielBpm / 60;
  }

  /// Startet den Durchgang zum Zeitpunkt [zeit]. Im Mitlauf-Modus darf
  /// [zeit] in der Zukunft liegen (Einzählzeit): Töne davor werden ignoriert.
  void starte(Duration zeit) {
    _pos = 0;
    _fertig = _folge.isEmpty;
    _ergebnisse.clear();
    _gesammelt.clear();
    _falschGesammelt.clear();
    tempo.unterbrechung();
    _startZeit = zeit;
    _tempoGemessen = false;
    if (!_fertig) beiCursor?.call(_folge[0].index);
  }

  /// Verarbeitet ein Erkennungsergebnis.
  void verarbeite(DetectionFrame f) {
    if (_fertig) return;
    _nurTonklassen = f.nurTonklassen;
    switch (einstellungen.modus) {
      case FolgeModus.warten:
        _verarbeiteWarten(f);
      case FolgeModus.mitlaufen:
        tick(f.zeit);
        if (!_fertig) _sammleMitlaufen(f);
    }
  }

  // ---------------------------------------------------------------------------
  // Warte-Modus
  // ---------------------------------------------------------------------------

  void _verarbeiteWarten(DetectionFrame f) {
    final aktuell = _folge[_pos];
    final vorher = _pos > 0 ? _folge[_pos - 1].erwartet : const <int>{};
    // Neu angeschlagen ODER klingend, aber nicht noch vom vorigen Schritt.
    final kandidaten = {...f.anschlaege, ...f.klingend.difference(vorher)};
    _gesammelt.addAll(kandidaten);
    final r = matcher.vergleiche(aktuell.erwartet, _gesammelt,
        nurTonklassen: f.nurTonklassen, ignorieren: vorher);
    // Falsche Töne nur aus echten Anschlägen zählen (kein Nachklang).
    _falschGesammelt.addAll(matcher
        .vergleiche(aktuell.erwartet, f.anschlaege, nurTonklassen: f.nurTonklassen, ignorieren: vorher)
        .falsch);
    if (!r.erfuellt) return;

    _schliesseAb(aktuell, r.richtig, r.fehlend, {..._falschGesammelt}, true, f.zeit);
    // Anschläge im selben Frame, die nicht zum erledigten Schritt gehören,
    // zählen schon für den nächsten (schnelles Spiel).
    final uebertrag = f.anschlaege.difference(aktuell.erwartet);
    _gesammelt
      ..clear()
      ..addAll(uebertrag);
    _falschGesammelt.clear();
    _weiter();
  }

  // ---------------------------------------------------------------------------
  // Mitlauf-Modus
  // ---------------------------------------------------------------------------

  /// Zeitpunkt (relativ zum Start), zu dem der Schritt fällig ist.
  double _faelligSek(int pos) {
    final startBeat = _folge.first.step.beat;
    return (_folge[pos].step.beat - startBeat) * 60 / zielBpm;
  }

  /// Wie früh vor seinem Fälligkeitszeitpunkt ein Schritt Töne annimmt:
  /// mindestens [FolgeEinstellungen.vorlaufSekunden] bzw. ein Viertel-Beat,
  /// aber höchstens die Hälfte des Abstands zum vorigen Schritt.
  double _vorlauf(int pos) {
    final beatSek = 60 / zielBpm;
    var v = einstellungen.vorlaufSekunden;
    if (0.25 * beatSek > v) v = 0.25 * beatSek;
    if (pos > 0) {
      final abstand = _faelligSek(pos) - _faelligSek(pos - 1);
      if (v > abstand / 2) v = abstand / 2;
    }
    return v;
  }

  /// Fenster eines Schritts endet, wenn das des nächsten beginnt.
  double _fensterEndeSek(int pos) {
    if (pos + 1 < _folge.length) {
      return _faelligSek(pos + 1) - _vorlauf(pos + 1);
    }
    // Letzter Schritt: Dauer der Note, mindestens ein Viertel.
    final dauer = _folge[pos].step.notes.map((n) => n.duration).fold(1.0, (a, b) => a > b ? a : b);
    return _faelligSek(pos) + dauer * 60 / zielBpm;
  }

  /// Muss regelmäßig aufgerufen werden (z. B. alle 20 ms), damit der
  /// Cursor auch ohne Töne weiterläuft.
  void tick(Duration zeit) {
    if (_fertig || einstellungen.modus != FolgeModus.mitlaufen || _startZeit == null) return;
    final t = (zeit - _startZeit!).inMicroseconds / 1e6;
    while (!_fertig && t >= _fensterEndeSek(_pos)) {
      final aktuell = _folge[_pos];
      final r = matcher.vergleiche(aktuell.erwartet, _gesammelt, nurTonklassen: _nurTonklassen);
      _schliesseAb(aktuell, r.richtig, r.fehlend, {..._falschGesammelt}, r.erfuellt, null);
      _gesammelt.clear();
      _falschGesammelt.clear();
      _weiter();
    }
  }

  void _sammleMitlaufen(DetectionFrame f) {
    final aktuell = _folge[_pos];
    final vorher = _pos > 0 ? _folge[_pos - 1].erwartet : const <int>{};
    final t = (f.zeit - _startZeit!).inMicroseconds / 1e6;
    // Vor dem Fenster des aktuellen Schritts (zu früh) nichts werten.
    if (t < _faelligSek(_pos) - _vorlauf(_pos)) return;
    _gesammelt.addAll({...f.anschlaege, ...f.klingend.difference(vorher)});
    final r = matcher.vergleiche(aktuell.erwartet, _gesammelt,
        nurTonklassen: f.nurTonklassen, ignorieren: vorher);
    _falschGesammelt.addAll(matcher
        .vergleiche(aktuell.erwartet, f.anschlaege, nurTonklassen: f.nurTonklassen, ignorieren: vorher)
        .falsch);
    // Tempo messen: Zeitpunkt, an dem der Akkord erstmals vollständig war.
    if (r.erfuellt && !_tempoGemessen) {
      _tempoGemessen = true;
      tempo.schritt(aktuell.step.beat, f.zeit);
    }
  }

  // ---------------------------------------------------------------------------

  void _schliesseAb(_UebSchritt s, Set<int> richtig, Set<int> fehlend, Set<int> falsch,
      bool erfuellt, Duration? zeit) {
    final e = SchrittErgebnis(
      schrittIndex: s.index,
      taktIndex: s.step.measureIndex,
      beat: s.step.beat,
      richtig: richtig,
      fehlend: fehlend,
      falsch: falsch,
      erfuellt: erfuellt,
    );
    _ergebnisse.add(e);
    if (zeit != null) tempo.schritt(s.step.beat, zeit);
    beiSchritt?.call(e);
  }

  void _weiter() {
    _pos++;
    _tempoGemessen = false;
    if (_pos >= _folge.length) {
      _fertig = true;
    } else {
      beiCursor?.call(_folge[_pos].index);
    }
  }

  /// Ergebnis des abgeschlossenen (oder abgebrochenen) Durchgangs.
  DurchgangsErgebnis auswertung() => DurchgangsErgebnis(
        schritte: List.of(_ergebnisse),
        tempoVerlauf: List.of(tempo.verlauf),
        durchschnittBpm: tempo.durchschnitt,
        tempoFaktor: tempoFaktor,
        taktNummern: [for (final m in score.measures) m.number],
      );
}
