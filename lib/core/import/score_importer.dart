// Einheitlicher Einstieg für den Datei-Import: erkennt das Format an der
// Dateiendung (und zur Sicherheit an den ersten Bytes) und ruft den
// passenden Parser auf.

import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../models/score.dart';
import 'midi_parser.dart';
import 'musicxml_parser.dart';

enum ScoreFormat { musicXml, mxl, midi }

class ScoreImporter {
  /// Erlaubte Dateiendungen (ohne Punkt, klein geschrieben).
  static const erlaubteEndungen = ['xml', 'musicxml', 'mxl', 'mid', 'midi'];

  /// Ermittelt das Format. Wirft [ImportException] bei unbekannten Dateien.
  static ScoreFormat erkenneFormat(String dateiname, Uint8List bytes) {
    // Inhalt hat Vorrang vor der Endung, falls die Datei falsch benannt ist.
    if (bytes.length >= 4) {
      final kopf = String.fromCharCodes(bytes.sublist(0, 4));
      if (kopf == 'MThd') return ScoreFormat.midi;
      if (bytes[0] == 0x50 && bytes[1] == 0x4B) return ScoreFormat.mxl; // "PK" = ZIP
    }
    final endung = p.extension(dateiname).toLowerCase().replaceFirst('.', '');
    return switch (endung) {
      'xml' || 'musicxml' => ScoreFormat.musicXml,
      'mxl' => ScoreFormat.mxl,
      'mid' || 'midi' => ScoreFormat.midi,
      _ => throw ImportException(
          'Dateityp ".$endung" wird nicht unterstützt. Erlaubt sind MusicXML (.xml, .musicxml, .mxl) und MIDI (.mid).'),
    };
  }

  /// Liest eine Datei in ein [Score]-Objekt ein.
  static Score importiere(String dateiname, Uint8List bytes) {
    if (bytes.isEmpty) throw const ImportException('Die Datei ist leer.');
    final titel = p.basenameWithoutExtension(dateiname);
    return switch (erkenneFormat(dateiname, bytes)) {
      ScoreFormat.musicXml => MusicXmlParser.parseBytes(bytes, fallbackTitle: titel),
      ScoreFormat.mxl => MusicXmlParser.parseMxl(bytes, fallbackTitle: titel),
      ScoreFormat.midi => MidiParser.parse(bytes, title: titel),
    };
  }
}
