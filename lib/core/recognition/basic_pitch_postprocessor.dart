// Nachverarbeitung der Ausgaben von Spotifys Basic Pitch.
//
// Das Modell bekommt 2 Sekunden Audio (43 844 Samples bei 22 050 Hz) und
// liefert pro Frame (≈ 11,6 ms, 172 Frames) und Taste (88) zwei
// Wahrscheinlichkeiten:
//   note  – Ton klingt
//   onset – Ton wird angeschlagen
// Da die App live arbeitet, wird das Modell in kurzen Abständen auf das
// jeweils letzte 2-Sekunden-Fenster angewendet. Ausgewertet werden nur die
// neuesten Frames, wobei die allerletzten (Randeffekte) ausgelassen werden.
//
// Diese Klasse ist reine Dart-Logik und deshalb ohne Gerät testbar.

class BasicPitchPostprocessor {
  static const sampleRate = 22050;
  static const fensterSamples = 43844;
  static const frames = 172;
  static const fps = sampleRate / 256; // ≈ 86 Frames pro Sekunde

  /// Ab dieser Wahrscheinlichkeit gilt ein Ton als klingend.
  final double notenSchwelle;

  /// Ab dieser Wahrscheinlichkeit gilt ein Anschlag.
  final double anschlagSchwelle;

  /// So viele Frames am Fensterende werden wegen Randeffekten ignoriert.
  final int randFrames;

  BasicPitchPostprocessor({
    this.notenSchwelle = 0.3,
    this.anschlagSchwelle = 0.5,
    this.randFrames = 6,
  });

  /// Wertet die neuesten [neueFrames] Frames aus.
  /// [note] und [onset] sind [frames][88]-Matrizen.
  ({Set<int> klingend, Set<int> anschlaege}) auswerten(
      List<List<double>> note, List<List<double>> onset, int neueFrames) {
    final ende = note.length - randFrames;
    final start = (ende - neueFrames).clamp(1, ende);
    final klingend = <int>{};
    final anschlaege = <int>{};
    for (var t = start; t < ende; t++) {
      for (var k = 0; k < 88; k++) {
        if (note[t][k] >= notenSchwelle) klingend.add(k + 21);
        // Anschlag = lokales Maximum der Onset-Wahrscheinlichkeit.
        final o = onset[t][k];
        if (o >= anschlagSchwelle &&
            o >= onset[t - 1][k] &&
            (t + 1 >= onset.length || o >= onset[t + 1][k])) {
          anschlaege.add(k + 21);
        }
      }
    }
    // Ein Anschlag ohne klingenden Ton ist meist ein Fehlalarm.
    anschlaege.removeWhere((m) => !klingend.contains(m) && !_spaeterKlingend(note, m, ende));
    return (klingend: klingend, anschlaege: anschlaege);
  }

  bool _spaeterKlingend(List<List<double>> note, int midi, int ende) {
    final k = midi - 21;
    for (var t = ende; t < note.length; t++) {
      if (note[t][k] >= notenSchwelle) return true;
    }
    return false;
  }
}
