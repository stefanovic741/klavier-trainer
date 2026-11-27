// Erzeugt aus quantisierten Noten (z. B. aus einer MIDI-Datei) eine
// einfache MusicXML-Partitur mit Klaviersystem (Violin- und Bassschlüssel),
// damit OpenSheetMusicDisplay sie anzeigen kann.
//
// Vereinfachungen (für die Anzeige völlig ausreichend):
// * Pro System eine Stimme. Überlappende Noten werden gekürzt, sodass jede
//   Note spätestens beim nächsten Anschlag im selben System endet.
// * Noten werden am Taktende abgeschnitten (kein Haltebogen über den
//   Taktstrich). Innerhalb des Takts werden nicht darstellbare Dauern mit
//   Haltebögen zusammengesetzt.
// * Vorzeichen werden immer als Kreuz geschrieben.
// Wichtig: Jeder Anschlag bleibt erhalten, damit Cursor und Score Following
// exakt zu den importierten Noten passen.

import '../models/score.dart';

class MusicXmlWriter {
  /// Sechzehntel pro Viertel (MusicXML `<divisions>`).
  static const int divisions = 4;

  static const _namen = ['C', 'C', 'D', 'D', 'E', 'F', 'F', 'G', 'G', 'A', 'A', 'B'];
  static const _kreuz = [0, 1, 0, 1, 0, 0, 1, 0, 1, 0, 1, 0];

  static String schreibe({
    required String title,
    required List<ScoreNote> notes,
    required int taktZaehler,
    required int taktNenner,
    required int anzahlTakte,
    required double bpm,
  }) {
    final taktSechzehntel = (taktZaehler * 16 / taktNenner).round();
    final sb = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" '
          '"http://www.musicxml.org/dtds/partwise.dtd">')
      ..writeln('<score-partwise version="4.0">')
      ..writeln('  <work><work-title>${_esc(title)}</work-title></work>')
      ..writeln('  <part-list><score-part id="P1"><part-name>Klavier</part-name></score-part></part-list>')
      ..writeln('  <part id="P1">');

    for (var m = 0; m < anzahlTakte; m++) {
      final taktStart = m * taktSechzehntel;
      sb.writeln('    <measure number="${m + 1}">');
      if (m == 0) {
        sb
          ..writeln('      <attributes>')
          ..writeln('        <divisions>$divisions</divisions>')
          ..writeln('        <key><fifths>0</fifths></key>')
          ..writeln('        <time><beats>$taktZaehler</beats><beat-type>$taktNenner</beat-type></time>')
          ..writeln('        <staves>2</staves>')
          ..writeln('        <clef number="1"><sign>G</sign><line>2</line></clef>')
          ..writeln('        <clef number="2"><sign>F</sign><line>4</line></clef>')
          ..writeln('      </attributes>')
          ..writeln('      <direction placement="above"><direction-type><metronome>'
              '<beat-unit>quarter</beat-unit><per-minute>${bpm.round()}</per-minute>'
              '</metronome></direction-type><sound tempo="${bpm.toStringAsFixed(1)}"/></direction>');
      }
      for (final system in [1, 2]) {
        final hand = system == 1 ? Hand.rechts : Hand.links;
        if (system == 2) {
          sb.writeln('      <backup><duration>$taktSechzehntel</duration></backup>');
        }
        _schreibeSystem(sb, notes, hand, system, taktStart, taktSechzehntel);
      }
      sb.writeln('    </measure>');
    }
    sb
      ..writeln('  </part>')
      ..writeln('</score-partwise>');
    return sb.toString();
  }

  static void _schreibeSystem(StringBuffer sb, List<ScoreNote> alle, Hand hand,
      int system, int taktStart, int taktLaenge) {
    final stimme = system == 1 ? 1 : 5;
    // Noten dieses Systems im Takt, gruppiert nach Einsatz (in Sechzehnteln).
    final gruppen = <int, List<ScoreNote>>{};
    for (final n in alle) {
      if (n.hand != hand) continue;
      final s = (n.beat * divisions).round();
      if (s >= taktStart && s < taktStart + taktLaenge) {
        gruppen.putIfAbsent(s - taktStart, () => []).add(n);
      }
    }
    final einsaetze = gruppen.keys.toList()..sort();
    if (einsaetze.isEmpty) {
      sb.writeln('      <note><rest measure="yes"/><duration>$taktLaenge</duration>'
          '<voice>$stimme</voice><staff>$system</staff></note>');
      return;
    }
    var pos = 0;
    for (var i = 0; i < einsaetze.length; i++) {
      final start = einsaetze[i];
      if (start > pos) _schreibePause(sb, start - pos, stimme, system);
      final naechster = i + 1 < einsaetze.length ? einsaetze[i + 1] : taktLaenge;
      final akkord = gruppen[start]!..sort((a, b) => a.midi.compareTo(b.midi));
      var laenge = 0;
      for (final n in akkord) {
        final l = (n.duration * divisions).round();
        if (l > laenge) laenge = l;
      }
      laenge = laenge.clamp(1, naechster - start);
      final teile = zerlege(laenge);
      for (var t = 0; t < teile.length; t++) {
        for (var k = 0; k < akkord.length; k++) {
          _schreibeNote(sb, akkord[k].midi, teile[t],
              istAkkord: k > 0,
              tieStart: t < teile.length - 1,
              tieStop: t > 0,
              stimme: stimme,
              system: system);
        }
      }
      pos = start + laenge;
    }
    if (pos < taktLaenge) _schreibePause(sb, taktLaenge - pos, stimme, system);
  }

  static void _schreibePause(StringBuffer sb, int laenge, int stimme, int system) {
    for (final teil in zerlege(laenge)) {
      sb.writeln('      <note><rest/><duration>$teil</duration><voice>$stimme</voice>'
          '${_typ(teil)}<staff>$system</staff></note>');
    }
  }

  static void _schreibeNote(StringBuffer sb, int midi, int dauer,
      {required bool istAkkord,
      required bool tieStart,
      required bool tieStop,
      required int stimme,
      required int system}) {
    final stufe = midi % 12;
    final oktave = midi ~/ 12 - 1;
    final alter = _kreuz[stufe] == 1 ? '<alter>1</alter>' : '';
    final ties = StringBuffer();
    final notations = StringBuffer();
    if (tieStop) {
      ties.write('<tie type="stop"/>');
      notations.write('<tied type="stop"/>');
    }
    if (tieStart) {
      ties.write('<tie type="start"/>');
      notations.write('<tied type="start"/>');
    }
    sb.writeln('      <note>${istAkkord ? '<chord/>' : ''}'
        '<pitch><step>${_namen[stufe]}</step>$alter<octave>$oktave</octave></pitch>'
        '<duration>$dauer</duration>$ties<voice>$stimme</voice>${_typ(dauer)}'
        '${_kreuz[stufe] == 1 ? '<accidental>sharp</accidental>' : ''}'
        '<staff>$system</staff>'
        '${notations.isEmpty ? '' : '<notations>$notations</notations>'}</note>');
  }

  /// Zerlegt eine Dauer (in Sechzehnteln) in darstellbare Notenwerte.
  static List<int> zerlege(int sechzehntel) {
    const werte = [16, 12, 8, 6, 4, 3, 2, 1];
    final teile = <int>[];
    var rest = sechzehntel;
    while (rest > 0) {
      final w = werte.firstWhere((w) => w <= rest);
      teile.add(w);
      rest -= w;
    }
    return teile;
  }

  static String _typ(int sechzehntel) => switch (sechzehntel) {
        16 => '<type>whole</type>',
        12 => '<type>half</type><dot/>',
        8 => '<type>half</type>',
        6 => '<type>quarter</type><dot/>',
        4 => '<type>quarter</type>',
        3 => '<type>eighth</type><dot/>',
        2 => '<type>eighth</type>',
        _ => '<type>16th</type>',
      };

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}
