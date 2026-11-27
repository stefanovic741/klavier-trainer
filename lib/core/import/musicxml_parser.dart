// Liest MusicXML (.xml, .musicxml) und komprimiertes MusicXML (.mxl)
// in das interne Notenmodell ein.
//
// Unterstützt werden die für Klavierstücke wichtigen Elemente:
// mehrere Systeme (<staff>), Akkorde (<chord/>), mehrere Stimmen
// (<backup>/<forward>), Haltebögen (<tie>), Vorschläge (<grace>, werden
// beim Üben übersprungen), Auftakte und Tempoangaben.

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models/score.dart';

class MusicXmlParser {
  /// Liest unkomprimiertes MusicXML aus Rohbytes (UTF-8 oder UTF-16).
  static Score parseBytes(Uint8List bytes, {String fallbackTitle = 'Unbenannt'}) {
    return parseString(dekodiereText(bytes), fallbackTitle: fallbackTitle);
  }

  /// Entpackt eine .mxl-Datei und liest die enthaltene Partitur.
  static Score parseMxl(Uint8List bytes, {String fallbackTitle = 'Unbenannt'}) {
    return parseString(entpackeMxl(bytes), fallbackTitle: fallbackTitle);
  }

  /// Liefert den MusicXML-Text aus einem .mxl-Archiv.
  static String entpackeMxl(Uint8List bytes) {
    final Archive archiv;
    try {
      archiv = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const ImportException('Die .mxl-Datei ist kein gültiges ZIP-Archiv.');
    }

    // Laut Standard verweist META-INF/container.xml auf die Hauptdatei.
    String? hauptPfad;
    final container = archiv.findFile('META-INF/container.xml');
    if (container != null) {
      final doc = XmlDocument.parse(dekodiereText(container.content));
      hauptPfad = doc
          .findAllElements('rootfile')
          .map((e) => e.getAttribute('full-path'))
          .whereType<String>()
          .firstOrNull;
    }
    ArchiveFile? datei = hauptPfad != null ? archiv.findFile(hauptPfad) : null;
    // Ersatzweise: erste XML-Datei außerhalb von META-INF.
    datei ??= archiv.files.where((f) {
      final n = f.name.toLowerCase();
      return f.isFile &&
          !n.startsWith('meta-inf/') &&
          (n.endsWith('.xml') || n.endsWith('.musicxml'));
    }).firstOrNull;
    if (datei == null) {
      throw const ImportException('Im .mxl-Archiv wurde keine Partitur gefunden.');
    }
    return dekodiereText(datei.content);
  }

  /// Dekodiert Text mit Rücksicht auf eine Byte-Order-Mark (manche
  /// Notationsprogramme exportieren UTF-16).
  static String dekodiereText(List<int> bytes) {
    if (bytes.length >= 2) {
      if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
        return _utf16(bytes.sublist(2), littleEndian: true);
      }
      if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
        return _utf16(bytes.sublist(2), littleEndian: false);
      }
    }
    var start = 0;
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      start = 3;
    }
    return utf8.decode(bytes.sublist(start), allowMalformed: true);
  }

  static String _utf16(List<int> b, {required bool littleEndian}) {
    final units = <int>[];
    for (var i = 0; i + 1 < b.length; i += 2) {
      units.add(littleEndian ? b[i] | (b[i + 1] << 8) : (b[i] << 8) | b[i + 1]);
    }
    return String.fromCharCodes(units);
  }

  /// Hauptfunktion: MusicXML-Text → Score.
  static Score parseString(String xmlText, {String fallbackTitle = 'Unbenannt'}) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(xmlText);
    } on XmlException catch (e) {
      throw ImportException('Die Datei ist kein gültiges XML: ${e.message}');
    }
    final root = doc.rootElement;
    if (root.name.local == 'score-timewise') {
      throw const ImportException(
          'MusicXML im "timewise"-Format wird nicht unterstützt. Bitte als "partwise" exportieren.');
    }
    if (root.name.local != 'score-partwise') {
      throw const ImportException('Die Datei ist keine MusicXML-Partitur.');
    }

    final titel = _text(root.getElement('work')?.getElement('work-title')) ??
        _text(root.getElement('movement-title')) ??
        fallbackTitle;

    final parts = root.findElements('part').toList();
    if (parts.isEmpty) {
      throw const ImportException('Die Partitur enthält keine Stimmen.');
    }

    final notes = <ScoreNote>[];
    var measures = <Measure>[];
    double? tempo;

    for (var p = 0; p < parts.length; p++) {
      final ergebnis = _parsePart(parts[p], p, measures.isEmpty ? null : measures);
      if (p == 0) measures = ergebnis.measures;
      notes.addAll(ergebnis.notes);
      tempo ??= ergebnis.tempo;
    }

    if (notes.isEmpty) {
      throw const ImportException('Die Partitur enthält keine spielbaren Noten.');
    }

    return Score(
      title: titel.trim(),
      measures: measures,
      notes: notes,
      bpm: tempo ?? 90,
      musicXml: xmlText,
    );
  }

  /// Liest eine einzelne `<part>`. Bei der ersten Stimme werden die Takte
  /// festgelegt, weitere Stimmen übernehmen deren Startzeiten.
  static _PartErgebnis _parsePart(
      XmlElement part, int partIndex, List<Measure>? vorgegebeneTakte) {
    final notes = <ScoreNote>[];
    final measures = <Measure>[];
    double? tempo;

    var divisions = 1.0;
    var taktLaengeAusTaktart = 4.0;
    var anzahlSysteme = 1;
    // Schlüssel pro System: 'G', 'F', 'C' …
    final schluessel = <int, String>{};
    var taktStart = 0.0;

    final taktElemente = part.findElements('measure').toList();
    for (var m = 0; m < taktElemente.length; m++) {
      final takt = taktElemente[m];
      if (vorgegebeneTakte != null && m < vorgegebeneTakte.length) {
        taktStart = vorgegebeneTakte[m].startBeat;
      }
      var pos = 0.0; // Position im Takt in Vierteln
      var maxPos = 0.0;
      var letzterEinsatz = 0.0;

      for (final el in takt.childElements) {
        switch (el.name.local) {
          case 'attributes':
            final div = double.tryParse(_text(el.getElement('divisions')) ?? '');
            if (div != null && div > 0) divisions = div;
            final st = int.tryParse(_text(el.getElement('staves')) ?? '');
            if (st != null && st > 0) anzahlSysteme = st;
            final time = el.getElement('time');
            if (time != null) {
              final beats = double.tryParse(
                  (_text(time.getElement('beats')) ?? '').split('+').first);
              final beatType = double.tryParse(_text(time.getElement('beat-type')) ?? '');
              if (beats != null && beatType != null && beatType > 0) {
                taktLaengeAusTaktart = beats * 4 / beatType;
              }
            }
            for (final clef in el.findElements('clef')) {
              final nr = int.tryParse(clef.getAttribute('number') ?? '1') ?? 1;
              final sign = _text(clef.getElement('sign'));
              if (sign != null) schluessel[nr] = sign.toUpperCase();
            }
          case 'backup':
            pos -= _dauer(el, divisions);
            if (pos < 0) pos = 0;
          case 'forward':
            pos += _dauer(el, divisions);
            if (pos > maxPos) maxPos = pos;
          case 'direction':
            tempo ??= _tempoAusDirection(el);
          case 'sound':
            tempo ??= double.tryParse(el.getAttribute('tempo') ?? '');
          case 'note':
            // Vorschläge haben keine Dauer und werden nicht abgefragt.
            if (el.getElement('grace') != null) continue;
            final istAkkord = el.getElement('chord') != null;
            final dauer = _dauer(el, divisions);
            final einsatz = istAkkord ? letzterEinsatz : pos;
            if (!istAkkord) {
              letzterEinsatz = pos;
              pos += dauer;
              if (pos > maxPos) maxPos = pos;
            }
            if (el.getElement('rest') != null) continue;
            final midi = _midiAusPitch(el.getElement('pitch'));
            if (midi == null) continue; // z. B. unpitched
            // Fortgesetzte Haltebögen sind kein neuer Anschlag.
            final istFortsetzung = el
                .findElements('tie')
                .any((t) => t.getAttribute('type') == 'stop');
            if (istFortsetzung) continue;

            final system = int.tryParse(_text(el.getElement('staff')) ?? '1') ?? 1;
            final hand = _bestimmeHand(
                partIndex: partIndex,
                anzahlSysteme: anzahlSysteme,
                system: system,
                schluessel: schluessel[system] ?? schluessel[1]);
            notes.add(ScoreNote(
              midi: midi,
              beat: taktStart + einsatz,
              duration: dauer,
              measureIndex: m,
              hand: hand,
            ));
        }
      }

      final laenge = maxPos > 1e-6 ? maxPos : taktLaengeAusTaktart;
      final nummer = int.tryParse(takt.getAttribute('number') ?? '') ?? (m + 1);
      measures.add(Measure(number: nummer, startBeat: taktStart, lengthBeats: laenge));
      taktStart += laenge;
    }

    return _PartErgebnis(measures, notes, tempo);
  }

  /// Hand-Zuordnung: Bei Klaviersystemen entscheidet das System, bei
  /// einzelnen Systemen der Schlüssel (Bassschlüssel = linke Hand).
  static Hand _bestimmeHand({
    required int partIndex,
    required int anzahlSysteme,
    required int system,
    String? schluessel,
  }) {
    if (anzahlSysteme >= 2) return system >= 2 ? Hand.links : Hand.rechts;
    if (schluessel == 'F') return Hand.links;
    if (schluessel == 'G') return Hand.rechts;
    return partIndex == 0 ? Hand.rechts : Hand.links;
  }

  static double _dauer(XmlElement el, double divisions) {
    final d = double.tryParse(_text(el.getElement('duration')) ?? '');
    return d == null ? 0 : d / divisions;
  }

  static const _stufen = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11};

  /// Rechnet `<pitch>` (step, alter, octave) in eine MIDI-Nummer um.
  static int? _midiAusPitch(XmlElement? pitch) {
    if (pitch == null) return null;
    final step = _text(pitch.getElement('step'))?.toUpperCase();
    final octave = int.tryParse(_text(pitch.getElement('octave')) ?? '');
    if (step == null || octave == null || !_stufen.containsKey(step)) return null;
    final alter = double.tryParse(_text(pitch.getElement('alter')) ?? '0') ?? 0;
    return (octave + 1) * 12 + _stufen[step]! + alter.round();
  }

  /// Tempo aus `<direction>`: `<sound tempo>` oder `<metronome>`.
  static double? _tempoAusDirection(XmlElement dir) {
    final sound = dir.getElement('sound');
    final t = double.tryParse(sound?.getAttribute('tempo') ?? '');
    if (t != null) return t;
    final metro = dir.findAllElements('metronome').firstOrNull;
    if (metro == null) return null;
    final perMinute = double.tryParse(_text(metro.getElement('per-minute')) ?? '');
    if (perMinute == null) return null;
    final unit = _text(metro.getElement('beat-unit')) ?? 'quarter';
    var faktor = switch (unit) {
      'whole' => 4.0,
      'half' => 2.0,
      'eighth' => 0.5,
      '16th' => 0.25,
      _ => 1.0,
    };
    if (metro.getElement('beat-unit-dot') != null) faktor *= 1.5;
    return perMinute * faktor;
  }

  static String? _text(XmlElement? el) {
    final t = el?.innerText.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}

class _PartErgebnis {
  final List<Measure> measures;
  final List<ScoreNote> notes;
  final double? tempo;
  _PartErgebnis(this.measures, this.notes, this.tempo);
}
