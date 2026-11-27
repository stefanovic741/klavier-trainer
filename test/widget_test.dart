// Widget- und Provider-Tests für Bibliothek, Einstellungen, Klaviatur und
// Übungs-Controller (ohne WebView und Mikrofon).

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klavier_trainer/core/following/score_follower.dart';
import 'package:klavier_trainer/core/models/score.dart';
import 'package:klavier_trainer/features/library/library_providers.dart';
import 'package:klavier_trainer/features/library/library_repository.dart';
import 'package:klavier_trainer/features/library/library_screen.dart';
import 'package:klavier_trainer/features/practice/piano_keyboard.dart';
import 'package:klavier_trainer/features/practice/practice_controller.dart';
import 'package:klavier_trainer/features/settings/app_settings.dart';
import 'package:klavier_trainer/features/settings/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/test_dateien.dart';

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('klavier_widget_'));
  tearDown(() async {
    // Unter Windows können Dateien kurz gesperrt sein – nicht kritisch.
    try {
      await tmp.delete(recursive: true);
    } on FileSystemException catch (_) {}
  });

  Widget app(Widget home) => ProviderScope(
        overrides: [appVerzeichnisProvider.overrideWithValue(tmp)],
        child: MaterialApp(home: home),
      );

  testWidgets('leere Bibliothek zeigt Hinweis und Import-Knopf', (tester) async {
    await tester.pumpWidget(app(const LibraryScreen()));
    // Echte Datei-IO außerhalb der simulierten Testzeit abschließen lassen.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    expect(find.text('Noch keine Stücke'), findsOneWidget);
    expect(find.text('Noten importieren'), findsOneWidget);
  });

  testWidgets('Bibliothek listet importierte Stücke mit Datum', (tester) async {
    await tester.runAsync(() => LibraryRepository(tmp).importiere(
        'etuede.musicxml', Uint8List.fromList(utf8.encode(beispielMusicXml(titel: 'Für Elise (Übung)'))),
        jetzt: DateTime(2026, 2, 3)));
    await tester.pumpWidget(app(const LibraryScreen()));
    for (var i = 0; i < 20 && find.text('Für Elise (Übung)').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(find.text('Für Elise (Übung)'), findsOneWidget);
    expect(find.textContaining('Importiert 03.02.2026'), findsOneWidget);
  });

  testWidgets('Einstellungen ändern die Akkord-Schwelle und speichern sie', (tester) async {
    late ProviderContainer container;
    await tester.pumpWidget(ProviderScope(
      overrides: [appVerzeichnisProvider.overrideWithValue(tmp)],
      child: Consumer(builder: (context, ref, _) {
        container = ProviderScope.containerOf(context);
        return const MaterialApp(home: SettingsScreen());
      }),
    ));
    expect(find.text('Akkord gilt als richtig ab 80 %'), findsOneWidget);
    container.read(einstellungenProvider.notifier).aendern(
        container.read(einstellungenProvider).copyWith(akkordSchwelle: 0.7));
    await tester.pump();
    expect(find.text('Akkord gilt als richtig ab 70 %'), findsOneWidget);
    // Neu laden von der Platte
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    expect(AppEinstellungen.laden(tmp).akkordSchwelle, 0.7);
  });

  testWidgets('Klaviatur zeichnet sich ohne Fehler', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: 90,
          child: PianoKeyboard(vonMidi: 48, bisMidi: 83, erwartet: {60, 64}, erkannt: {60}, falsch: {61}),
        ),
      ),
    ));
    expect(find.byType(PianoKeyboard), findsOneWidget);
  });

  test('Klaviatur-Bereich wird auf ganze Oktaven, mindestens zwei, erweitert', () {
    expect(PianoKeyboard.bereich(62, 67), (60, 83));
    expect(PianoKeyboard.bereich(36, 84), (36, 95));
    expect(PianoKeyboard.bereich(21, 22).$1, 21);
  });

  group('PracticeController', () {
    late ProviderContainer c;
    setUp(() => c = ProviderContainer(overrides: [appVerzeichnisProvider.overrideWithValue(tmp)]));
    tearDown(() => c.dispose());

    Score score() => Score(
          title: 'T',
          measures: [for (var i = 0; i < 4; i++) Measure(number: i + 1, startBeat: i * 4.0, lengthBeats: 4)],
          notes: [ScoreNote(midi: 60, beat: 0, duration: 1, measureIndex: 0, hand: Hand.rechts)],
          bpm: 100,
          musicXml: '',
        );

    test('Schleife startet mit der ersten Tempostufe, ohne Schleife 100 %', () {
      final p = practiceProvider('x');
      final sub = c.listen(p, (_, _) {});
      final ctrl = c.read(p.notifier)..setzeScore(score());
      expect(c.read(p).tempoFaktor, 1.0);
      expect(c.read(p).zielBpm, 100);

      ctrl.setzeSchleife(1, 2);
      expect(c.read(p).schleifeAktiv, isTrue);
      expect(c.read(p).tempoFaktor, 0.6);
      expect(c.read(p).zielBpm, closeTo(60, 1e-9));

      ctrl.setzeSchleife(null, null);
      expect(c.read(p).schleifeAktiv, isFalse);
      expect(c.read(p).tempoFaktor, 1.0);
      sub.close();
    });

    test('Modus und Hände werden als Vorgabe gespeichert', () {
      final p = practiceProvider('y');
      final sub = c.listen(p, (_, _) {});
      c.read(p.notifier)
        ..setzeModus(FolgeModus.mitlaufen)
        ..setzeHaende(HandSelection.links);
      expect(c.read(einstellungenProvider).modus, FolgeModus.mitlaufen);
      expect(c.read(einstellungenProvider).haende, HandSelection.links);
      sub.close();
    });
  });
}
