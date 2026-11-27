// Datenklassen der Bibliothek: ein Eintrag pro importiertem Stück plus
// gespeicherter Übungsfortschritt.

/// Zusammenfassung eines einzelnen Übungsdurchgangs (wird dauerhaft
/// gespeichert, um den Fortschritt pro Stück zu zeigen).
class SessionSummary {
  final DateTime datum;

  /// Trefferquote 0..1.
  final double trefferquote;

  /// Durchschnittlich gemessenes Tempo in BPM (0, wenn nicht messbar).
  final double durchschnittBpm;

  /// Tempostufe relativ zum Originaltempo (z. B. 0.6 = 60 %).
  final double tempoFaktor;

  /// 'beide', 'rechts' oder 'links'.
  final String haende;

  /// 'warten' oder 'mitlaufen'.
  final String modus;

  /// Taktnummern mit den meisten Fehlern (schwierigste zuerst).
  final List<int> schwierigsteTakte;

  const SessionSummary({
    required this.datum,
    required this.trefferquote,
    required this.durchschnittBpm,
    required this.tempoFaktor,
    required this.haende,
    required this.modus,
    required this.schwierigsteTakte,
  });

  Map<String, dynamic> toJson() => {
        'datum': datum.toIso8601String(),
        'trefferquote': trefferquote,
        'durchschnittBpm': durchschnittBpm,
        'tempoFaktor': tempoFaktor,
        'haende': haende,
        'modus': modus,
        'schwierigsteTakte': schwierigsteTakte,
      };

  factory SessionSummary.fromJson(Map<String, dynamic> j) => SessionSummary(
        datum: DateTime.parse(j['datum'] as String),
        trefferquote: (j['trefferquote'] as num).toDouble(),
        durchschnittBpm: (j['durchschnittBpm'] as num?)?.toDouble() ?? 0,
        tempoFaktor: (j['tempoFaktor'] as num?)?.toDouble() ?? 1,
        haende: j['haende'] as String? ?? 'beide',
        modus: j['modus'] as String? ?? 'warten',
        schwierigsteTakte:
            (j['schwierigsteTakte'] as List?)?.map((e) => (e as num).toInt()).toList() ?? [],
      );
}

/// Ein Stück in der Bibliothek.
class LibraryEntry {
  final String id;
  final String titel;

  /// Name der gespeicherten Kopie im App-Ordner (z. B. `<id>.mxl`).
  final String dateiname;

  /// Ursprünglicher Dateiname beim Import.
  final String originalName;
  final DateTime importiertAm;
  final DateTime? zuletztGeuebt;

  /// Takt-Index, an dem zuletzt geübt wurde (zum Weitermachen).
  final int letzterTakt;
  final List<SessionSummary> sitzungen;

  const LibraryEntry({
    required this.id,
    required this.titel,
    required this.dateiname,
    required this.originalName,
    required this.importiertAm,
    this.zuletztGeuebt,
    this.letzterTakt = 0,
    this.sitzungen = const [],
  });

  /// Beste bisher erreichte Trefferquote (oder null, wenn nie geübt).
  double? get besteTrefferquote => sitzungen.isEmpty
      ? null
      : sitzungen.map((s) => s.trefferquote).reduce((a, b) => a > b ? a : b);

  LibraryEntry copyWith({
    String? titel,
    DateTime? zuletztGeuebt,
    int? letzterTakt,
    List<SessionSummary>? sitzungen,
  }) =>
      LibraryEntry(
        id: id,
        titel: titel ?? this.titel,
        dateiname: dateiname,
        originalName: originalName,
        importiertAm: importiertAm,
        zuletztGeuebt: zuletztGeuebt ?? this.zuletztGeuebt,
        letzterTakt: letzterTakt ?? this.letzterTakt,
        sitzungen: sitzungen ?? this.sitzungen,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'titel': titel,
        'dateiname': dateiname,
        'originalName': originalName,
        'importiertAm': importiertAm.toIso8601String(),
        'zuletztGeuebt': zuletztGeuebt?.toIso8601String(),
        'letzterTakt': letzterTakt,
        'sitzungen': sitzungen.map((s) => s.toJson()).toList(),
      };

  factory LibraryEntry.fromJson(Map<String, dynamic> j) => LibraryEntry(
        id: j['id'] as String,
        titel: j['titel'] as String,
        dateiname: j['dateiname'] as String,
        originalName: j['originalName'] as String? ?? j['dateiname'] as String,
        importiertAm: DateTime.parse(j['importiertAm'] as String),
        zuletztGeuebt: j['zuletztGeuebt'] == null
            ? null
            : DateTime.parse(j['zuletztGeuebt'] as String),
        letzterTakt: (j['letzterTakt'] as num?)?.toInt() ?? 0,
        sitzungen: (j['sitzungen'] as List? ?? [])
            .map((e) => SessionSummary.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
