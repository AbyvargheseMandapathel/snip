import 'package:flutter/services.dart';

import '../models/project.dart';

class CaptionException implements Exception {
  final String message;
  CaptionException(this.message);
  @override
  String toString() => message;
}

class CaptionSegment {
  final int start, end;
  final String text;
  CaptionSegment(this.start, this.end, this.text);
}

class CaptionLanguage {
  final String tag, label;
  const CaptionLanguage(this.tag, this.label);
}

const captionLanguages = [
  CaptionLanguage('en-US', 'English (US)'),
  CaptionLanguage('en-IN', 'English (India)'),
  CaptionLanguage('hi-IN', 'Hindi'),
  CaptionLanguage('es-ES', 'Spanish'),
  CaptionLanguage('fr-FR', 'French'),
  CaptionLanguage('de-DE', 'German'),
  CaptionLanguage('pt-BR', 'Portuguese'),
  CaptionLanguage('ja-JP', 'Japanese'),
];

/// On-device speech-to-text via Android's offline SpeechRecognizer (API 33+,
/// audio fed from the project's own clips). No model is bundled in the APK.
class CaptionService {
  static const _ch = MethodChannel('snip/captions');

  static Future<List<CaptionSegment>> generate(
    Project p,
    String lang, {
    void Function(double)? onProgress,
  }) async {
    _ch.setMethodCallHandler((c) async {
      if (c.method == 'progress') {
        onProgress?.call((c.arguments as num).toDouble());
      }
    });
    var start = 0;
    final clips = <Map<String, dynamic>>[];
    for (final c in p.main) {
      if (c.kind == MediaKind.video && !c.muted) {
        clips.add({
          'path': c.path,
          'srcStartMs': c.sourceStartMs,
          'srcDurMs': c.sourceDurMs,
          'speed': c.speed,
          'timelineStartMs': start,
        });
      }
      start += c.durationMs;
    }
    if (clips.isEmpty) {
      throw CaptionException('No clip with audio to transcribe');
    }
    try {
      final r = await _ch.invokeMethod<List<dynamic>>('transcribe', {
        'clips': clips,
        'lang': lang,
      });
      return [
        for (final m in r ?? const [])
          CaptionSegment(
            (m['start'] as num).toInt(),
            (m['end'] as num).toInt(),
            m['text'] as String,
          ),
      ];
    } on PlatformException catch (e) {
      throw CaptionException(e.message ?? e.code);
    }
  }

  static Future<void> cancel() => _ch.invokeMethod('cancel');
}
