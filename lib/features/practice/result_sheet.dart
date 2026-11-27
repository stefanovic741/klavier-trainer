// Auswertung nach einem Durchgang: Trefferquote, Fehlerarten,
// schwierigste Takte und Tempo-Verlauf.

import 'package:material_ui/material_ui.dart';

import '../../core/following/practice_result.dart';
import '../../core/following/tempo_tracker.dart';

class ResultSheet extends StatelessWidget {
  final DurchgangsErgebnis ergebnis;
  final double zielBpm;
  final bool stufeAufgestiegen;
  final double naechsterFaktor;

  /// Wird mit der Taktnummer aufgerufen, wenn ein schwieriger Takt
  /// angetippt wird (um ihn in der Schleife zu üben).
  final void Function(int taktNummer)? taktUeben;
  final VoidCallback nochmal;

  const ResultSheet({
    super.key,
    required this.ergebnis,
    required this.zielBpm,
    required this.stufeAufgestiegen,
    required this.naechsterFaktor,
    required this.nochmal,
    this.taktUeben,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final quote = (ergebnis.trefferquote * 100).round();
    final schwer = ergebnis.schwierigsteTakte();
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Auswertung', style: t.titleLarge),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('$quote %', style: t.displayMedium?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text('Trefferquote', style: t.bodyLarge),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _Zahl(farbe: Farben.richtig, text: '${ergebnis.richtigeToene} richtig'),
              _Zahl(farbe: Farben.falsch, text: '${ergebnis.falscheToene} falsch'),
              _Zahl(farbe: Farben.verpasst, text: '${ergebnis.verpassteToene} verpasst'),
            ]),
            const SizedBox(height: 16),
            if (stufeAufgestiegen)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.trending_up),
                  title: Text('Nächste Tempostufe: ${(naechsterFaktor * 100).round()} %'),
                  subtitle: const Text('Sehr gut! Das Tempo wird beim nächsten Durchgang erhöht.'),
                ),
              ),
            Text('Schwierigste Takte', style: t.titleMedium),
            const SizedBox(height: 6),
            if (schwer.isEmpty)
              const Text('Keine Fehler – alle Takte sauber gespielt.')
            else
              Wrap(spacing: 8, children: [
                for (final nr in schwer)
                  ActionChip(
                    avatar: const Icon(Icons.repeat, size: 18),
                    label: Text('Takt $nr (${_fehlerFuer(nr)} Fehler)'),
                    onPressed: taktUeben == null ? null : () => taktUeben!(nr),
                  ),
              ]),
            const SizedBox(height: 16),
            Text('Tempo-Verlauf', style: t.titleMedium),
            Text(
              ergebnis.durchschnittBpm > 0
                  ? 'Durchschnitt ${ergebnis.durchschnittBpm.round()} BPM · Ziel ${zielBpm.round()} BPM'
                  : 'Zu wenige Töne für eine Tempomessung.',
              style: t.bodySmall,
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 140,
              child: TempoDiagramm(verlauf: ergebnis.tempoVerlauf, zielBpm: zielBpm),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: nochmal,
                icon: const Icon(Icons.replay),
                label: const Text('Weiter üben'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  int _fehlerFuer(int taktNummer) {
    final idx = ergebnis.taktNummern.indexOf(taktNummer);
    return ergebnis.fehlerProTakt[idx < 0 ? taktNummer - 1 : idx] ?? 0;
  }
}

class _Zahl extends StatelessWidget {
  final String farbe;
  final String text;
  const _Zahl({required this.farbe, required this.text});

  @override
  Widget build(BuildContext context) {
    final c = Color(int.parse('FF${farbe.substring(1)}', radix: 16));
    return Chip(
      avatar: CircleAvatar(backgroundColor: c, radius: 6),
      label: Text(text),
    );
  }
}

/// Einfaches Liniendiagramm: gemessenes Tempo über die Position im Stück,
/// gestrichelte Linie = Zieltempo.
class TempoDiagramm extends StatelessWidget {
  final List<TempoPunkt> verlauf;
  final double zielBpm;
  const TempoDiagramm({super.key, required this.verlauf, required this.zielBpm});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: _TempoMaler(verlauf, zielBpm, s.primary, s.outlineVariant, s.onSurfaceVariant),
      size: Size.infinite,
    );
  }
}

class _TempoMaler extends CustomPainter {
  final List<TempoPunkt> v;
  final double ziel;
  final Color linie, gitter, text;
  _TempoMaler(this.v, this.ziel, this.linie, this.gitter, this.text);

  @override
  void paint(Canvas canvas, Size size) {
    const links = 34.0;
    final b = size.width - links;
    final h = size.height - 4;
    final werte = [ziel, ...v.map((p) => p.bpm)];
    var minB = werte.reduce((a, c) => a < c ? a : c) * 0.85;
    var maxB = werte.reduce((a, c) => a > c ? a : c) * 1.1;
    if (maxB - minB < 10) {
      minB -= 5;
      maxB += 5;
    }
    double y(double bpm) => h - (bpm - minB) / (maxB - minB) * h;

    // Achsenbeschriftung
    for (final wert in [minB, (minB + maxB) / 2, maxB]) {
      final tp = TextPainter(
        text: TextSpan(text: '${wert.round()}', style: TextStyle(fontSize: 10, color: text)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y(wert) - tp.height / 2));
      canvas.drawLine(Offset(links, y(wert)), Offset(size.width, y(wert)), Paint()..color = gitter);
    }
    // Zieltempo gestrichelt
    final zielPaint = Paint()
      ..color = text
      ..strokeWidth = 1;
    for (var x = links; x < size.width; x += 8) {
      canvas.drawLine(Offset(x, y(ziel)), Offset(x + 4, y(ziel)), zielPaint);
    }
    if (v.length < 2) return;
    final minBeat = v.first.beat, maxBeat = v.last.beat;
    final spanne = (maxBeat - minBeat) == 0 ? 1 : maxBeat - minBeat;
    final pfad = Path();
    for (var i = 0; i < v.length; i++) {
      final x = links + (v[i].beat - minBeat) / spanne * b;
      if (i == 0) {
        pfad.moveTo(x, y(v[i].bpm));
      } else {
        pfad.lineTo(x, y(v[i].bpm));
      }
    }
    canvas.drawPath(
        pfad,
        Paint()
          ..color = linie
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_TempoMaler alt) => alt.v != v || alt.ziel != ziel;
}
