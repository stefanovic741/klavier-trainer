// Tests für die Klavier-Animation (fallende Noten).
//
// Mit der Umgebungsvariable KLAVIER_SCREENSHOTS=<Ordner> werden zusätzlich
// PNG-Bilder der Ansicht gespeichert (zur Sichtprüfung).

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klavier_trainer/core/following/practice_result.dart';
import 'package:klavier_trainer/core/following/score_follower.dart';
import 'package:klavier_trainer/core/models/score.dart';
import 'package:klavier_trainer/core/recognition/detection.dart';
import 'package:klavier_trainer/features/library/library_providers.dart';
import 'package:klavier_trainer/features/library/library_repository.dart';
import 'package:klavier_trainer/features/practice/falling_notes_view.dart';
import 'package:klavier_trainer/features/practice/piano_keyboard.dart';
import 'package:klavier_trainer/features/practice/practice_screen.dart';
import 'package:klavier_trainer/features/settings/app_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/test_dateien.dart';

/// Kleines Übungsstück: rechts eine Tonleiter-Melodie, links Akkorde.
Score demoScore() {
  final notes = <ScoreNote>[];
  void n(int midi, double beat, double dauer, Hand h) =>
      notes.add(ScoreNote(midi: midi, beat: beat, duration: dauer, measureIndex: beat ~/ 4, hand: h));
  const melodie = [60, 62, 64, 65, 67, 67, 69, 69, 67, 65, 65, 64, 62, 62, 60];
  for (var i = 0; i < melodie.length; i++) {
    n(melodie[i], i.toDouble(), i == 4 || i == 5 ? 1 : 0.9, Hand.rechts);
  }
  for (final (beat, akkord) in [(0.0, [48, 52, 55]), (4.0, [53, 57, 60]), (8.0, [43, 47, 50]), (12.0, [48, 52, 55])]) {
    for (final m in akkord) {
      n(m, beat, 3.8, Hand.links);
    }
  }
  return Score(
    title: 'Demo',
    measures: [for (var i = 0; i < 4; i++) Measure(number: i + 1, startBeat: i * 4.0, lengthBeats: 4)],
    notes: notes,
    bpm: 80,
    musicXml: '',
  );
}

Future<void> _ladeSchriften() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? r'C:\src\flutter';
  final ordner = p.join(root, 'bin', 'cache', 'artifacts', 'material_fonts');
  Future<void> lade(String familie, String datei) async {
    final f = File(p.join(ordner, datei));
    if (!f.existsSync()) return;
    final loader = FontLoader(familie)..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    await loader.load();
  }

  await lade('Roboto', 'roboto-regular.ttf');
  await lade('Roboto', 'roboto-medium.ttf');
  await lade('MaterialIcons', 'materialicons-regular.otf');
}

/// Speichert ein Bild des Widgets mit [key], falls KLAVIER_SCREENSHOTS gesetzt ist.
Future<void> _screenshot(WidgetTester tester, Key key, String name) async {
  final ziel = Platform.environment['KLAVIER_SCREENSHOTS'];
  if (ziel == null) return;
  await tester.runAsync(() async {
    final boundary = tester.renderObject(find.byKey(key)) as RenderRepaintBoundary;
    final bild = await boundary.toImage(pixelRatio: 2);
    final daten = await bild.toByteData(format: ui.ImageByteFormat.png);
    Directory(ziel).createSync(recursive: true);
    File(p.join(ziel, '$name.png')).writeAsBytesSync(daten!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    if (Platform.environment['KLAVIER_SCREENSHOTS'] != null) await _ladeSchriften();
  });

  group('TastenGeometrie', () {
    test('weiße und schwarze Tasten liegen richtig nebeneinander', () {
      // C4 bis H4: 7 weiße Tasten auf 700 px → je 100 px.
      final g = TastenGeometrie(von: 60, bis: 71, breite: 700);
      expect(g.weissBreite, 100);
      expect(g.spalte(60), (0.0, 100.0)); // C
      expect(g.spalte(62), (100.0, 100.0)); // D
      expect(g.spalte(71), (600.0, 100.0)); // H
      // Cis liegt auf der Grenze zwischen C und D und ist schmaler.
      final (x, w) = g.spalte(61)!;
      expect(x, closeTo(65, 1e-9));
      expect(w, closeTo(70, 1e-9));
      expect(x < 100 && x + w > 100, isTrue);
      expect(g.spalte(59), isNull); // außerhalb
    });
  });

  group('Beat-Position und Einzählzeit', () {
    test('Mitlaufen: Position läuft im Tempo, vor dem Start liegt sie davor', () {
      final f = ScoreFollower(
        score: demoScore(),
        einstellungen: const FolgeEinstellungen(modus: FolgeModus.mitlaufen, grundBpm: 60),
      );
      // Start mit 3 s Einzählzeit.
      f.starte(const Duration(seconds: 3));
      expect(f.beatZurZeit(Duration.zero), closeTo(-3, 1e-9));
      expect(f.beatZurZeit(const Duration(seconds: 3)), closeTo(0, 1e-9));
      expect(f.beatZurZeit(const Duration(milliseconds: 4500)), closeTo(1.5, 1e-9));
    });

    test('Töne während der Einzählzeit zählen nicht', () {
      final f = ScoreFollower(
        score: demoScore(),
        einstellungen: const FolgeEinstellungen(modus: FolgeModus.mitlaufen, grundBpm: 60),
      )..starte(const Duration(seconds: 2));
      f.verarbeite(frame(500, {60, 48, 52, 55}));
      f.tick(const Duration(milliseconds: 1900));
      expect(f.ergebnisse, isEmpty);
      expect(f.position, 0);
      // Pünktlich gespielt → richtig.
      f.verarbeite(frame(2020, {60, 48, 52, 55}));
      f.tick(const Duration(milliseconds: 2900));
      expect(f.ergebnisse.first.erfuellt, isTrue);
    });

    test('Rechte Hand: Schleife mit Startbeat', () {
      final f = ScoreFollower(
        score: demoScore(),
        einstellungen: const FolgeEinstellungen(haende: HandSelection.rechts, vonTakt: 2, bisTakt: 3),
      );
      expect(f.startBeat, 8);
    });
  });

  group('Ansicht', () {
    testWidgets('fallende Noten + Klaviatur werden gezeichnet', (tester) async {
      tester.view.physicalSize = const Size(400, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final score = demoScore();
      final (von, bis) = PianoKeyboard.bereich(43, 69);
      var ziel = 2.0;
      const key = Key('animation');
      // Schritte 0 und 1 schon gespielt: Akkord richtig, d' verpasst.
      final farben = {
        0: {'60': Farben.richtig, '48': Farben.richtig, '52': Farben.richtig, '55': Farben.richtig},
        1: {'62': Farben.verpasst},
      };

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: key,
            child: Column(children: [
              Expanded(
                child: FallingNotesView(
                  score: score,
                  vonMidi: von,
                  bisMidi: bis,
                  haende: HandSelection.beide,
                  zielBeat: () => ziel,
                  schrittFarben: farben,
                  aktuellerSchritt: 2,
                  laeuft: true,
                  schleife: (4.0, 12.0),
                ),
              ),
              SizedBox(
                height: 110,
                child: PianoKeyboard(vonMidi: von, bisMidi: bis, erwartet: const {64}, erkannt: const {64}),
              ),
            ]),
          ),
        ),
      ));
      // Ticker laufen lassen: Position gleitet zum Ziel.
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(FallingNotesView), findsOneWidget);
      await _screenshot(tester, key, 'animation_beide_haende');

      // Ziel ändern → Ansicht folgt weich.
      ziel = 6;
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 600));
      await _screenshot(tester, key, 'animation_weiter');
    });

    testWidgets('Übungsbildschirm in der Animationsansicht ohne Layoutfehler', (tester) async {
      tester.view.physicalSize = const Size(390, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final tmp = Directory.systemTemp.createTempSync('klavier_anim_');
      addTearDown(() {
        try {
          tmp.deleteSync(recursive: true);
        } on FileSystemException catch (_) {}
      });
      final eintrag = await tester.runAsync(() => LibraryRepository(tmp).importiere(
          'etuede.musicxml', Uint8List.fromList(utf8.encode(beispielMusicXml()))));
      // Ansicht "Animation" ist Standard.
      expect(const AppEinstellungen().ansicht, Ansicht.animation);

      const key = Key('screen');
      await tester.pumpWidget(ProviderScope(
        overrides: [appVerzeichnisProvider.overrideWithValue(tmp)],
        child: MaterialApp(
          home: RepaintBoundary(
            key: key,
            child: PracticeScreen(stueckId: eintrag!.id, titel: 'Testetüde'),
          ),
        ),
      ));
      for (var i = 0; i < 20 && find.byType(FallingNotesView).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(FallingNotesView), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
      expect(find.byTooltip('Notenblatt zeigen'), findsOneWidget);
      await _screenshot(tester, key, 'uebungsbildschirm');
    });
  });
}

/// Kurzform für Erkennungs-Frames in diesen Tests.
DetectionFrame frame(int ms, Set<int> toene) =>
    DetectionFrame(zeit: Duration(milliseconds: ms), klingend: toene, anschlaege: toene);
