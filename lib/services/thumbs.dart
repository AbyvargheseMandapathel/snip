import 'package:flutter/services.dart';

/// Small LRU of decoded thumbnails (memory-budget friendly, see PRD §7).
class Thumbs {
  static final _cache = <String, Uint8List?>{};
  static final _pending = <String, Future<Uint8List?>>{};
  static const _max = 160;
  static const _ch = MethodChannel('snip/thumbs');

  static Future<Uint8List?> frame(String path, int timeMs, {int height = 160}) {
    final bucket = (timeMs ~/ 250) * 250;
    final key = '$path@$bucket@$height';
    if (_cache.containsKey(key)) {
      final v = _cache.remove(key);
      _cache[key] = v;
      return Future.value(v);
    }
    return _pending[key] ??= _ch
        .invokeMethod<Uint8List>('frame', {
          'path': path,
          'timeMs': bucket,
          'height': height,
        })
        .catchError((_) => null)
        .then((v) {
          _cache[key] = v;
          if (_cache.length > _max) _cache.remove(_cache.keys.first);
          _pending.remove(key);
          return v;
        });
  }
}
