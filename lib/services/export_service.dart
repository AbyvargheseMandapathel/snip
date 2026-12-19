import 'package:flutter/services.dart';

import '../models/color_math.dart';
import '../models/ducking.dart';
import '../models/project.dart';

class ExportOptions {
  int height; // 720, 1080
  int fps;
  bool hevc;
  ExportOptions({this.height = 1080, this.fps = 30, this.hevc = false});

  int bitrate() {
    final base = height >= 1080 ? 10e6 : 5e6;
    return (base * (fps / 30) * (hevc ? 0.65 : 1)).round();
  }
}

class ExportEvent {
  final String type; // progress | done | error
  final double progress;
  final String? path;
  final String? uri;
  final String? message;
  ExportEvent(
    this.type, {
    this.progress = 0,
    this.path,
    this.uri,
    this.message,
  });
}

/// Thin bridge to the native Media3 Transformer core (Kotlin foreground service).
class ExportService {
  static const _m = MethodChannel('snip/export');
  static const _e = EventChannel('snip/export_events');

  static Stream<ExportEvent> get events =>
      _e.receiveBroadcastStream().map((raw) {
        final m = Map<String, dynamic>.from(raw as Map);
        return ExportEvent(
          m['type'] as String,
          progress: (m['progress'] as num?)?.toDouble() ?? 0,
          path: m['path'] as String?,
          uri: m['uri'] as String?,
          message: m['message'] as String?,
        );
      });

  static (int, int) canvasSize(Project p, int height) {
    final r = p.preset.ratio;
    // Shortest side = height option (e.g. 1080p => 1080 short side).
    int w, h;
    if (r <= 1) {
      w = height;
      h = (height / r).round();
    } else {
      h = height;
      w = (height * r).round();
    }
    return (w - w % 2, h - h % 2);
  }

  static int estimateBytes(Project p, ExportOptions o) =>
      ((o.bitrate() + 128000) / 8 * (p.durationMs / 1000)).round();

  static Map<String, dynamic> buildSpec(Project p, ExportOptions o) {
    final (w, h) = canvasSize(p, o.height);
    final duck = DuckEnvelope.build(p);
    return {
      'name': p.name,
      'width': w,
      'height': h,
      'fps': o.fps,
      'hevc': o.hevc,
      'bitrate': o.bitrate(),
      'bg': p.bgColor,
      'clips': [
        for (final c in p.main)
          {
            'path': c.path,
            'image': c.kind == MediaKind.image,
            'srcStartMs': c.sourceStartMs,
            'srcDurMs': c.sourceDurMs,
            'speed': c.speed,
            'volume': c.muted ? 0.0 : c.volume,
            'fadeInMs': c.fadeInMs,
            'fadeOutMs': c.fadeOutMs,
            'rotation': c.rotation,
            'mirror': c.mirror,
            'fill': c.fill,
            'grade': Grade.of(c).toJson(),
            'keyframes': [for (final k in c.keyframes) k.toJson()],
          },
      ],
      'audio': [
        for (final a in p.audio)
          {
            'path': a.path,
            'startMs': a.startMs,
            'srcStartMs': a.sourceStartMs,
            'srcDurMs': a.sourceDurMs,
            'speed': a.speed,
            'volume': a.muted ? 0.0 : a.volume,
            'fadeInMs': a.fadeInMs,
            'fadeOutMs': a.fadeOutMs,
            'lane': a.lane,
            if (duck != null && !a.voice && !a.sfx) 'duck': duck.sliceFor(a),
          },
      ],
      'texts': [
        for (final x in p.texts)
          {
            'text': x.text,
            'sticker': x.sticker,
            'startMs': x.startMs,
            'durMs': x.durMs,
            'font': fontById(x.fontId).asset,
            'color': x.color,
            'strokeColor': x.strokeColor,
            'strokeWidth': x.strokeWidth,
            'bgColor': x.bgColor,
            'shadow': x.shadow,
            'size': x.size,
            'dx': x.dx,
            'dy': x.dy,
            'rotation': x.rotation,
            'align': x.align,
            'anim': x.anim,
          },
      ],
    };
  }

  static Future<void> start(Project p, ExportOptions o) =>
      _m.invokeMethod('start', buildSpec(p, o));
  static Future<void> cancel() => _m.invokeMethod('cancel');
}
