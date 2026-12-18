import 'package:flutter/services.dart';

class BeatResult {
  final List<int> sourceMs;
  final double bpm;
  BeatResult(this.sourceMs, this.bpm);
}

/// Native onset + tempo analysis of a clip's audio (runs off the main thread).
class BeatService {
  static const _ch = MethodChannel('snip/beats');

  static Future<BeatResult> detect(String path, int startMs, int durMs) async {
    final r = await _ch.invokeMethod<Map>('detect', {
      'path': path,
      'startMs': startMs,
      'durMs': durMs,
    });
    return BeatResult(
      ((r?['beats'] as List?) ?? []).map((e) => (e as num).toInt()).toList(),
      (r?['bpm'] as num?)?.toDouble() ?? 0,
    );
  }
}
