// Einstellungen: Akkord-Schwelle, Erkennungsmethode, Tempostufen, Anzeige.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/recognition/detection.dart';
import 'app_settings.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static const stufenVorlagen = [
    [0.6, 0.8, 1.0],
    [0.5, 0.75, 1.0],
    [0.7, 0.85, 1.0],
    [0.4, 0.6, 0.8, 1.0],
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = ref.watch(einstellungenProvider);
    void setze(AppEinstellungen neu) => ref.read(einstellungenProvider.notifier).aendern(neu);
    final t = Theme.of(context).textTheme;
    String prozent(double x) => '${(x * 100).round()} %';

    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: ListView(
        children: [
          _Ueberschrift('Erkennung'),
          RadioGroup<DetectorTyp>(
            groupValue: e.detector,
            onChanged: (v) => setze(e.copyWith(detector: v)),
            child: Column(children: [
              for (final d in DetectorTyp.values)
                RadioListTile<DetectorTyp>(
                  value: d,
                  title: Text(d.bezeichnung),
                  subtitle: Text(switch (d) {
                    DetectorTyp.basicPitch =>
                      'Spotifys Basic-Pitch-Modell auf dem Gerät. Erkennt Akkorde beider Hände zuverlässig, ca. 0,2 s Verzögerung.',
                    DetectorTyp.fftChroma =>
                      'Klassische Frequenzanalyse. Sehr schnell; vergleicht Tonklassen, Oktavfehler werden toleriert.',
                  }),
                ),
            ]),
          ),
          ListTile(
            title: Text('Akkord gilt als richtig ab ${prozent(e.akkordSchwelle)}'),
            subtitle: Slider(
              value: e.akkordSchwelle,
              min: 0.5,
              max: 1.0,
              divisions: 10,
              label: prozent(e.akkordSchwelle),
              onChanged: (v) => setze(e.copyWith(akkordSchwelle: v)),
            ),
          ),
          _Ueberschrift('Schleifen-Üben'),
          ListTile(
            title: const Text('Tempostufen'),
            subtitle: Wrap(
              spacing: 8,
              children: [
                for (final v in stufenVorlagen)
                  ChoiceChip(
                    label: Text(v.map(prozent).join(' → ')),
                    selected: _gleich(v, e.tempoStufen),
                    onSelected: (_) => setze(e.copyWith(tempoStufen: v)),
                  ),
              ],
            ),
          ),
          ListTile(
            title: Text('Nächste Stufe ab ${prozent(e.aufstiegsQuote)} Trefferquote'),
            subtitle: Slider(
              value: e.aufstiegsQuote,
              min: 0.7,
              max: 1.0,
              divisions: 6,
              label: prozent(e.aufstiegsQuote),
              onChanged: (v) => setze(e.copyWith(aufstiegsQuote: v)),
            ),
          ),
          _Ueberschrift('Anzeige'),
          ListTile(
            title: const Text('Darstellung beim Üben'),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SegmentedButton<Ansicht>(
                segments: const [
                  ButtonSegment(value: Ansicht.animation, label: Text('Klavier-Animation'), icon: Icon(Icons.piano)),
                  ButtonSegment(value: Ansicht.noten, label: Text('Notenblatt'), icon: Icon(Icons.library_music_outlined)),
                ],
                selected: {e.ansicht},
                onSelectionChanged: (s) => setze(e.copyWith(ansicht: s.first)),
              ),
            ),
          ),
          SwitchListTile(
            title: const Text('Klaviatur unter dem Notenblatt'),
            subtitle: const Text('Erwartete Tasten leuchten blau (rechts) bzw. orange (links), '
                'richtige grün, falsche rot. In der Klavier-Animation ist die Klaviatur immer sichtbar.'),
            value: e.klaviaturAnzeigen,
            onChanged: (v) => setze(e.copyWith(klaviaturAnzeigen: v)),
          ),
          ListTile(
            title: Text('Notengröße / Fallgeschwindigkeit ${prozent(e.zoom)}'),
            subtitle: Slider(
              value: e.zoom,
              min: 0.6,
              max: 1.6,
              divisions: 10,
              label: prozent(e.zoom),
              onChanged: (v) => setze(e.copyWith(zoom: v)),
            ),
          ),
          _Ueberschrift('Datenschutz'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: Text(
              'Alle Noten und Übungsdaten bleiben auf diesem Gerät. Das Mikrofonsignal wird '
              'nur live ausgewertet, nicht gespeichert und nicht übertragen. Die App benötigt '
              'keine Internetverbindung.',
              style: t.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  static bool _gleich(List<double> a, List<double> b) =>
      a.length == b.length && [for (var i = 0; i < a.length; i++) (a[i] - b[i]).abs() < 1e-9].every((x) => x);
}

class _Ueberschrift extends StatelessWidget {
  final String text;
  const _Ueberschrift(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(text,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}
