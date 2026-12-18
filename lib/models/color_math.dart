import 'dart:ui';

import 'project.dart';

/// Effective grade for a clip after combining its preset (scaled by intensity)
/// with the manual Adjust sliders. Same numbers drive preview and export.
class Grade {
  final double brightness, contrast, saturation, r, g, b;
  const Grade(
    this.brightness,
    this.contrast,
    this.saturation,
    this.r,
    this.g,
    this.b,
  );

  bool get isNeutral =>
      brightness == 0 &&
      contrast == 0 &&
      saturation == 0 &&
      r == 1 &&
      g == 1 &&
      b == 1;

  static Grade of(TClip c) {
    final f = filterById(c.filterId);
    final k = c.filterIntensity.clamp(0.0, 1.0);
    double l(double v, [double n = 0]) => n + (v - n) * k;
    return Grade(
      (l(f.brightness) + c.brightness).clamp(-1.0, 1.0),
      (l(f.contrast) + c.contrast).clamp(-1.0, 1.0),
      (l(f.saturation) + c.saturation).clamp(-1.0, 1.0),
      l(f.r, 1),
      l(f.g, 1),
      l(f.b, 1),
    );
  }

  Map<String, double> toJson() => {
    'brightness': brightness,
    'contrast': contrast,
    'saturation': saturation,
    'r': r,
    'g': g,
    'b': b,
  };

  /// 4x5 colour matrix for Flutter's [ColorFilter.matrix].
  List<double> matrix() {
    final s = 1 + saturation; // 0..2
    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    final sr = (1 - s) * lr, sg = (1 - s) * lg, sb = (1 - s) * lb;
    final c = 1 + contrast;
    final off = 0.5 * (1 - c) * 255 + brightness * 255;
    // out = C * (diag(rgb) * S * in) + off
    List<double> row(double gain, int ch) {
      final k = gain * c;
      return [
        k * (sr + (ch == 0 ? s : 0)),
        k * (sg + (ch == 1 ? s : 0)),
        k * (sb + (ch == 2 ? s : 0)),
        0,
        off,
      ];
    }

    return [...row(r, 0), ...row(g, 1), ...row(b, 2), 0, 0, 0, 1, 0];
  }

  ColorFilter? toColorFilter() =>
      isNeutral ? null : ColorFilter.matrix(matrix());
}
