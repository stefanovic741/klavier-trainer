// Steuerung eines Übungsdurchgangs (Riverpod-Notifier pro Stück).
//
// Verbindet: Ton-Erkenner → Score Follower → Zustand für die Oberfläche
// und Befehle für das Notenblatt (Cursor, Farben).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/following/note_matcher.dart';
import '../../core/following/practice_result.dart';
import '../../core/following/score_follower.dart';
import '../../core/models/score.dart';
import '../../core/recognition/audio_input.dart';
import '../../core/recognition/detection.dart';
import '../../core/recognition/mic_detectors.dart';
import '../library/library_entry.dart';
import '../library/library_providers.dart';
import '../settings/app_settings.dart';

/// Befehle an das Notenblatt (WebView).
sealed class SheetBefehl {}

class CursorBefehl extends SheetBefehl {
  final double beat;
  CursorBefehl(this.beat);
}

class FarbBefehl extends SheetBefehl {
  final double beat;
  final Map<String, String> farben;
  FarbBefehl(this.beat, this.farben);
}

class FarbenZuruecksetzenBefehl extends SheetBefehl {}

enum UebStatus { bereit, startet, laeuft, fertig }

class PracticeState {
  final UebStatus status;
  final FolgeModus modus;
  final HandSelection haende;

  /// Takt-Indizes der Schleife (null = ganzes Stück).
  final int? vonTakt;
  final int? bisTakt;

  /// Index der aktuellen Tempostufe.
  final int stufenIndex;
  final List<double> stufen;

  /// Aktueller Schritt (Index in score.steps).
  final int? schrittIndex;
  final Set<int> erwartet;
  final Set<int> erkannt;
  final Set<int> falsch;
  final double? gemessenBpm;
  final double zielBpm;
  final String? hinweis;
  final bool mikrofonDauerhaftVerweigert;
  final String detectorName;
  final DurchgangsErgebnis? auswertung;

  /// true, wenn nach der letzten Auswertung die Tempostufe erhöht wurde.
  final bool stufeAufgestiegen;

  /// Farben bereits gespielter Schritte (für die Klavier-Animation):
  /// Schritt-Index → (MIDI → Hex-Farbe).
  final Map<int, Map<String, String>> schrittFarben;

  const PracticeState({
    this.schrittFarben = const {},
    this.status = UebStatus.bereit,
    this.modus = FolgeModus.warten,
    this.haende = HandSelection.beide,
    this.vonTakt,
    this.bisTakt,
    this.stufenIndex = 0,
    this.stufen = const [1.0],
    this.schrittIndex,
    this.erwartet = const {},
    this.erkannt = const {},
    this.falsch = const {},
    this.gemessenBpm,
    this.zielBpm = 90,
    this.hinweis,
    this.mikrofonDauerhaftVerweigert = false,
    this.detectorName = '',
    this.auswertung,
    this.stufeAufgestiegen = false,
  });

  double get tempoFaktor => stufen[stufenIndex.clamp(0, stufen.length - 1)];
  bool get schleifeAktiv => vonTakt != null;

  PracticeState copyWith({
    UebStatus? status,
    FolgeModus? modus,
    HandSelection? haende,
    int? Function()? vonTakt,
    int? Function()? bisTakt,
    int? stufenIndex,
    List<double>? stufen,
    int? Function()? schrittIndex,
    Set<int>? erwartet,
    Set<int>? erkannt,
    Set<int>? falsch,
    double? Function()? gemessenBpm,
    double? zielBpm,
    String? Function()? hinweis,
    bool? mikrofonDauerhaftVerweigert,
    String? detectorName,
    DurchgangsErgebnis? Function()? auswertung,
    bool? stufeAufgestiegen,
    Map<int, Map<String, String>>? schrittFarben,
  }) =>
      PracticeState(
        schrittFarben: schrittFarben ?? this.schrittFarben,
        status: status ?? this.status,
        modus: modus ?? this.modus,
        haende: haende ?? this.haende,
        vonTakt: vonTakt != null ? vonTakt() : this.vonTakt,
        bisTakt: bisTakt != null ? bisTakt() : this.bisTakt,
        stufenIndex: stufenIndex ?? this.stufenIndex,
        stufen: stufen ?? this.stufen,
        schrittIndex: schrittIndex != null ? schrittIndex() : this.schrittIndex,
        erwartet: erwartet ?? this.erwartet,
        erkannt: erkannt ?? this.erkannt,
        falsch: falsch ?? this.falsch,
        gemessenBpm: gemessenBpm != null ? gemessenBpm() : this.gemessenBpm,
        zielBpm: zielBpm ?? this.zielBpm,
        hinweis: hinweis != null ? hinweis() : this.hinweis,
        mikrofonDauerhaftVerweigert: mikrofonDauerhaftVerweigert ?? this.mikrofonDauerhaftVerweigert,
        detectorName: detectorName ?? this.detectorName,
        auswertung: auswertung != null ? auswertung() : this.auswertung,
        stufeAufgestiegen: stufeAufgestiegen ?? this.stufeAufgestiegen,
      );
}

/// Ein Controller pro Stück (Parameter: Bibliotheks-ID).
class PracticeController extends Notifier<PracticeState> {
  PracticeController(this.stueckId);

  final String stueckId;

  Score? _score;
  NoteDetector? _detector;
  ScoreFollower? _follower;
  StreamSubscription<DetectionFrame>? _frameSub;
  Timer? _ticker;
  final _befehle = StreamController<SheetBefehl>.broadcast();

  /// Befehle für das Notenblatt.
  Stream<SheetBefehl> get befehle => _befehle.stream;

  @override
  PracticeState build() {
    final e = ref.read(einstellungenProvider);
    ref.onDispose(() {
      _aufraeumen();
      _befehle.close();
    });
    return PracticeState(
      modus: e.modus,
      haende: e.haende,
      stufen: e.tempoStufen,
      stufenIndex: e.tempoStufen.length - 1, // ohne Schleife: Originaltempo
    );
  }

  /// Muss aufgerufen werden, sobald das Stück geladen ist.
  void setzeScore(Score score) {
    if (identical(_score, score)) return;
    _score = score;
    state = state.copyWith(zielBpm: score.bpm * state.tempoFaktor);
  }

  void setzeModus(FolgeModus m) {
    if (state.status == UebStatus.laeuft) return;
    state = state.copyWith(modus: m);
    _speichereVorgaben();
  }

  void setzeHaende(HandSelection h) {
    if (state.status == UebStatus.laeuft) return;
    state = state.copyWith(haende: h);
    _speichereVorgaben();
  }

  void setzeStufe(int index) {
    if (state.status == UebStatus.laeuft) return;
    state = state.copyWith(
      stufenIndex: index,
      zielBpm: (_score?.bpm ?? 90) * state.stufen[index],
    );
  }

  /// Setzt die Schleife (Takt-Indizes) oder hebt sie auf (null).
  /// Beim Setzen beginnt das Tempo bei der ersten Stufe (z. B. 60 %).
  void setzeSchleife(int? von, int? bis) {
    if (state.status == UebStatus.laeuft) return;
    final index = von == null ? state.stufen.length - 1 : 0;
    state = state.copyWith(
      vonTakt: () => von,
      bisTakt: () => bis,
      stufenIndex: index,
      zielBpm: (_score?.bpm ?? 90) * state.stufen[index],
    );
  }

  void _speichereVorgaben() {
    final n = ref.read(einstellungenProvider.notifier);
    n.aendern(ref.read(einstellungenProvider).copyWith(modus: state.modus, haende: state.haende));
  }

  /// Startet einen Durchgang.
  Future<void> starten() async {
    final score = _score;
    if (score == null || state.status == UebStatus.laeuft || state.status == UebStatus.startet) return;
    state = state.copyWith(
        status: UebStatus.startet, hinweis: () => null, auswertung: () => null, stufeAufgestiegen: false);

    // 1. Mikrofonberechtigung
    final erlaubnis = await MikrofonBerechtigung.anfragen();
    if (erlaubnis != MikrofonStatus.erlaubt) {
      state = state.copyWith(
        status: UebStatus.bereit,
        mikrofonDauerhaftVerweigert: erlaubnis == MikrofonStatus.dauerhaftAbgelehnt,
        hinweis: () => 'Ohne Mikrofon kann der Klavier-Trainer nicht hören, was du spielst.',
      );
      return;
    }

    // 2. Erkenner wählen (mit Fallback auf FFT)
    final einst = ref.read(einstellungenProvider);
    String? hinweis;
    NoteDetector detector;
    if (einst.detector == DetectorTyp.basicPitch) {
      final bp = BasicPitchMicDetector();
      try {
        await bp.laden();
        detector = bp;
      } catch (e) {
        await bp.dispose();
        detector = FftMicDetector();
        hinweis = 'Basic Pitch konnte nicht geladen werden – FFT/Chroma-Erkennung wird verwendet.';
      }
    } else {
      detector = FftMicDetector();
    }
    _detector = detector;

    // 3. Score Follower
    final follower = ScoreFollower(
      score: score,
      einstellungen: FolgeEinstellungen(
        modus: state.modus,
        haende: state.haende,
        vonTakt: state.vonTakt,
        bisTakt: state.bisTakt,
        grundBpm: score.bpm,
      ),
      matcher: NoteMatcher(schwelle: einst.akkordSchwelle),
      tempoFaktor: state.tempoFaktor,
    );
    if (follower.istLeer) {
      await detector.dispose();
      _detector = null;
      state = state.copyWith(
          status: UebStatus.bereit,
          hinweis: () => 'In diesem Ausschnitt gibt es keine Noten für ${state.haende.bezeichnung}.');
      return;
    }
    _follower = follower;
    _befehle.add(FarbenZuruecksetzenBefehl());
    state = state.copyWith(schrittFarben: const {});

    follower.beiCursor = (index) {
      _befehle.add(CursorBefehl(score.steps[index].beat));
      state = state.copyWith(schrittIndex: () => index, erwartet: follower.erwartet);
    };
    follower.beiSchritt = (e) {
      _befehle.add(FarbBefehl(e.beat, e.farben()));
      state = state.copyWith(
        falsch: e.falsch,
        schrittFarben: {...state.schrittFarben, e.schrittIndex: e.farben()},
      );
    };

    // Basic Pitch liefert Ergebnisse später als FFT: Zeitfenster im
    // Mitlauf-Modus erst nach dieser Verzögerung schließen.
    final latenz = detector is BasicPitchMicDetector
        ? const Duration(milliseconds: 300)
        : const Duration(milliseconds: 40);

    _frameSub = detector.frames.listen((f) {
      follower.verarbeite(f);
      state = state.copyWith(
        erkannt: f.klingend,
        gemessenBpm: () => follower.tempo.bpm,
      );
      if (follower.fertig) _beenden();
    });

    try {
      await detector.start();
    } catch (e) {
      await _aufraeumen();
      state = state.copyWith(
          status: UebStatus.bereit, hinweis: () => 'Mikrofon konnte nicht gestartet werden: $e');
      return;
    }

    // Mitlaufen: ein Takt Einzählzeit (mindestens 2 s), damit die Noten in
    // der Animation erst ins Bild fallen, bevor der erste Ton fällig ist.
    var einzaehlen = Duration.zero;
    if (state.modus == FolgeModus.mitlaufen) {
      final takt = score.measures.isEmpty ? 4.0 : score.measures[score.taktFuerBeat(follower.startBeat)].lengthBeats;
      final ms = (takt * 60000 / follower.zielBpm).round();
      einzaehlen = Duration(milliseconds: ms < 2000 ? 2000 : ms);
    }
    follower.starte(detector.zeit + einzaehlen);
    state = state.copyWith(
      status: UebStatus.laeuft,
      detectorName: detector.name,
      hinweis: () => hinweis,
      zielBpm: follower.zielBpm,
      gemessenBpm: () => null,
    );

    if (state.modus == FolgeModus.mitlaufen) {
      _ticker = Timer.periodic(const Duration(milliseconds: 20), (_) {
        final t = detector.zeit - latenz;
        if (!t.isNegative) follower.tick(t);
        if (follower.fertig) _beenden();
      });
    }
  }

  /// Bricht den Durchgang ab und zeigt die Auswertung des bisher Gespielten.
  Future<void> stoppen() async {
    if (state.status != UebStatus.laeuft) return;
    await _beenden();
  }

  bool _beendet = false;

  Future<void> _beenden() async {
    if (_beendet) return;
    _beendet = true;
    final follower = _follower;
    await _aufraeumen();
    _beendet = false;
    if (follower == null) return;

    final auswertung = follower.auswertung();
    if (auswertung.schritte.isEmpty) {
      state = state.copyWith(status: UebStatus.bereit, erkannt: {}, falsch: {});
      return;
    }

    // Tempostufe erhöhen (nur in der Schleife). Im Warte-Modus muss zusätzlich
    // das gemessene Tempo annähernd das Ziel erreichen.
    var aufgestiegen = false;
    var index = state.stufenIndex;
    final einst = ref.read(einstellungenProvider);
    if (state.schleifeAktiv) {
      final tempoOk = state.modus == FolgeModus.mitlaufen ||
          auswertung.durchschnittBpm >= state.zielBpm * 0.9;
      final stufen = TempoStufen(
          stufen: state.stufen, aufstiegsQuote: einst.aufstiegsQuote, startIndex: index);
      if (tempoOk && stufen.nachDurchgang(auswertung.trefferquote)) {
        aufgestiegen = true;
        index = stufen.index;
      }
    }

    state = state.copyWith(
      status: UebStatus.fertig,
      auswertung: () => auswertung,
      erkannt: {},
      falsch: {},
      stufenIndex: index,
      stufeAufgestiegen: aufgestiegen,
      zielBpm: (_score?.bpm ?? 90) * state.stufen[index],
    );

    // Fortschritt speichern
    final letzter = auswertung.schritte.last.taktIndex;
    await ref.read(libraryRepositoryProvider).speichereSitzung(
          stueckId,
          SessionSummary(
            datum: DateTime.now(),
            trefferquote: auswertung.trefferquote,
            durchschnittBpm: auswertung.durchschnittBpm,
            tempoFaktor: auswertung.tempoFaktor,
            haende: state.haende.name,
            modus: state.modus.name,
            schwierigsteTakte: auswertung.schwierigsteTakte(),
          ),
          letzterTakt: letzter,
        );
    await ref.read(libraryProvider.notifier).neuLaden();
  }

  /// Beat, der in der Klavier-Animation gerade an der Tastatur stehen soll.
  /// Wird bei jedem Bild (60×/s) abgefragt, daher ohne Zustandsänderung.
  double beatJetzt() {
    final score = _score;
    if (score == null || score.steps.isEmpty) return 0;
    final f = _follower, d = _detector;
    if (f != null && d != null && state.status == UebStatus.laeuft) {
      if (state.modus == FolgeModus.mitlaufen) return f.beatZurZeit(d.zeit);
      final i = f.aktuellerSchrittIndex;
      if (i != null) return score.steps[i].beat;
    }
    // Nicht am Spielen: Anfang der Schleife bzw. erster Ton des Stücks.
    if (state.vonTakt != null) {
      final start = score.measures[state.vonTakt!].startBeat;
      return score.steps.firstWhere((s) => s.beat >= start - 1e-6, orElse: () => score.steps.first).beat;
    }
    return score.steps.first.beat;
  }

  void hinweisSchliessen() => state = state.copyWith(hinweis: () => null);

  /// Schließt die Auswertung und macht für den nächsten Durchgang bereit.
  void auswertungSchliessen() {
    state = state.copyWith(status: UebStatus.bereit, auswertung: () => null);
  }

  Future<void> _aufraeumen() async {
    _ticker?.cancel();
    _ticker = null;
    await _frameSub?.cancel();
    _frameSub = null;
    final d = _detector;
    _detector = null;
    _follower = null;
    if (d != null) await d.dispose();
  }
}

final practiceProvider =
    NotifierProvider.autoDispose.family<PracticeController, PracticeState, String>(PracticeController.new);
