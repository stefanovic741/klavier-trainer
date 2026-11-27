// Liest Standard-MIDI-Dateien (.mid, Format 0 und 1).
//
// MIDI enthält keine Notenschrift, sondern nur Zeitpunkte. Damit das
// Notenblatt angezeigt werden kann, werden die Noten auf ein Sechzehntel-
// Raster quantisiert und anschließend mit [MusicXmlWriter] in MusicXML
// mit Violin- und Bassschlüssel umgewandelt.
//
// Hand-Zuordnung:
// * Mehrere Spuren mit Noten: erste Spur = rechte Hand, weitere = linke Hand
//   (so exportieren die meisten Notationsprogramme Klavierstücke).
// * Nur eine Spur: Aufteilung am eingestrichenen c (MIDI 60).

import 'dart:typed_data';

import '../models/score.dart';
import 'musicxml_writer.dart';

class MidiParser {
  /// Rasterweite der Quantisierung in Vierteln (0.25 = Sechzehntel).
  static const double raster = 0.25;

  static Score parse(Uint8List bytes, {String title = 'Unbenannt'}) {
    final r = _Leser(bytes);
    if (bytes.length < 14 || r.string(4) != 'MThd') {
      throw const ImportException('Die Datei ist keine gültige MIDI-Datei.');
    }
    final headerLen = r.u32();
    final format = r.u16();
    final anzahlSpuren = r.u16();
    final division = r.u16();
    r.pos = 8 + headerLen;
    if (format > 1) {
      throw const ImportException('MIDI-Format 2 wird nicht unterstützt.');
    }
    if (division & 0x8000 != 0) {
      throw const ImportException('MIDI-Dateien mit SMPTE-Zeitbasis werden nicht unterstützt.');
    }
    final ticksProViertel = division.toDouble();

    int? tempoMikros;
    int taktZaehler = 4, taktNenner = 4;
    String? spurName;
    final spuren = <List<_RohNote>>[];

    for (var t = 0; t < anzahlSpuren && r.pos + 8 <= bytes.length; t++) {
      final kennung = r.string(4);
      final laenge = r.u32();
      final ende = r.pos + laenge;
      if (kennung != 'MTrk') {
        r.pos = ende; // unbekannte Blöcke überspringen
        continue;
      }
      final noten = <_RohNote>[];
      // Offene Noten je (Kanal, Tonhöhe): Liste von Start-Ticks.
      final offen = <int, List<int>>{};
      var tick = 0;
      var laufStatus = 0;
      while (r.pos < ende && r.pos < bytes.length) {
        tick += r.varLen();
        var status = r.u8();
        if (status < 0x80) {
          // Running Status: Statusbyte des vorigen Ereignisses wiederverwenden.
          r.pos--;
          status = laufStatus;
        }
        if (status == 0xFF) {
          final typ = r.u8();
          final len = r.varLen();
          final daten = r.bytes(len);
          if (typ == 0x51 && len == 3) {
            tempoMikros ??= (daten[0] << 16) | (daten[1] << 8) | daten[2];
          } else if (typ == 0x58 && len >= 2 && t <= 1) {
            taktZaehler = daten[0];
            taktNenner = 1 << daten[1];
          } else if (typ == 0x03 && t == 0) {
            spurName ??= String.fromCharCodes(daten).trim();
          }
        } else if (status == 0xF0 || status == 0xF7) {
          r.pos += r.varLen(); // SysEx überspringen
        } else {
          laufStatus = status;
          final art = status & 0xF0;
          final kanal = status & 0x0F;
          final d1 = r.u8();
          final d2 = (art == 0xC0 || art == 0xD0) ? 0 : r.u8();
          final schluessel = kanal * 128 + d1;
          if (art == 0x90 && d2 > 0) {
            offen.putIfAbsent(schluessel, () => []).add(tick);
          } else if (art == 0x80 || (art == 0x90 && d2 == 0)) {
            final starts = offen[schluessel];
            if (starts != null && starts.isNotEmpty) {
              final start = starts.removeAt(0);
              noten.add(_RohNote(d1, start, tick));
            }
          }
        }
      }
      // Nicht beendete Noten am Spurende abschließen.
      offen.forEach((k, starts) {
        for (final s in starts) {
          noten.add(_RohNote(k % 128, s, tick));
        }
      });
      r.pos = ende;
      if (noten.isNotEmpty) spuren.add(noten);
    }

    if (spuren.isEmpty) {
      throw const ImportException('Die MIDI-Datei enthält keine Noten.');
    }

    // Quantisieren und Händen zuordnen.
    final notes = <_QNote>[];
    for (var s = 0; s < spuren.length; s++) {
      for (final n in spuren[s]) {
        final beat = _quantisiere(n.start / ticksProViertel);
        var dauer = _quantisiere(n.ende / ticksProViertel) - beat;
        if (dauer < raster) dauer = raster;
        final Hand hand;
        if (spuren.length >= 2) {
          hand = s == 0 ? Hand.rechts : Hand.links;
        } else {
          hand = n.midi >= 60 ? Hand.rechts : Hand.links;
        }
        notes.add(_QNote(n.midi, beat, dauer, hand));
      }
    }

    // Takte gleichmäßig nach der (ersten) Taktart anlegen.
    final taktLaenge = taktZaehler * 4 / taktNenner;
    var letztesEnde = 0.0;
    for (final n in notes) {
      if (n.beat + n.dauer > letztesEnde) letztesEnde = n.beat + n.dauer;
    }
    final anzahlTakte = (letztesEnde / taktLaenge - 1e-6).ceil().clamp(1, 100000);
    final measures = [
      for (var i = 0; i < anzahlTakte; i++)
        Measure(number: i + 1, startBeat: i * taktLaenge, lengthBeats: taktLaenge),
    ];

    final bpm = tempoMikros != null ? 60000000 / tempoMikros : 120.0;
    final titel = title;

    final scoreNotes = [
      for (final n in notes)
        ScoreNote(
          midi: n.midi,
          beat: n.beat,
          // Noten enden spätestens am Taktende (siehe MusicXmlWriter).
          duration: n.dauer,
          measureIndex: (n.beat / taktLaenge + 1e-6).floor(),
          hand: n.hand,
        ),
    ];

    final xml = MusicXmlWriter.schreibe(
      title: titel,
      notes: scoreNotes,
      taktZaehler: taktZaehler,
      taktNenner: taktNenner,
      anzahlTakte: anzahlTakte,
      bpm: bpm,
    );

    return Score(
      title: titel,
      measures: measures,
      notes: scoreNotes,
      bpm: double.parse(bpm.toStringAsFixed(1)),
      musicXml: xml,
    );
  }

  static double _quantisiere(double beat) => (beat / raster).round() * raster;
}

class _RohNote {
  final int midi;
  final int start;
  final int ende;
  _RohNote(this.midi, this.start, this.ende);
}

class _QNote {
  final int midi;
  final double beat;
  final double dauer;
  final Hand hand;
  _QNote(this.midi, this.beat, this.dauer, this.hand);
}

/// Einfacher Big-Endian-Leser für MIDI-Bytes.
class _Leser {
  final Uint8List b;
  int pos = 0;
  _Leser(this.b);

  void _pruefe(int n) {
    if (pos + n > b.length) {
      throw const ImportException('Die MIDI-Datei ist unvollständig oder beschädigt.');
    }
  }

  int u8() {
    _pruefe(1);
    return b[pos++];
  }

  int u16() => (u8() << 8) | u8();
  int u32() => (u16() << 16) | u16();

  String string(int n) {
    _pruefe(n);
    final s = String.fromCharCodes(b.sublist(pos, pos + n));
    pos += n;
    return s;
  }

  List<int> bytes(int n) {
    _pruefe(n);
    final d = b.sublist(pos, pos + n);
    pos += n;
    return d;
  }

  /// MIDI-Zahl variabler Länge (7 Bit pro Byte).
  int varLen() {
    var wert = 0;
    for (var i = 0; i < 4; i++) {
      final c = u8();
      wert = (wert << 7) | (c & 0x7F);
      if (c & 0x80 == 0) break;
    }
    return wert;
  }
}
