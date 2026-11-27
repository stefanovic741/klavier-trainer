// Vergleicht erwartete Töne mit erkannten Tönen.
//
// Regeln:
// * Ein Akkord gilt als richtig, wenn mindestens [schwelle] (Standard 80 %)
//   der erwarteten Töne erkannt wurden.
// * Falsche Töne sind gespielte Töne, die nicht erwartet waren. Obertöne
//   erwarteter Töne (Oktave, Duodezime, Doppeloktave) werden NICHT als
//   falsch gewertet, weil die Mikrofon-Erkennung sie manchmal meldet.
// * Im Chroma-Modus (nurTonklassen) wird oktavunabhängig verglichen.

class MatchErgebnis {
  final Set<int> richtig;
  final Set<int> fehlend;
  final Set<int> falsch;

  /// Anteil der erkannten erwarteten Töne (0..1).
  final double quote;

  /// true, wenn die Schwelle erreicht ist.
  final bool erfuellt;

  const MatchErgebnis({
    required this.richtig,
    required this.fehlend,
    required this.falsch,
    required this.quote,
    required this.erfuellt,
  });
}

class NoteMatcher {
  /// Mindestanteil erkannter Töne (0..1), einstellbar.
  final double schwelle;

  const NoteMatcher({this.schwelle = 0.8});

  /// Halbtonabstände typischer Obertöne, die als "nicht falsch" gelten.
  static const obertonAbstaende = {12, 19, 24};

  MatchErgebnis vergleiche(
    Set<int> erwartet,
    Set<int> gespielt, {
    bool nurTonklassen = false,
    Set<int> ignorieren = const {},
  }) {
    if (erwartet.isEmpty) {
      return MatchErgebnis(
        richtig: const {},
        fehlend: const {},
        falsch: _falsche(erwartet, gespielt, nurTonklassen, ignorieren),
        quote: 1,
        erfuellt: true,
      );
    }
    final Set<int> richtig;
    if (nurTonklassen) {
      final klassen = {for (final g in gespielt) g % 12};
      richtig = {for (final e in erwartet) if (klassen.contains(e % 12)) e};
    } else {
      richtig = erwartet.intersection(gespielt);
    }
    final quote = richtig.length / erwartet.length;
    return MatchErgebnis(
      richtig: richtig,
      fehlend: erwartet.difference(richtig),
      falsch: _falsche(erwartet, gespielt, nurTonklassen, ignorieren),
      quote: quote,
      // Kleine Toleranz gegen Rundungsfehler (4/5 = 0.8 genau).
      erfuellt: quote + 1e-9 >= schwelle,
    );
  }

  Set<int> _falsche(Set<int> erwartet, Set<int> gespielt, bool nurTonklassen, Set<int> ignorieren) {
    final erwarteteKlassen = {for (final e in erwartet) e % 12};
    final ignorierteKlassen = {for (final i in ignorieren) i % 12};
    return {
      for (final g in gespielt)
        if (!_istErlaubt(g, erwartet, erwarteteKlassen, ignorieren, ignorierteKlassen, nurTonklassen)) g,
    };
  }

  bool _istErlaubt(int g, Set<int> erwartet, Set<int> erwarteteKlassen, Set<int> ignorieren,
      Set<int> ignorierteKlassen, bool nurTonklassen) {
    if (nurTonklassen) {
      if (erwarteteKlassen.contains(g % 12) || ignorierteKlassen.contains(g % 12)) return true;
    } else {
      if (erwartet.contains(g) || ignorieren.contains(g)) return true;
    }
    // Oberton eines erwarteten oder noch klingenden Tons?
    for (final basis in {...erwartet, ...ignorieren}) {
      if (obertonAbstaende.contains(g - basis)) return true;
    }
    return false;
  }
}
