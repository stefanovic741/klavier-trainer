// Tests für Notenvergleich, Score Following, Tempomessung und Auswertung.

import 'package:flutter_test/flutter_test.dart';
import 'package:klavier_trainer/core/following/note_matcher.dart';
import 'package:klavier_trainer/core/following/practice_result.dart';
import 'package:klavier_trainer/core/following/score_follower.dart';
import 'package:klavier_trainer/core/following/tempo_tracker.dart';
import 'package:klavier_trainer/core/models/score.dart';
import 'package:klavier_trainer/core/recognition/detection.dart';

/// Testscore mit 3 Takten zu je 4 Vierteln:
/// Takt 1: C-Dur (c'-e'-g' + C) | d' | e' | f'
/// Takt 2: G-Dur (g-h-d' + G) | ... jeweils Viertel
/// Takt 3: c'' rechts allein, dann linke Hand allein C
Score testScore() {
  final notes = <ScoreNote>[];
  void n(int midi, double beat, Hand h) =>
      notes.add(ScoreNote(midi: midi, beat: beat, duration: 1, measureIndex: beat ~/ 4, hand: h));
  for (final m in [60, 64, 67]) {
    n(m, 0, Hand.rechts);
  }
  n(48, 0, Hand.links);
  n(62, 1, Hand.rechts);
  n(64, 2, Hand.rechts);
  n(65, 3, Hand.rechts);
  for (final m in [55, 59, 62]) {
    n(m, 4, Hand.rechts);
  }
  n(43, 4, Hand.links);
  n(67, 5, Hand.rechts);
  n(72, 8, Hand.rechts);
  n(36, 9, Hand.links);
  return Score(
    title: 'Test',
    measures: [for (var i = 0; i < 3; i++) Measure(number: i + 1, startBeat: i * 4.0, lengthBeats: 4)],
    notes: notes,
    bpm: 60,
    musicXml: '',
  );
}

DetectionFrame frame(int ms, Set<int> anschlaege, {Set<int>? klingend, bool chroma = false}) =>
    DetectionFrame(
      zeit: Duration(milliseconds: ms),
      klingend: klingend ?? anschlaege,
      anschlaege: anschlaege,
      nurTonklassen: chroma,
    );

void main() {
  group('NoteMatcher', () {
    const m = NoteMatcher();

    test('80-%-Regel: 4 von 5 reicht, 2 von 3 nicht', () {
      expect(m.vergleiche({60, 64, 67, 72, 48}, {60, 64, 67, 72}).erfuellt, isTrue);
      expect(m.vergleiche({60, 64, 67}, {60, 64}).erfuellt, isFalse);
      expect(m.vergleiche({60, 64, 67}, {60, 64, 67}).quote, 1);
    });

    test('Schwelle ist einstellbar', () {
      expect(const NoteMatcher(schwelle: 0.6).vergleiche({60, 64, 67}, {60, 64}).erfuellt, isTrue);
      expect(const NoteMatcher(schwelle: 1.0).vergleiche({60, 64, 67, 72, 48}, {60, 64, 67, 72}).erfuellt,
          isFalse);
    });

    test('falsche Töne, aber Obertöne werden toleriert', () {
      final r = m.vergleiche({60, 64}, {60, 64, 61, 72, 79});
      expect(r.falsch, {61}); // 72 = Oktave, 79 = Duodezime von 60
      expect(r.richtig, {60, 64});
      expect(r.fehlend, isEmpty);
    });

    test('Chroma-Modus vergleicht oktavunabhängig', () {
      final r = m.vergleiche({36, 60, 64}, {48, 72, 76}, nurTonklassen: true);
      expect(r.erfuellt, isTrue);
      expect(r.falsch, isEmpty);
      expect(m.vergleiche({60}, {61}, nurTonklassen: true).falsch, {61});
    });

    test('nachklingende Töne des vorigen Schritts sind nicht falsch', () {
      expect(m.vergleiche({62}, {62, 60}, ignorieren: {60}).falsch, isEmpty);
    });
  });

  group('ScoreFollower – Warten', () {
    test('Cursor wartet auf den Akkord und geht dann weiter', () {
      final cursor = <int>[];
      final f = ScoreFollower(score: testScore())..beiCursor = cursor.add;
      f.starte(Duration.zero);
      expect(f.erwartet, {48, 60, 64, 67});

      f.verarbeite(frame(100, {60, 64})); // erst 2 von 4
      expect(f.position, 0);
      f.verarbeite(frame(150, {67, 48}, klingend: {60, 64, 67, 48})); // jetzt alle
      expect(f.position, 1);
      expect(f.erwartet, {62});
      expect(cursor, [0, 1]);
    });

    test('Ton des vorigen Akkords, der nachklingt, zählt nicht doppelt', () {
      final s = testScore();
      // Score so verändern, dass e' direkt zweimal vorkommt: Schritt 2 (e')
      // folgt auf d', dann f'. Wir prüfen gehaltenes d' bei Schritt e'.
      final f = ScoreFollower(score: s)..starte(Duration.zero);
      f.verarbeite(frame(0, {48, 60, 64, 67}));
      f.verarbeite(frame(500, {62}));
      expect(f.position, 2);
      // d' klingt noch, e' noch nicht gespielt → kein Fortschritt.
      f.verarbeite(frame(600, {}, klingend: {62}));
      expect(f.position, 2);
      f.verarbeite(frame(1000, {64}, klingend: {62, 64}));
      expect(f.position, 3);
    });

    test('falsche Töne werden protokolliert, Ergebnis ist trotzdem erfüllt', () {
      final ergebnisse = <SchrittErgebnis>[];
      final f = ScoreFollower(score: testScore())..beiSchritt = ergebnisse.add;
      f.starte(Duration.zero);
      f.verarbeite(frame(0, {61})); // daneben
      f.verarbeite(frame(100, {48, 60, 64, 67}));
      expect(ergebnisse.single.falsch, {61});
      expect(ergebnisse.single.richtig, {48, 60, 64, 67});
      // Fehlende Töne bei falschem Griff werden rot, sonst gelb.
      expect(ergebnisse.single.farben()['60'], Farben.richtig);
    });

    test('schnelles Spiel: nächster Ton im selben Frame wird übernommen', () {
      final f = ScoreFollower(score: testScore())..starte(Duration.zero);
      f.verarbeite(frame(0, {48, 60, 64, 67}));
      // d' und e' kommen in einem Frame (Basic Pitch bündelt Frames).
      f.verarbeite(frame(300, {62, 64}));
      expect(f.position, 2);
      f.verarbeite(frame(320, {}, klingend: {62, 64}));
      // e' war schon im Übertrag → Schritt 2 erledigt.
      expect(f.position, 3);
    });

    test('Hand-Filter: nur linke Hand erwartet nur Basstöne', () {
      final f = ScoreFollower(
          score: testScore(), einstellungen: const FolgeEinstellungen(haende: HandSelection.links));
      f.starte(Duration.zero);
      expect(f.anzahlSchritte, 3); // C, G, C
      expect(f.erwartet, {48});
      // 61 ist falsch; 60 wäre die Oktave von 48 und würde als Oberton toleriert.
      f.verarbeite(frame(0, {48, 61}));
      expect(f.erwartet, {43});
      expect(f.ergebnisse.single.falsch, {61});
    });

    test('Hand-Filter: rechte Hand überspringt reine Bass-Schritte', () {
      final f = ScoreFollower(
          score: testScore(), einstellungen: const FolgeEinstellungen(haende: HandSelection.rechts));
      f.starte(Duration.zero);
      expect(f.anzahlSchritte, 7);
      expect(f.erwartet, {60, 64, 67});
    });

    test('Taktausschnitt (Schleife) nur Takt 2', () {
      final f = ScoreFollower(
          score: testScore(), einstellungen: const FolgeEinstellungen(vonTakt: 1, bisTakt: 1));
      f.starte(Duration.zero);
      expect(f.anzahlSchritte, 2);
      expect(f.erwartet, {43, 55, 59, 62});
      f.verarbeite(frame(0, {43, 55, 59, 62}));
      f.verarbeite(frame(500, {67}));
      expect(f.fertig, isTrue);
    });

    test('misst das Tempo in BPM', () {
      final f = ScoreFollower(score: testScore())..starte(Duration.zero);
      // Viertel im Abstand von 0,5 s = 120 BPM.
      f.verarbeite(frame(0, {48, 60, 64, 67}));
      f.verarbeite(frame(500, {62}));
      f.verarbeite(frame(1000, {64}));
      f.verarbeite(frame(1500, {65}));
      expect(f.tempo.bpm, closeTo(120, 0.5));
      // Lange Denkpause verfälscht das Tempo nicht.
      f.verarbeite(frame(30000, {43, 55, 59, 62}));
      expect(f.tempo.bpm, closeTo(120, 0.5));
    });
  });

  group('ScoreFollower – Mitlaufen', () {
    test('läuft im Tempo weiter und markiert verpasste Töne', () {
      final cursor = <int>[];
      final f = ScoreFollower(
        score: testScore(),
        einstellungen: const FolgeEinstellungen(modus: FolgeModus.mitlaufen, grundBpm: 60),
      )..beiCursor = cursor.add;
      f.starte(Duration.zero);
      // Beat 0 bei 0 s: Akkord richtig.
      f.verarbeite(frame(20, {48, 60, 64, 67}));
      // Beat 1 (1 s): nichts gespielt. Beat 2 (2 s): e' richtig.
      f.tick(const Duration(milliseconds: 1900));
      f.verarbeite(frame(2010, {64}));
      // Beat 3 (3 s): falscher Ton.
      f.verarbeite(frame(3000, {66}));
      f.tick(const Duration(milliseconds: 3900));

      final e = f.ergebnisse;
      expect(e.length, 4);
      expect(e[0].erfuellt, isTrue);
      expect(e[1].fehlend, {62});
      expect(e[1].farben()['62'], Farben.verpasst); // gelb
      expect(e[2].richtig, {64});
      expect(e[3].falsch, {66});
      expect(e[3].farben()['65'], Farben.falsch); // vergriffen = rot
      expect(cursor.take(5), [0, 1, 2, 3, 4]);
    });

    test('Tempofaktor 50 % verdoppelt die Zeitfenster', () {
      final f = ScoreFollower(
        score: testScore(),
        einstellungen: const FolgeEinstellungen(modus: FolgeModus.mitlaufen, grundBpm: 60),
        tempoFaktor: 0.5,
      )..starte(Duration.zero);
      expect(f.zielBpm, 30);
      f.tick(const Duration(milliseconds: 1400));
      expect(f.position, 0); // bei 60 BPM wäre schon Schritt 1 erreicht
      f.tick(const Duration(milliseconds: 1900));
      expect(f.position, 1);
    });

    test('zu frühe Töne zählen nicht für den nächsten Schritt', () {
      final f = ScoreFollower(
        score: testScore(),
        einstellungen: const FolgeEinstellungen(modus: FolgeModus.mitlaufen, grundBpm: 60),
      )..starte(Duration.zero);
      f.verarbeite(frame(0, {48, 60, 64, 67}));
      f.verarbeite(frame(1000, {62}));
      f.verarbeite(frame(1100, {64})); // e' viel zu früh (fällig bei 2 s)
      f.tick(const Duration(milliseconds: 2900));
      expect(f.ergebnisse[2].fehlend, {64});
    });

    test('misst das tatsächlich gespielte Tempo', () {
      final f = ScoreFollower(
        score: testScore(),
        einstellungen: const FolgeEinstellungen(modus: FolgeModus.mitlaufen, grundBpm: 60),
      )..starte(Duration.zero);
      // Spieler ist leicht zu schnell: alle 0,9 s statt 1 s.
      f.verarbeite(frame(0, {48, 60, 64, 67}));
      f.verarbeite(frame(900, {62}));
      f.verarbeite(frame(1800, {64})); // 200 ms zu früh, aber innerhalb der Toleranz
      expect(f.position, 2);
      expect(f.tempo.verlauf.length, 2);
      expect(f.tempo.bpm, closeTo(66.7, 0.5));
    });
  });

  group('Auswertung und Tempostufen', () {
    test('Trefferquote, schwierigste Takte und Tempo-Verlauf', () {
      final f = ScoreFollower(score: testScore())..starte(Duration.zero);
      f.verarbeite(frame(0, {48, 60, 64, 67}));
      f.verarbeite(frame(500, {62}));
      f.verarbeite(frame(1000, {64}));
      f.verarbeite(frame(1500, {65}));
      // Takt 2: 4 von 4, aber mit zwei falschen Tönen.
      f.verarbeite(frame(1700, {44, 45}));
      f.verarbeite(frame(2000, {43, 55, 59, 62}));
      f.verarbeite(frame(2500, {67}));
      // Takt 3: c'' mit falschem Ton.
      f.verarbeite(frame(3000, {73}));
      f.verarbeite(frame(3500, {72}));
      f.verarbeite(frame(4000, {36}));
      expect(f.fertig, isTrue);

      final a = f.auswertung();
      expect(a.erwarteteToene, 14);
      expect(a.richtigeToene, 14);
      expect(a.falscheToene, 3);
      expect(a.trefferquote, closeTo(14 / 17, 1e-9));
      expect(a.schwierigsteTakte(), [2, 3]); // Taktnummern
      expect(a.tempoVerlauf, isNotEmpty);
      expect(a.durchschnittBpm, greaterThan(0));
    });

    test('Tempostufen 60 → 80 → 100 % bei ≥ 90 % Treffern', () {
      final t = TempoStufen();
      expect(t.faktor, 0.6);
      expect(t.nachDurchgang(0.85), isFalse);
      expect(t.nachDurchgang(0.95), isTrue);
      expect(t.faktor, 0.8);
      t.nachDurchgang(1.0);
      expect(t.faktor, 1.0);
      expect(t.nachDurchgang(1.0), isFalse);
      expect(t.istLetzte, isTrue);
    });

    test('TempoTracker glättet und ignoriert Ausreißer', () {
      final t = TempoTracker();
      t.schritt(0, Duration.zero);
      t.schritt(1, const Duration(milliseconds: 1000)); // 60
      t.schritt(2, const Duration(milliseconds: 2000)); // 60
      expect(t.bpm, closeTo(60, 1e-6));
      t.schritt(3, const Duration(milliseconds: 2010)); // 6000 BPM → verworfen
      expect(t.bpm, closeTo(60, 1e-6));
      t.schritt(4, const Duration(milliseconds: 2510)); // 120
      expect(t.bpm, greaterThan(60));
      expect(t.bpm, lessThan(120));
    });
  });
}
