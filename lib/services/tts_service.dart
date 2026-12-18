import 'package:flutter/services.dart';

class TtsVoice {
  final String name, locale;
  final int quality;
  final bool network, missing;
  TtsVoice(this.name, this.locale, this.quality, this.network, this.missing);

  String get language => locale.split('-').first;
}

/// Remembered between uses so "Read aloud" matches the last chosen voice.
class TtsSettings {
  static String? voice;
  static double rate = 1.0;
  static double pitch = 1.0;
}

const _langNames = {
  'en': 'English',
  'hi': 'Hindi',
  'es': 'Spanish',
  'fr': 'French',
  'de': 'German',
  'pt': 'Portuguese',
  'ja': 'Japanese',
  'ko': 'Korean',
  'it': 'Italian',
  'ru': 'Russian',
  'ar': 'Arabic',
  'zh': 'Chinese',
  'ta': 'Tamil',
  'te': 'Telugu',
  'bn': 'Bengali',
  'mr': 'Marathi',
  'tr': 'Turkish',
  'nl': 'Dutch',
  'id': 'Indonesian',
};

String languageName(String code) => _langNames[code] ?? code.toUpperCase();

class TtsService {
  static const _ch = MethodChannel('snip/tts');

  /// On-device voices only (network voices need a connection and may fail offline).
  static Future<List<TtsVoice>> voices() async {
    final r = await _ch.invokeMethod<List<dynamic>>('voices');
    final list =
        [
          for (final m in r ?? const [])
            TtsVoice(
              m['name'],
              m['locale'],
              (m['quality'] as num).toInt(),
              m['network'] == true,
              m['missing'] == true,
            ),
        ].where((v) => !v.network && !v.missing).toList()..sort(
          (a, b) => a.locale.compareTo(b.locale) != 0
              ? a.locale.compareTo(b.locale)
              : b.quality.compareTo(a.quality),
        );
    return list;
  }

  static Map<String, dynamic> _args(String text, {String? path}) => {
    'text': text,
    'voice': TtsSettings.voice,
    'rate': TtsSettings.rate,
    'pitch': TtsSettings.pitch,
    'path': ?path,
  };

  static Future<void> speak(String text) =>
      _ch.invokeMethod('speak', _args(text));
  static Future<void> stop() => _ch.invokeMethod('stop');

  /// Render [text] to a WAV file at [path] using the current settings.
  static Future<String> synthesize(String text, String path) async {
    try {
      return (await _ch.invokeMethod<String>(
        'synthesize',
        _args(text, path: path),
      ))!;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Speech synthesis failed');
    }
  }
}
