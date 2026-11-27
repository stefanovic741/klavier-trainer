// Klavier-Animation: Die Noten fallen als Balken von oben auf die Tasten.
// Erreicht ein Balken die Tastatur (untere Kante), ist die Taste dran.
// Die Balkenlänge entspricht der Notendauer.
//
// * Warten-Modus: Die Ansicht gleitet zum aktuellen Akkord und bleibt dort
//   stehen, bis er gespielt wurde.
// * Mitlaufen-Modus: Die Ansicht läuft gleichmäßig im eingestellten Tempo.
// * Ohne laufenden Durchgang lässt sich mit dem Finger vor- und
//   zurückblättern.
//
// Farben: rechte Hand blau, linke Hand orange, nicht geübte Hand blass.
// Nach dem Spielen: grün = richtig, gelb = verpasst, rot = vergriffen.

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/score.dart';
import 'piano_keyboard.dart';

/// Deutsche Notennamen (B = ais/b, H = h).
const notenNamen = ['C', 'Cis', 'D', 'Dis', 'E', 'F', 'Fis', 'G', 'Gis', 'A', 'B', 'H'];

class FallingNotesView extends StatefulWidget {
  final Score score;
  final int vonMidi;
  final int bisMidi;
  final HandSelection haende;

  /// Liefert den Beat, der gerade an der Tastatur stehen soll.
  final double Function() zielBeat;

  /// true: Position folgt exakt (Mitlaufen), false: weiches Gleiten.
  final bool gleichmaessig;

  /// Ob ein Durchgang läuft (dann kein Blättern per Finger).
  final bool laeuft;

  /// Farben bereits gespielter Schritte: Schritt-Index → (MIDI → Hex-Farbe).
  final Map<int, Map<String, String>> schrittFarben;

  /// Aktueller Schritt (wird hervorgehoben).
  final int? aktuellerSchritt;

  /// Schleife als Beat-Bereich (wird hinterlegt).
  final (double, double)? schleife;

  /// Wie viele Viertel gleichzeitig sichtbar sind.
  final double sichtBeats;

  const FallingNotesView({
    super.key,
    required this.score,
    required this.vonMidi,
    required this.bisMidi,
    required this.haende,
    required this.zielBeat,
    this.gleichmaessig = false,
    this.laeuft = false,
    this.schrittFarben = const {},
    this.aktuellerSchritt,
    this.schleife,
    this.sichtBeats = 8,
  });

  @override
  State<FallingNotesView> createState() => _FallingNotesViewState();
}

class _FallingNotesViewState extends State<FallingNotesView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<double> _position = ValueNotifier(0);
  Duration _letzterTick = Duration.zero;

  /// Verschiebung durch Blättern mit dem Finger (in Beats).
  double _blaettern = 0;

  /// Schritt-Index jeder Note (für die Ergebnisfarben).
  late List<(ScoreNote, int)> _noten;

  @override
  void initState() {
    super.initState();
    _indexiere();
    _position.value = widget.zielBeat();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void didUpdateWidget(FallingNotesView alt) {
    super.didUpdateWidget(alt);
    if (!identical(alt.score, widget.score)) _indexiere();
    if (widget.laeuft && !alt.laeuft) _blaettern = 0;
  }

  void _indexiere() {
    final liste = <(ScoreNote, int)>[];
    final steps = widget.score.steps;
    for (var i = 0; i < steps.length; i++) {
      for (final n in steps[i].notes) {
        liste.add((n, i));
      }
    }
    _noten = liste;
  }

  void _tick(Duration verstrichen) {
    final dt = (verstrichen - _letzterTick).inMicroseconds / 1e6;
    _letzterTick = verstrichen;
    final ziel = widget.zielBeat() + (widget.laeuft ? 0 : _blaettern);
    if (widget.gleichmaessig && widget.laeuft) {
      _position.value = ziel;
    } else {
      // Weiches Gleiten zum Ziel (exponentiell, ca. 150 ms).
      final schritt = (dt * 12).clamp(0.0, 1.0);
      final neu = _position.value + (ziel - _position.value) * schritt;
      if ((neu - _position.value).abs() > 1e-5) _position.value = neu;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final pxProBeat = constraints.maxHeight / widget.sichtBeats;
      return GestureDetector(
        // Hochwischen = weiter ins Stück, Runterwischen = zurück.
        onVerticalDragUpdate: widget.laeuft
            ? null
            : (d) {
                final ende = widget.score.measures.isEmpty ? 0.0 : widget.score.measures.last.endBeat;
                final basis = widget.zielBeat();
                _blaettern = (_blaettern - d.delta.dy / pxProBeat).clamp(-basis - 2, ende - basis);
              },
        child: Semantics(
          label: 'Klavier-Animation mit fallenden Noten',
          child: ClipRect(
            child: CustomPaint(
              size: Size.infinite,
              painter: _NotenMaler(
                position: _position,
                noten: _noten,
                score: widget.score,
                von: widget.vonMidi,
                bis: widget.bisMidi,
                haende: widget.haende,
                schrittFarben: widget.schrittFarben,
                aktuellerSchritt: widget.aktuellerSchritt,
                schleife: widget.schleife,
                sichtBeats: widget.sichtBeats,
                schrift: DefaultTextStyle.of(context).style.fontFamily,
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _NotenMaler extends CustomPainter {
  final ValueNotifier<double> position;
  final List<(ScoreNote, int)> noten;
  final Score score;
  final int von, bis;
  final HandSelection haende;
  final Map<int, Map<String, String>> schrittFarben;
  final int? aktuellerSchritt;
  final (double, double)? schleife;
  final double sichtBeats;

  /// Schriftart des Themes für Notennamen und Taktnummern.
  final String? schrift;

  _NotenMaler({
    this.schrift,
    required this.position,
    required this.noten,
    required this.score,
    required this.von,
    required this.bis,
    required this.haende,
    required this.schrittFarben,
    required this.aktuellerSchritt,
    required this.schleife,
    required this.sichtBeats,
  }) : super(repaint: position);

  static const _hintergrund = Color(0xFF1C1D24);

  @override
  void paint(Canvas canvas, Size size) {
    final pos = position.value;
    final pxProBeat = size.height / sichtBeats;
    final unten = size.height;
    double y(double beat) => unten - (beat - pos) * pxProBeat;
    final g = TastenGeometrie(von: von, bis: bis, breite: size.width);

    canvas.drawRect(Offset.zero & size, Paint()..color = _hintergrund);

    // Senkrechte Orientierungslinien bei jedem C und F (wie die Tastatur).
    final linie = Paint()..color = Colors.white.withValues(alpha: 0.06);
    for (var m = von; m <= bis; m++) {
      if (m % 12 == 0 || m % 12 == 5) {
        final s = g.spalte(m);
        if (s != null) canvas.drawLine(Offset(s.$1, 0), Offset(s.$1, unten), linie);
      }
    }

    // Schleifenbereich hinterlegen.
    if (schleife case (final a, final b)) {
      final r = Rect.fromLTRB(0, y(b), size.width, y(a)).intersect(Offset.zero & size);
      if (!r.isEmpty) canvas.drawRect(r, Paint()..color = Colors.white.withValues(alpha: 0.05));
    }

    // Taktlinien mit Taktnummern.
    final taktLinie = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    for (final m in score.measures) {
      final ym = y(m.startBeat);
      if (ym < -20 || ym > unten + 1) continue;
      canvas.drawLine(Offset(0, ym), Offset(size.width, ym), taktLinie);
      _text(canvas, '${m.number}', Offset(4, ym - 14), 10, Colors.white.withValues(alpha: 0.45));
    }

    // Noten-Balken
    final sichtbarBis = pos + sichtBeats + 0.5;
    for (final (n, schritt) in noten) {
      if (n.beat > sichtbarBis || n.beat + n.duration < pos - 1) continue;
      final s = g.spalte(n.midi);
      if (s == null) continue;
      final (x, w) = s;
      final schwarz = TastenGeometrie.istSchwarz(n.midi);
      final rand = schwarz ? 1.0 : 2.0;
      final oben = y(n.beat + n.duration) + 1.5; // kleine Lücke zwischen Wiederholungen
      final untenBalken = y(n.beat);
      if (untenBalken < 0) continue;
      final rect = Rect.fromLTRB(x + rand, oben, x + w - rand, untenBalken);
      final geuebt = haende.umfasst(n.hand);
      final ergebnis = schrittFarben[schritt]?['${n.midi}'];

      Color farbe;
      if (ergebnis != null) {
        farbe = hexFarbe(ergebnis);
      } else {
        farbe = n.hand == Hand.links ? HandFarben.links : HandFarben.rechts;
        // Schwarze Tasten etwas dunkler, damit man sie unterscheidet.
        if (schwarz) farbe = Color.lerp(farbe, Colors.black, 0.3)!;
      }
      if (!geuebt) farbe = farbe.withValues(alpha: 0.22);

      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(4));
      canvas.drawRRect(rr, Paint()..color = farbe);

      // Aktueller Akkord: weißer Rahmen
      if (schritt == aktuellerSchritt && geuebt) {
        canvas.drawRRect(
            rr,
            Paint()
              ..color = Colors.white
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2);
      }

      // Notenname unten im Balken
      if (rect.width >= 12 && rect.height >= 16 && geuebt) {
        final name = notenNamen[n.midi % 12];
        final groesse = (rect.width * 0.42).clamp(8.0, 13.0);
        _text(canvas, name, Offset(rect.center.dx, rect.bottom - groesse - 4), groesse,
            Colors.black.withValues(alpha: 0.75),
            zentriert: true, maxBreite: rect.width);
      }
    }

    // Anschlaglinie über der Tastatur
    canvas.drawRect(Rect.fromLTWH(0, unten - 3, size.width, 3),
        Paint()..color = Colors.white.withValues(alpha: 0.5));
  }

  void _text(Canvas c, String t, Offset o, double groesse, Color farbe,
      {bool zentriert = false, double? maxBreite}) {
    final tp = TextPainter(
      text: TextSpan(
          text: t,
          style: TextStyle(fontFamily: schrift, fontSize: groesse, color: farbe, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    if (maxBreite != null && tp.width > maxBreite) return;
    tp.paint(c, zentriert ? Offset(o.dx - tp.width / 2, o.dy) : o);
  }

  @override
  bool shouldRepaint(_NotenMaler alt) =>
      !identical(alt.noten, noten) ||
      alt.von != von ||
      alt.bis != bis ||
      alt.haende != haende ||
      !identical(alt.schrittFarben, schrittFarben) ||
      alt.aktuellerSchritt != aktuellerSchritt ||
      alt.schleife != schleife ||
      alt.sichtBeats != sichtBeats;
}
