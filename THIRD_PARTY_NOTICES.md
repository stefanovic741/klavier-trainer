# Verwendete Fremdkomponenten

Diese App bündelt zwei Komponenten anderer Projekte. Beide laufen vollständig
offline auf dem Gerät.

## OpenSheetMusicDisplay 3.0.0

- Datei: `assets/osmd/opensheetmusicdisplay.min.js`
- Quelle: https://github.com/opensheetmusicdisplay/opensheetmusicdisplay (npm-Paket `opensheetmusicdisplay`)
- Lizenz: BSD-3-Clause, vollständiger Text in `assets/osmd/LICENSE-OSMD.txt`

## Basic Pitch (Spotify), Modell ICASSP 2022

- Datei: `assets/models/basic_pitch.tflite` (Original: `basic_pitch/saved_models/icassp_2022/nmp.tflite`)
- Quelle: https://github.com/spotify/basic-pitch
- Lizenz: Apache License 2.0 – https://www.apache.org/licenses/LICENSE-2.0
- Copyright 2022 Spotify AB

Basic Pitch wurde beschrieben in: Bittner, R. M. et al., „A Lightweight
Instrument-Agnostic Model for Polyphonic Note Transcription and Multipitch
Estimation“, ICASSP 2022.

Die Dart-Pakete (Riverpod, webview_flutter, record, tflite_flutter usw.) stehen
unter ihren eigenen Lizenzen. Flutter zeigt sie in der App unter
`showLicensePage` an.
