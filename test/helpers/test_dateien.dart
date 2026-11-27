// Hilfsfunktionen, die Testdateien direkt im Code erzeugen.
// So werden keine fremden Noten mitgeliefert.

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Kleines Klavierstück in MusicXML:
/// Takt 1 (Auftakt, 1 Viertel): rechts e''
/// Takt 2 (4/4): rechts C-Dur-Akkord (c'-e'-g') als Halbe, dann d' (übergebunden),
///               links C als Ganze. Zweite Stimme über `<backup>`.
/// Takt 3: rechts Vorschlag + f', Haltebogen-Fortsetzung, links G mit Kreuz-Vorzeichen (Fis).
String beispielMusicXml({String titel = 'Testetüde'}) => '''<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <work><work-title>$titel</work-title></work>
  <part-list><score-part id="P1"><part-name>Klavier</part-name></score-part></part-list>
  <part id="P1">
    <measure number="0" implicit="yes">
      <attributes>
        <divisions>2</divisions>
        <time><beats>4</beats><beat-type>4</beat-type></time>
        <staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef>
        <clef number="2"><sign>F</sign><line>4</line></clef>
      </attributes>
      <direction><sound tempo="72"/></direction>
      <note><pitch><step>E</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><staff>1</staff></note>
    </measure>
    <measure number="1">
      <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><staff>1</staff></note>
      <note><chord/><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><staff>1</staff></note>
      <note><chord/><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><staff>1</staff></note>
      <note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration><tie type="start"/><voice>1</voice><staff>1</staff></note>
      <backup><duration>8</duration></backup>
      <note><pitch><step>C</step><octave>3</octave></pitch><duration>8</duration><voice>5</voice><staff>2</staff></note>
    </measure>
    <measure number="2">
      <note><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><tie type="stop"/><voice>1</voice><staff>1</staff></note>
      <note><grace/><pitch><step>G</step><octave>4</octave></pitch><voice>1</voice><staff>1</staff></note>
      <note><pitch><step>F</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><staff>1</staff></note>
      <note><rest/><duration>4</duration><voice>1</voice><staff>1</staff></note>
      <backup><duration>8</duration></backup>
      <note><rest/><duration>4</duration><voice>5</voice><staff>2</staff></note>
      <note><pitch><step>F</step><alter>1</alter><octave>2</octave></pitch><duration>4</duration><voice>5</voice><staff>2</staff></note>
    </measure>
  </part>
</score-partwise>''';

/// Packt MusicXML in ein .mxl-Archiv (mit META-INF/container.xml).
Uint8List alsMxl(String xml, {bool mitContainer = true}) {
  final archiv = Archive();
  if (mitContainer) {
    const container = '''<?xml version="1.0" encoding="UTF-8"?>
<container><rootfiles><rootfile full-path="noten/stueck.musicxml" media-type="application/vnd.recordare.musicxml+xml"/></rootfiles></container>''';
    archiv.add(ArchiveFile.bytes('META-INF/container.xml', utf8.encode(container)));
  }
  archiv.add(ArchiveFile.bytes('noten/stueck.musicxml', utf8.encode(xml)));
  return Uint8List.fromList(ZipEncoder().encode(archiv));
}

/// Ein Notenereignis für [baueMidi]: Tonhöhe, Start und Dauer in Ticks.
typedef MidiNote = ({int midi, int start, int dauer});

/// Erzeugt eine MIDI-Datei (Format 1). Jede Liste in [spuren] wird eine
/// eigene Spur. Nutzt Running Status und Note-On mit Velocity 0 als
/// Note-Off, um auch diese Sonderfälle des Parsers zu testen.
Uint8List baueMidi(List<List<MidiNote>> spuren,
    {int ticksProViertel = 480, int bpm = 100, int zaehler = 3, int nenner = 4}) {
  final out = BytesBuilder();
  void u16(int v) => out.add([(v >> 8) & 0xFF, v & 0xFF]);
  void u32(int v) => out.add([(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]);

  out.add(ascii.encode('MThd'));
  u32(6);
  u16(1);
  u16(spuren.length + 1);
  u16(ticksProViertel);

  List<int> varLen(int v) {
    final bytes = <int>[v & 0x7F];
    v >>= 7;
    while (v > 0) {
      bytes.insert(0, (v & 0x7F) | 0x80);
      v >>= 7;
    }
    return bytes;
  }

  void spur(List<int> daten) {
    out.add(ascii.encode('MTrk'));
    u32(daten.length);
    out.add(daten);
  }

  // Tempospur mit Tempo, Taktart und Namen.
  final mikros = 60000000 ~/ bpm;
  final log2 = {1: 0, 2: 1, 4: 2, 8: 3, 16: 4}[nenner]!;
  spur([
    0, 0xFF, 0x03, 4, ...ascii.encode('Test'),
    0, 0xFF, 0x51, 3, (mikros >> 16) & 0xFF, (mikros >> 8) & 0xFF, mikros & 0xFF,
    0, 0xFF, 0x58, 4, zaehler, log2, 24, 8,
    0, 0xFF, 0x2F, 0,
  ]);

  for (final noten in spuren) {
    final ereignisse = <(int, int, int)>[]; // (tick, midi, velocity)
    for (final n in noten) {
      ereignisse.add((n.start, n.midi, 80));
      ereignisse.add((n.start + n.dauer, n.midi, 0));
    }
    // Note-Offs vor Note-Ons zum selben Zeitpunkt.
    ereignisse.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$3.compareTo(b.$3));
    final daten = <int>[];
    var letzterTick = 0;
    var ersterStatus = true;
    for (final e in ereignisse) {
      daten.addAll(varLen(e.$1 - letzterTick));
      letzterTick = e.$1;
      if (ersterStatus) {
        daten.add(0x90); // danach nur noch Running Status
        ersterStatus = false;
      }
      daten.addAll([e.$2, e.$3]);
    }
    daten.addAll([0, 0xFF, 0x2F, 0]);
    spur(daten);
  }
  return out.toBytes();
}
