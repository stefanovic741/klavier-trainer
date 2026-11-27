// App-weite Einstellungen (dauerhaft gespeichert in settings.json).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/following/score_follower.dart';
import '../../core/models/score.dart';
import '../../core/recognition/detection.dart';
import '../library/library_providers.dart';

/// Wie das Stück beim Üben dargestellt wird.
enum Ansicht {
  /// Fallende Noten über der Klaviatur – ohne Notenlesen.
  animation,

  /// Klassisches Notenblatt mit Cursor.
  noten;

  String get bezeichnung => switch (this) {
        Ansicht.animation => 'Klavier-Animation',
        Ansicht.noten => 'Notenblatt',
      };
}

class AppEinstellungen {
  /// Mindestanteil erkannter Töne, damit ein Akkord als richtig gilt.
  final double akkordSchwelle;
  final DetectorTyp detector;
  final bool klaviaturAnzeigen;
  final FolgeModus modus;
  final HandSelection haende;

  /// Tempostufen für das Schleifen-Üben (Faktoren des Originaltempos).
  final List<double> tempoStufen;

  /// Trefferquote, ab der die nächste Tempostufe freigeschaltet wird.
  final double aufstiegsQuote;

  /// Zoom des Notenblatts bzw. der Animation.
  final double zoom;

  /// Darstellung beim Üben.
  final Ansicht ansicht;

  const AppEinstellungen({
    this.ansicht = Ansicht.animation,
    this.akkordSchwelle = 0.8,
    this.detector = DetectorTyp.basicPitch,
    this.klaviaturAnzeigen = true,
    this.modus = FolgeModus.warten,
    this.haende = HandSelection.beide,
    this.tempoStufen = const [0.6, 0.8, 1.0],
    this.aufstiegsQuote = 0.9,
    this.zoom = 1.0,
  });

  AppEinstellungen copyWith({
    double? akkordSchwelle,
    DetectorTyp? detector,
    bool? klaviaturAnzeigen,
    FolgeModus? modus,
    HandSelection? haende,
    List<double>? tempoStufen,
    double? aufstiegsQuote,
    double? zoom,
    Ansicht? ansicht,
  }) =>
      AppEinstellungen(
        ansicht: ansicht ?? this.ansicht,
        akkordSchwelle: akkordSchwelle ?? this.akkordSchwelle,
        detector: detector ?? this.detector,
        klaviaturAnzeigen: klaviaturAnzeigen ?? this.klaviaturAnzeigen,
        modus: modus ?? this.modus,
        haende: haende ?? this.haende,
        tempoStufen: tempoStufen ?? this.tempoStufen,
        aufstiegsQuote: aufstiegsQuote ?? this.aufstiegsQuote,
        zoom: zoom ?? this.zoom,
      );

  Map<String, dynamic> toJson() => {
        'akkordSchwelle': akkordSchwelle,
        'detector': detector.name,
        'klaviaturAnzeigen': klaviaturAnzeigen,
        'modus': modus.name,
        'haende': haende.name,
        'tempoStufen': tempoStufen,
        'aufstiegsQuote': aufstiegsQuote,
        'zoom': zoom,
        'ansicht': ansicht.name,
      };

  factory AppEinstellungen.fromJson(Map<String, dynamic> j) {
    const d = AppEinstellungen();
    T aus<T extends Enum>(List<T> werte, Object? name, T standard) =>
        werte.where((w) => w.name == name).firstOrNull ?? standard;
    return AppEinstellungen(
      akkordSchwelle: (j['akkordSchwelle'] as num?)?.toDouble() ?? d.akkordSchwelle,
      detector: aus(DetectorTyp.values, j['detector'], d.detector),
      klaviaturAnzeigen: j['klaviaturAnzeigen'] as bool? ?? d.klaviaturAnzeigen,
      modus: aus(FolgeModus.values, j['modus'], d.modus),
      haende: aus(HandSelection.values, j['haende'], d.haende),
      tempoStufen: (j['tempoStufen'] as List?)?.map((e) => (e as num).toDouble()).toList() ??
          d.tempoStufen,
      aufstiegsQuote: (j['aufstiegsQuote'] as num?)?.toDouble() ?? d.aufstiegsQuote,
      zoom: (j['zoom'] as num?)?.toDouble() ?? d.zoom,
      ansicht: aus(Ansicht.values, j['ansicht'], d.ansicht),
    );
  }

  /// Lädt die Einstellungen (Standardwerte, falls nicht vorhanden/defekt).
  static AppEinstellungen laden(Directory basis) {
    final datei = File(p.join(basis.path, 'settings.json'));
    if (!datei.existsSync()) return const AppEinstellungen();
    try {
      return AppEinstellungen.fromJson(jsonDecode(datei.readAsStringSync()) as Map<String, dynamic>);
    } catch (_) {
      return const AppEinstellungen();
    }
  }
}

class EinstellungenNotifier extends Notifier<AppEinstellungen> {
  @override
  AppEinstellungen build() => AppEinstellungen.laden(ref.watch(appVerzeichnisProvider));

  /// Ändert die Einstellungen und speichert sie sofort.
  void aendern(AppEinstellungen neu) {
    state = neu;
    final datei = File(p.join(ref.read(appVerzeichnisProvider).path, 'settings.json'));
    // Synchron: wenige Bytes, und so geht beim schnellen Beenden nichts verloren.
    datei.writeAsStringSync(jsonEncode(neu.toJson()), flush: true);
  }
}

final einstellungenProvider =
    NotifierProvider<EinstellungenNotifier, AppEinstellungen>(EinstellungenNotifier.new);
