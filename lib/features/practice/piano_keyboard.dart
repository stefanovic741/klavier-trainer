// Klaviatur-Ansicht: zeigt erwartete Tasten (rechte Hand blau, linke Hand
// orange), richtig gespielte (grün) und falsche (rot). Der Tonumfang passt
// sich dem Stück an.
//
// [TastenGeometrie] berechnet die Lage jeder Taste. Die Klavier-Animation
// (fallende Noten) nutzt dieselbe Geometrie, damit die Balken genau über
// den richtigen Tasten landen.

import 'package:material_ui/material_ui.dart';

import '../../core/following/practice_result.dart';

/// Farben der beiden Hände (Klaviatur und Animation).
class HandFarben {
  static const rechts = Color(0xFF42A5F5);
  static const links = Color(0xFFFFA726);
}

Color hexFarbe(String h) => Color(int.parse('FF${h.substring(1)}', radix: 16));

/// Horizontale Lage der Tasten für eine gegebene Breite.
class TastenGeometrie {
  final int von;
  final int bis;
  final double breite;

  late final List<int> weisse = [for (var m = von; m <= bis; m++) if (!istSchwarz(m)) m];
  late final double weissBreite = weisse.isEmpty ? 0 : breite / weisse.length;
  late final Map<int, int> _weissIndex = {for (var i = 0; i < weisse.length; i++) weisse[i]: i};

  TastenGeometrie({required this.von, required this.bis, required this.breite});

  static bool istSchwarz(int midi) => const {1, 3, 6, 8, 10}.contains(midi % 12);

  /// Linke Kante und Breite der Taste (schwarze Tasten sind schmaler und
  /// liegen zwischen den weißen). null, wenn außerhalb des Bereichs.
  (double, double)? spalte(int midi) {
    if (midi < von || midi > bis) return null;
    if (!istSchwarz(midi)) {
      final i = _weissIndex[midi]!;
      return (i * weissBreite, weissBreite);
    }
    final links = _weissIndex[midi - 1];
    if (links == null) return null;
    return (links * weissBreite + weissBreite * 0.65, weissBreite * 0.7);
  }
}

class PianoKeyboard extends StatelessWidget {
  final int vonMidi;
  final int bisMidi;

  /// Erwartete Töne der rechten bzw. linken Hand.
  final Set<int> erwartet;
  final Set<int> erwartetLinks;
  final Set<int> erkannt;
  final Set<int> falsch;

  const PianoKeyboard({
    super.key,
    required this.vonMidi,
    required this.bisMidi,
    this.erwartet = const {},
    this.erwartetLinks = const {},
    this.erkannt = const {},
    this.falsch = const {},
  });

  /// Erweitert einen Tonumfang auf ganze Oktaven (C bis H), mindestens zwei.
  /// Stücke ab c' werden nach oben erweitert, tiefere nach unten.
  static (int, int) bereich(int lo, int hi) {
    var von = (lo ~/ 12) * 12;
    var bis = (hi ~/ 12) * 12 + 11;
    while (bis - von < 23) {
      final nachOben = (von >= 60 && bis < 108) || von <= 21;
      if (nachOben) {
        bis += 12;
      } else {
        von -= 12;
      }
    }
    return (von.clamp(21, 108), bis.clamp(21, 108));
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Klaviatur',
      child: CustomPaint(
        painter: _TastenMaler(
          von: vonMidi,
          bis: bisMidi,
          erwartet: erwartet,
          erwartetLinks: erwartetLinks,
          erkannt: erkannt,
          falsch: falsch,
          rand: Theme.of(context).colorScheme.outline,
          schrift: DefaultTextStyle.of(context).style.fontFamily,
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _TastenMaler extends CustomPainter {
  final int von, bis;
  final Set<int> erwartet, erwartetLinks, erkannt, falsch;
  final Color rand;
  final String? schrift;

  _TastenMaler({
    this.schrift,
    required this.von,
    required this.bis,
    required this.erwartet,
    required this.erwartetLinks,
    required this.erkannt,
    required this.falsch,
    required this.rand,
  });

  Color? _farbe(int midi) {
    final erw = erwartet.contains(midi) || erwartetLinks.contains(midi);
    if (falsch.contains(midi)) return hexFarbe(Farben.falsch);
    if (erw && erkannt.contains(midi)) return hexFarbe(Farben.richtig);
    if (erwartetLinks.contains(midi)) return HandFarben.links;
    if (erwartet.contains(midi)) return HandFarben.rechts;
    if (erkannt.contains(midi)) return Colors.grey.shade500;
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final g = TastenGeometrie(von: von, bis: bis, breite: size.width);
    if (g.weisse.isEmpty) return;
    final strich = Paint()
      ..color = rand
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    // Weiße Tasten
    for (final m in g.weisse) {
      final (x, w) = g.spalte(m)!;
      final r = Rect.fromLTWH(x, 0, w, size.height);
      canvas.drawRect(r, Paint()..color = _farbe(m) ?? Colors.white);
      canvas.drawRect(r, strich);
      // C-Beschriftung zur Orientierung
      if (m % 12 == 0 && w > 9) {
        final tp = TextPainter(
          text: TextSpan(text: 'C${m ~/ 12 - 1}', style: TextStyle(fontFamily: schrift, fontSize: w * 0.38, color: Colors.black54)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + (w - tp.width) / 2, size.height - tp.height - 2));
      }
    }
    // Schwarze Tasten darüber
    for (var m = von; m <= bis; m++) {
      if (!TastenGeometrie.istSchwarz(m)) continue;
      final s = g.spalte(m);
      if (s == null) continue;
      final r = Rect.fromLTWH(s.$1, 0, s.$2, size.height * 0.62);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(2)),
          Paint()..color = _farbe(m) ?? Colors.black87);
    }
  }

  @override
  bool shouldRepaint(_TastenMaler alt) =>
      alt.von != von ||
      alt.bis != bis ||
      !_gleich(alt.erwartet, erwartet) ||
      !_gleich(alt.erwartetLinks, erwartetLinks) ||
      !_gleich(alt.erkannt, erkannt) ||
      !_gleich(alt.falsch, falsch);

  static bool _gleich(Set<int> a, Set<int> b) => a.length == b.length && a.containsAll(b);
}
