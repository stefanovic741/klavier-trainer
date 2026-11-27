// Tests für den Datei-Import (MusicXML, .mxl, MIDI) und die Bibliothek.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:klavier_trainer/core/import/midi_parser.dart';
import 'package:klavier_trainer/core/import/musicxml_parser.dart';
import 'package:klavier_trainer/core/import/musicxml_writer.dart';
import 'package:klavier_trainer/core/import/score_importer.dart';
import 'package:klavier_trainer/core/models/score.dart';
import 'package:klavier_trainer/features/library/library_entry.dart';
import 'package:klavier_trainer/features/library/library_repository.dart';

import 'helpers/test_dateien.dart';

void main() {
  group('MusicXML', () {
    late Score score;
    setUp(() => score = MusicXmlParser.parseString(beispielMusicXml()));

    test('liest Titel und Tempo', () {
      expect(score.title, 'Testetüde');
      expect(score.bpm, 72);
    });

    test('erkennt Auftakt und Taktlängen', () {
      expect(score.measures.length, 3);
      expect(score.measures[0].lengthBeats, 1); // Auftakt: 1 Viertel
      expect(score.measures[1].startBeat, 1);
      expect(score.measures[1].lengthBeats, 4);
      expect(score.measures[2].startBeat, 5);
    });

    test('gruppiert Akkorde und beide Hände zu Schritten', () {
      final s = score.steps;
      // Schritte: e'' | C+c'e'g' | d' | f' | Fis
      // f' liegt auf Beat 6, weil die übergebundene Viertel d' davor liegt.
      expect(s.map((x) => x.beat).toList(), [0, 1, 3, 6, 7]);
      expect(s[1].erwarteteToene(HandSelection.beide), {48, 60, 64, 67});
      expect(s[1].erwarteteToene(HandSelection.rechts), {60, 64, 67});
      expect(s[1].erwarteteToene(HandSelection.links), {48});
    });

    test('überspringt Haltebogen-Fortsetzungen, Vorschläge und Pausen', () {
      // d' (62) nur einmal, kein Vorschlag-g' (67) in Takt 3.
      expect(score.notes.where((n) => n.midi == 62).length, 1);
      expect(score.notes.where((n) => n.measureIndex == 2).map((n) => n.midi).toSet(), {65, 42});
    });

    test('ordnet Vorzeichen und Systeme richtig zu', () {
      final fis = score.notes.firstWhere((n) => n.midi == 42);
      expect(fis.hand, Hand.links);
      expect(fis.beat, 7);
      expect(score.notes.firstWhere((n) => n.midi == 76).hand, Hand.rechts);
    });

    test('liest UTF-16 mit BOM', () {
      final text = beispielMusicXml();
      final bytes = <int>[0xFF, 0xFE];
      for (final c in text.codeUnits) {
        bytes.addAll([c & 0xFF, c >> 8]);
      }
      final s = MusicXmlParser.parseBytes(Uint8List.fromList(bytes));
      expect(s.steps.length, 5);
    });

    test('Bassschlüssel einer Einzelstimme = linke Hand', () {
      const xml = '''<score-partwise><part-list/><part id="P1"><measure number="1">
        <attributes><divisions>1</divisions><clef><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>4</duration></note>
        </measure></part></score-partwise>''';
      expect(MusicXmlParser.parseString(xml).notes.single.hand, Hand.links);
    });

    test('meldet verständliche Fehler', () {
      expect(() => MusicXmlParser.parseString('<kaputt'), throwsA(isA<ImportException>()));
      expect(() => MusicXmlParser.parseString('<html/>'), throwsA(isA<ImportException>()));
      expect(() => MusicXmlParser.parseString('<score-partwise><part id="P1"><measure/></part></score-partwise>'),
          throwsA(isA<ImportException>()));
    });
  });

  group('MXL', () {
    test('entpackt über container.xml', () {
      final s = MusicXmlParser.parseMxl(alsMxl(beispielMusicXml()));
      expect(s.steps.length, 5);
    });

    test('findet Partitur auch ohne container.xml', () {
      final s = MusicXmlParser.parseMxl(alsMxl(beispielMusicXml(), mitContainer: false));
      expect(s.title, 'Testetüde');
    });

    test('kein ZIP ergibt Fehlermeldung', () {
      expect(() => MusicXmlParser.parseMxl(Uint8List.fromList([1, 2, 3, 4])),
          throwsA(isA<ImportException>()));
    });
  });

  group('MIDI', () {
    // Rechte Hand: c'' als Viertel, dann e''-g'' Akkord.
    // Linke Hand: C als punktierte Halbe (3/4-Takt).
    final midi = baueMidi([
      [
        (midi: 72, start: 0, dauer: 480),
        (midi: 76, start: 480, dauer: 960),
        (midi: 79, start: 485, dauer: 950), // leicht ungenau eingespielt
      ],
      [(midi: 48, start: 0, dauer: 1440)],
    ]);

    test('liest Noten, Tempo und Taktart', () {
      final s = MidiParser.parse(midi, title: 'Midi-Test');
      expect(s.bpm, closeTo(100, 0.1));
      expect(s.measures.first.lengthBeats, 3);
      expect(s.measures.length, 1);
      expect(s.steps.length, 2);
      // Quantisierung fasst e'' und g'' zum Akkord zusammen.
      expect(s.steps[1].erwarteteToene(HandSelection.beide), {76, 79});
      expect(s.steps[0].erwarteteToene(HandSelection.links), {48});
      expect(s.steps[0].erwarteteToene(HandSelection.rechts), {72});
    });

    test('eine Spur wird am c\' auf die Hände verteilt', () {
      final eineSpur = baueMidi([
        [(midi: 40, start: 0, dauer: 480), (midi: 64, start: 0, dauer: 480)],
      ]);
      final s = MidiParser.parse(eineSpur);
      expect(s.notes.firstWhere((n) => n.midi == 40).hand, Hand.links);
      expect(s.notes.firstWhere((n) => n.midi == 64).hand, Hand.rechts);
    });

    test('erzeugtes MusicXML enthält dieselben Anschläge (Rundreise)', () {
      final s = MidiParser.parse(midi, title: 'Rundreise');
      final zurueck = MusicXmlParser.parseString(s.musicXml);
      expect(zurueck.title, 'Rundreise');
      expect(zurueck.measures.length, s.measures.length);
      String sig(Score x) => (x.notes.map((n) => '${n.midi}@${n.beat}/${n.hand.name}').toList()..sort()).join(',');
      expect(sig(zurueck), sig(s));
    });

    test('Rundreise mit langen Noten über mehrere Takte und Synkopen', () {
      final lang = baueMidi([
        [
          (midi: 67, start: 240, dauer: 2400), // Achtel-Synkope, sehr lang
          (midi: 69, start: 2880, dauer: 120),
        ],
        [(midi: 43, start: 0, dauer: 4320)],
      ], zaehler: 4, nenner: 4);
      final s = MidiParser.parse(lang);
      final zurueck = MusicXmlParser.parseString(s.musicXml);
      expect(zurueck.steps.map((x) => x.beat).toList(), s.steps.map((x) => x.beat).toList());
    });

    test('kaputte MIDI-Datei ergibt Fehlermeldung', () {
      expect(() => MidiParser.parse(Uint8List.fromList(ascii.encode('MThd'))),
          throwsA(isA<ImportException>()));
      expect(() => MidiParser.parse(Uint8List.fromList([1, 2, 3])),
          throwsA(isA<ImportException>()));
    });
  });

  group('MusicXmlWriter', () {
    test('zerlegt Dauern in darstellbare Notenwerte', () {
      expect(MusicXmlWriter.zerlege(16), [16]);
      expect(MusicXmlWriter.zerlege(5), [4, 1]);
      expect(MusicXmlWriter.zerlege(14), [12, 2]);
      expect(MusicXmlWriter.zerlege(7).fold<int>(0, (a, b) => a + b), 7);
    });
  });

  group('ScoreImporter', () {
    test('erkennt Formate an Endung und Inhalt', () {
      final xml = Uint8List.fromList(utf8.encode(beispielMusicXml()));
      expect(ScoreImporter.erkenneFormat('a.musicxml', xml), ScoreFormat.musicXml);
      expect(ScoreImporter.erkenneFormat('a.xml', xml), ScoreFormat.musicXml);
      expect(ScoreImporter.erkenneFormat('a.mxl', alsMxl('x')), ScoreFormat.mxl);
      // Falsch benannte MIDI-Datei wird am Inhalt erkannt.
      expect(ScoreImporter.erkenneFormat('a.xml', baueMidi([[(midi: 60, start: 0, dauer: 1)]])),
          ScoreFormat.midi);
    });

    test('lehnt andere Dateitypen ab', () {
      expect(() => ScoreImporter.importiere('bild.pdf', Uint8List.fromList([1, 2, 3, 4])),
          throwsA(isA<ImportException>()));
      expect(() => ScoreImporter.importiere('leer.mid', Uint8List(0)),
          throwsA(isA<ImportException>()));
    });
  });

  group('Bibliothek', () {
    late Directory tmp;
    late LibraryRepository repo;
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('klavier_test_');
      repo = LibraryRepository(tmp);
    });
    tearDown(() => tmp.delete(recursive: true));

    test('importiert, speichert und lädt Stücke', () async {
      final e = await repo.importiere('etuede.musicxml',
          Uint8List.fromList(utf8.encode(beispielMusicXml())),
          jetzt: DateTime(2026, 1, 2));
      expect(e.titel, 'Testetüde');

      // Neues Repository = App-Neustart.
      final alle = await LibraryRepository(tmp).ladeAlle();
      expect(alle.single.titel, 'Testetüde');
      expect(alle.single.importiertAm, DateTime(2026, 1, 2));
      final score = await repo.ladeScore(alle.single);
      expect(score.steps.length, 5);
    });

    test('fehlerhafte Datei landet nicht in der Bibliothek', () async {
      await expectLater(repo.importiere('kaputt.xml', Uint8List.fromList(utf8.encode('<x'))),
          throwsA(isA<ImportException>()));
      expect(await repo.ladeAlle(), isEmpty);
    });

    test('speichert Fortschritt, benennt um und löscht', () async {
      final e = await repo.importiere('lied.mid', baueMidi([[(midi: 60, start: 0, dauer: 480)]]));
      await repo.speichereSitzung(
          e.id,
          SessionSummary(
              datum: DateTime(2026, 3, 1),
              trefferquote: 0.75,
              durchschnittBpm: 80,
              tempoFaktor: 0.8,
              haende: 'rechts',
              modus: 'warten',
              schwierigsteTakte: [3, 1]),
          letzterTakt: 4);
      await repo.benenneUm(e.id, '  Mein Lied ');
      var geladen = (await repo.ladeAlle()).single;
      expect(geladen.titel, 'Mein Lied');
      expect(geladen.letzterTakt, 4);
      expect(geladen.besteTrefferquote, 0.75);
      expect(geladen.sitzungen.single.schwierigsteTakte, [3, 1]);
      expect(geladen.zuletztGeuebt, DateTime(2026, 3, 1));

      await repo.loesche(e.id);
      expect(await repo.ladeAlle(), isEmpty);
      expect(Directory('${tmp.path}/scores').listSync(), isEmpty);
    });
  });
}
