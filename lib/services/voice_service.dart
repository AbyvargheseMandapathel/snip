import 'package:flutter/services.dart';

/// Native voiceover recorder + speech-activity analysis.
class VoiceService {
  static const _v = MethodChannel('snip/voice');
  static const _b = MethodChannel('snip/beats');

  static Future<void> start(String path) =>
      _v.invokeMethod('start', {'path': path});

  /// 0..1 input level for the live meter.
  static Future<double> level() async =>
      ((await _v.invokeMethod<int>('level')) ?? 0) / 32767.0;

  /// Returns false if no valid audio was captured (e.g. stopped instantly).
  static Future<bool> stop() async =>
      (await _v.invokeMethod<bool>('stop')) ?? false;

  /// Flat [startMs, endMs, ...] voiced regions in the clip's SOURCE time.
  static Future<List<int>> speechRegions(
    String path,
    int startMs,
    int durMs,
  ) async {
    final r = await _b.invokeMethod<List<dynamic>>('activity', {
      'path': path,
      'startMs': startMs,
      'durMs': durMs,
    });
    return (r ?? []).map((e) => (e as num).toInt()).toList();
  }
}
