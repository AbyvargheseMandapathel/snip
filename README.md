# Snip

An open-source, mobile-first short-form video editor for Android, built with Flutter and a native Media3 core.
Dark, thumb-friendly UI with a lime accent, a multi-lane timeline, keyframes, auto-captions, beat markers,
audio ducking, voiceover, text-to-speech and sound effects.

<p align="center">
  <img src="docs/images/editor.png" width="240" alt="Editor"/>
  <img src="docs/images/filters.png" width="240" alt="Filters"/>
  <img src="docs/images/home.png" width="240" alt="Home"/>
</p>

> **Status: early / pre-release.** The Dart layer is analyzed and unit-tested. The Android native paths
> (export, captions, beat detection, recording, TTS) compile but have **not yet been verified on a physical device**.
> Please test on hardware and open issues. See [Known limitations](#known-limitations).

## Features

| Area | What you get |
|---|---|
| Timeline | Main track + up to 4 audio lanes + text lane, pinch/zoom, split, trim, duplicate, reorder, 60-step undo/redo |
| Clip tools | Speed, volume, fades, rotate, mirror, fill/fit, per-clip transitions (preview) |
| Look | 12 filter presets with live frame thumbnails and intensity, brightness / contrast / saturation |
| Keyframes | Position, scale, rotation, opacity with smoothstep easing; same math in preview and export |
| Text | Bundled fonts, colors, outline, animation presets |
| Auto-captions | On-device `SpeechRecognizer`, chunked at silences, editable caption lines |
| Beats | Onset + tempo detection, phase-locked grid, "sync clips to beats" |
| Audio | Voiceover recording, auto-ducking music under speech, music import, extract audio from video |
| Speech & SFX | Text-to-speech via the system engine, 16 synthesized sound effects |
| Templates | 5 built-ins, plus save / import / share your own as JSON |
| Export | Media3 Transformer in a foreground service; aspect presets, saved to `Movies/Snip` |
| Projects | JSON project graph, atomic autosave |

### Screenshots

| | | |
|---|---|---|
| ![](docs/images/clip-tools.png) | ![](docs/images/keyframes.png) | ![](docs/images/text.png) |
| Clip tools | Keyframes | Text |
| ![](docs/images/captions.png) | ![](docs/images/beats.png) | ![](docs/images/audio.png) |
| Captions | Beat markers | Audio |
| ![](docs/images/templates.png) | ![](docs/images/export.png) | |
| Templates | Export | |

Screenshots are headless renders of the real widgets using generated placeholder images (not device captures).
Regenerate them with `flutter test tool/screenshots --update-goldens`.

## Architecture

```mermaid
flowchart LR
  UI[Flutter UI<br/>screens + widgets] --> C[EditorController<br/>ChangeNotifier]
  C --> P[(Project JSON graph)]
  C --> PE[PlaybackEngine<br/>master clock]
  PE --> VP[video_player per clip]
  C --> S[Services<br/>captions, beats, voice, tts, export]
  S -- MethodChannels --> N[Kotlin core]
  N --> M3[Media3 Transformer<br/>foreground service]
  N --> SR[SpeechRecognizer / MediaRecorder / TextToSpeech]
```

- **Project graph**: a plain JSON document (`lib/models/project.dart`) is the single source of truth.
- **Shared math**: filters (`Grade`), keyframes (`Keyframe.sample`) and the ducking envelope (`DuckEnvelope`)
  are defined in Dart and mirrored in Kotlin so preview and export agree.
- **Native shell**: channels `snip/export`, `export_events`, `thumbs`, `captions`, `beats`, `voice`, `tts`.

### Project structure

```
lib/
  models/      project graph, color math, ducking, templates
  services/    storage, templates, thumbnails, export, captions, beats, voice, tts, sfx
  state/       EditorController, PlaybackEngine
  screens/     home, editor, export
  widgets/     preview, timeline, panels
android/app/src/main/kotlin/com/snip/app/
               MainActivity, ExportService, CaptionEngine, TtsEngine
tool/screenshots/  golden-test screenshot generator
test/              model and export-spec tests
```

## Getting started

Requirements: Flutter 3.47+ (Dart 3.13+), Android SDK 37, a device or emulator on Android 7.0+ (API 24).

```bash
flutter pub get
flutter run                 # debug on a connected device
flutter build apk --release
flutter analyze
flutter test
```

Auto-captions need Android 13+ and an offline speech language pack. Microphone and notification
permissions are requested on first use.

## Known limitations

- Waveforms are pseudo-generated, not decoded from audio.
- Transitions are preview-only; they are not applied in export.
- Letterbox background color is not applied in export (black).
- Caption timing within a chunk is estimated proportionally.
- Original video audio is not ducked, only music.
- Keyframes apply to clips only, not text. Templates exclude audio.
- Sound effects are synthesized, not recorded samples.
- Not built: overlay / PIP tracks, 4K export, AI tools.

## Roadmap

Device verification of all native paths, real waveform decoding, transitions in export, PIP tracks, text keyframes.

## Contributing

Issues and pull requests are welcome. By contributing you agree your work is licensed under AGPL-3.0-or-later. Run `flutter analyze` and `flutter test` before submitting, and
regenerate screenshots if you change the UI.

## License

Snip is free software, licensed under the **GNU Affero General Public License v3.0 or later**
([AGPL-3.0-or-later](LICENSE)). You may use, study, modify and redistribute it, but derivative works,
including ones offered over a network, must be released under the same license with source available.
Copyright and authorship are recorded in [NOTICE](NOTICE); please keep that attribution in forks.

## Credits

Built on [Flutter](https://flutter.dev) (BSD-3-Clause), [AndroidX Media3](https://developer.android.com/media/media3) (Apache-2.0),
[Lucide](https://lucide.dev) icons (ISC) and bundled Google Fonts (SIL OFL 1.1).
These are compatible with AGPL-3.0 and keep their own licenses.
