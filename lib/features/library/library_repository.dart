// Speichert die Bibliothek lokal auf dem Gerät:
//   <basis>/library.json      – Liste aller Stücke inkl. Fortschritt
//   <basis>/scores/<id>.<ext> – Kopie der importierten Originaldatei
//
// Es werden keine Daten ins Internet übertragen.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../core/import/score_importer.dart';
import '../../core/models/score.dart';
import 'library_entry.dart';

class LibraryRepository {
  final Directory basis;

  /// Maximal gespeicherte Sitzungen pro Stück (ältere werden verworfen).
  static const maxSitzungen = 200;

  LibraryRepository(this.basis);

  File get _indexDatei => File(p.join(basis.path, 'library.json'));
  Directory get _scoreOrdner => Directory(p.join(basis.path, 'scores'));

  /// Lädt alle Einträge, zuletzt geübte/importierte zuerst.
  Future<List<LibraryEntry>> ladeAlle() async {
    if (!await _indexDatei.exists()) return [];
    try {
      final daten = jsonDecode(await _indexDatei.readAsString()) as List;
      final eintraege = daten
          .map((e) => LibraryEntry.fromJson(e as Map<String, dynamic>))
          .toList();
      eintraege.sort((a, b) => (b.zuletztGeuebt ?? b.importiertAm)
          .compareTo(a.zuletztGeuebt ?? a.importiertAm));
      return eintraege;
    } on FormatException {
      // Beschädigte Indexdatei sichern statt still zu überschreiben.
      await _indexDatei.copy('${_indexDatei.path}.defekt');
      return [];
    }
  }

  Future<void> _speichere(List<LibraryEntry> eintraege) async {
    await basis.create(recursive: true);
    // Erst in temporäre Datei schreiben, dann umbenennen: so bleibt die
    // Bibliothek auch bei einem Absturz während des Schreibens heil.
    final tmp = File('${_indexDatei.path}.tmp');
    await tmp.writeAsString(
        const JsonEncoder.withIndent('  ').convert(eintraege.map((e) => e.toJson()).toList()));
    await tmp.rename(_indexDatei.path);
  }

  /// Importiert eine Datei. Sie wird zuerst vollständig geparst, damit
  /// fehlerhafte Dateien gar nicht erst in der Bibliothek landen.
  Future<LibraryEntry> importiere(String originalName, Uint8List bytes,
      {DateTime? jetzt}) async {
    final score = ScoreImporter.importiere(originalName, bytes);
    final zeit = jetzt ?? DateTime.now();
    final id = '${zeit.microsecondsSinceEpoch}';
    final endung = p.extension(originalName).toLowerCase();
    final dateiname = '$id$endung';

    await _scoreOrdner.create(recursive: true);
    await File(p.join(_scoreOrdner.path, dateiname)).writeAsBytes(bytes, flush: true);

    final eintrag = LibraryEntry(
      id: id,
      titel: score.title,
      dateiname: dateiname,
      originalName: originalName,
      importiertAm: zeit,
    );
    final alle = await ladeAlle();
    await _speichere([eintrag, ...alle]);
    return eintrag;
  }

  /// Lädt und parst die gespeicherte Datei eines Eintrags.
  Future<Score> ladeScore(LibraryEntry eintrag) async {
    final datei = File(p.join(_scoreOrdner.path, eintrag.dateiname));
    if (!await datei.exists()) {
      throw const ImportException('Die gespeicherte Datei wurde nicht gefunden.');
    }
    final score = ScoreImporter.importiere(eintrag.dateiname, await datei.readAsBytes());
    // Titel aus der Bibliothek verwenden (kann umbenannt worden sein).
    return Score(
      title: eintrag.titel,
      measures: score.measures,
      notes: score.notes,
      bpm: score.bpm,
      musicXml: score.musicXml,
    );
  }

  Future<void> loesche(String id) async {
    final alle = await ladeAlle();
    final eintrag = alle.where((e) => e.id == id).firstOrNull;
    if (eintrag == null) return;
    final datei = File(p.join(_scoreOrdner.path, eintrag.dateiname));
    if (await datei.exists()) await datei.delete();
    await _speichere(alle.where((e) => e.id != id).toList());
  }

  Future<void> benenneUm(String id, String neuerTitel) async {
    final alle = await ladeAlle();
    await _speichere([
      for (final e in alle) e.id == id ? e.copyWith(titel: neuerTitel.trim()) : e,
    ]);
  }

  /// Speichert das Ergebnis eines Übungsdurchgangs.
  Future<LibraryEntry?> speichereSitzung(String id, SessionSummary sitzung,
      {required int letzterTakt}) async {
    final alle = await ladeAlle();
    LibraryEntry? aktualisiert;
    final neu = [
      for (final e in alle)
        if (e.id == id)
          aktualisiert = e.copyWith(
            zuletztGeuebt: sitzung.datum,
            letzterTakt: letzterTakt,
            sitzungen: [...e.sitzungen, sitzung].reversed.take(maxSitzungen).toList().reversed.toList(),
          )
        else
          e,
    ];
    await _speichere(neu);
    return aktualisiert;
  }
}
