import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'project_store.dart';

import 'package:lucide_icons_flutter/lucide_icons_300.dart';

/// Procedurally synthesised sound effects. Nothing is bundled, so there is no
/// APK growth and no licensing: each effect is rendered to a WAV on first use.
class SfxDef {
  final String id, name;
  final IconData icon;
  final List<double> Function(math.Random r) gen;
  const SfxDef(this.id, this.name, this.icon, this.gen);
}

const _sr = 44100;

double _env(double t, double a, double d) =>
    t < a ? t / a : math.exp(-(t - a) / d);
List<double> _buf(double secs) => List<double>.filled((secs * _sr).round(), 0);

/// Noise through a one-pole low-pass whose cutoff follows [cut] (Hz over 0..1).
List<double> _sweptNoise(
  math.Random r,
  double secs,
  double Function(double u) cut,
  double Function(double u) amp,
) {
  final o = _buf(secs);
  var y = 0.0;
  for (var i = 0; i < o.length; i++) {
    final u = i / o.length;
    final k = 1 - math.exp(-2 * math.pi * cut(u) / _sr);
    y += k * ((r.nextDouble() * 2 - 1) - y);
    o[i] = y * amp(u) * 3;
  }
  return o;
}

List<double> _tone(
  double secs,
  double Function(double t) freq,
  double Function(double t) amp, {
  bool square = false,
}) {
  final o = _buf(secs);
  var ph = 0.0;
  for (var i = 0; i < o.length; i++) {
    final t = i / _sr;
    ph += 2 * math.pi * freq(t) / _sr;
    final v = square ? (math.sin(ph) >= 0 ? 0.6 : -0.6) : math.sin(ph);
    o[i] = v * amp(t);
  }
  return o;
}

void _mix(
  List<double> dst,
  List<double> src, {
  double at = 0,
  double gain = 1,
}) {
  final off = (at * _sr).round();
  for (var i = 0; i < src.length && i + off < dst.length; i++) {
    dst[i + off] += src[i] * gain;
  }
}

List<double> _click(math.Random r, {double len = 0.02, double tone = 1800}) {
  final o = _buf(len);
  for (var i = 0; i < o.length; i++) {
    final t = i / _sr;
    o[i] =
        ((r.nextDouble() * 2 - 1) * 0.7 +
            math.sin(2 * math.pi * tone * t) * 0.5) *
        math.exp(-t / (len / 4));
  }
  return o;
}

List<double> _thump(double secs, double f0) => _tone(
  secs,
  (t) => f0 * (0.45 + 0.55 * math.exp(-t * 14)),
  (t) => math.exp(-t * 7),
);

final sfxLibrary = <SfxDef>[
  SfxDef(
    'whoosh',
    'Whoosh',
    LucideIcons300.wind,
    (r) => _sweptNoise(
      r,
      0.9,
      (u) => 250 + 4200 * math.sin(math.pi * u),
      (u) => math.pow(math.sin(math.pi * u), 1.6).toDouble(),
    ),
  ),
  SfxDef(
    'swoosh',
    'Swoosh',
    LucideIcons300.moveHorizontal,
    (r) => _sweptNoise(
      r,
      0.45,
      (u) => 500 + 6000 * u,
      (u) => math.sin(math.pi * u),
    ),
  ),
  SfxDef('riser', 'Riser', LucideIcons300.trendingUp, (r) {
    final n = _sweptNoise(r, 2.6, (u) => 300 + 5000 * u * u, (u) => u * u);
    final t = _tone(
      2.6,
      (t) => 180 + 1500 * math.pow(t / 2.6, 2).toDouble(),
      (t) => 0.25 * math.pow(t / 2.6, 2).toDouble(),
    );
    _mix(n, t);
    return n;
  }),
  SfxDef('impact', 'Impact', LucideIcons300.zap, (r) {
    final o = _thump(1.4, 95);
    _mix(
      o,
      _sweptNoise(
        r,
        0.35,
        (u) => 2500 * (1 - u) + 120,
        (u) => math.exp(-u * 6),
      ),
      gain: 0.7,
    );
    return o;
  }),
  SfxDef('cinehit', 'Cinematic hit', LucideIcons300.clapperboard, (r) {
    final o = _thump(2.6, 70);
    _mix(
      o,
      _sweptNoise(
        r,
        2.6,
        (u) => 1500 * (1 - u) + 150,
        (u) => math.exp(-u * 3.5),
      ),
      gain: 0.55,
    );
    _mix(o, _tone(2.6, (t) => 55, (t) => 0.35 * math.exp(-t * 2.2)));
    return o;
  }),
  SfxDef(
    'pop',
    'Pop',
    LucideIcons300.circleDot,
    (r) => _tone(
      0.16,
      (t) => 650 * math.exp(-t * 18) + 180,
      (t) => math.exp(-t * 28),
    ),
  ),
  SfxDef('click', 'Click', LucideIcons300.mousePointerClick, (r) => _click(r)),
  SfxDef('typing', 'Typing', LucideIcons300.keyboard, (r) {
    final o = _buf(1.3);
    var t = 0.05;
    while (t < 1.2) {
      _mix(
        o,
        _click(r, len: 0.025, tone: 1200 + r.nextInt(900).toDouble()),
        at: t,
        gain: 0.6 + r.nextDouble() * 0.4,
      );
      t += 0.07 + r.nextDouble() * 0.12;
    }
    return o;
  }),
  SfxDef('shutter', 'Camera shutter', LucideIcons300.camera, (r) {
    final o = _buf(0.35);
    _mix(o, _click(r, len: 0.03, tone: 2600));
    _mix(o, _click(r, len: 0.04, tone: 1400), at: 0.09, gain: 0.9);
    return o;
  }),
  SfxDef('ding', 'Ding', LucideIcons300.bellRing, (r) {
    final o = _buf(1.8);
    for (final p in const [
      (880.0, 1.0),
      (1760.0, 0.4),
      (2637.0, 0.2),
      (3322.0, 0.1),
    ]) {
      _mix(o, _tone(1.8, (t) => p.$1, (t) => p.$2 * math.exp(-t * 3.2) * 0.5));
    }
    return o;
  }),
  SfxDef('success', 'Success', LucideIcons300.circleCheck, (r) {
    final o = _buf(0.9);
    var at = 0.0;
    for (final f in const [523.25, 659.25, 783.99, 1046.5]) {
      _mix(o, _tone(0.5, (t) => f, (t) => 0.45 * _env(t, 0.005, 0.18)), at: at);
      at += 0.1;
    }
    return o;
  }),
  SfxDef('coin', 'Coin', LucideIcons300.coins, (r) {
    final o = _buf(0.5);
    _mix(o, _tone(0.07, (t) => 988, (t) => 0.5, square: true));
    _mix(
      o,
      _tone(0.4, (t) => 1319, (t) => 0.5 * math.exp(-t * 9), square: true),
      at: 0.07,
    );
    return o;
  }),
  SfxDef(
    'error',
    'Error buzz',
    LucideIcons300.circleAlert,
    (r) =>
        _tone(0.45, (t) => 140, (t) => 0.5 * (t < 0.4 ? 1 : 0), square: true),
  ),
  SfxDef(
    'zap',
    'Laser zap',
    LucideIcons300.zap,
    (r) => _tone(
      0.35,
      (t) => 2200 * math.exp(-t * 9) + 140,
      (t) => 0.7 * math.exp(-t * 6),
    ),
  ),
  SfxDef('glitch', 'Glitch', LucideIcons300.imageOff, (r) {
    final o = _buf(0.6);
    var t = 0.0;
    while (t < 0.55) {
      final len = 0.02 + r.nextDouble() * 0.05;
      final f = 200 + r.nextInt(2400).toDouble();
      final n = _tone(len, (x) => f, (x) => 0.5, square: r.nextBool());
      _mix(o, n, at: t);
      t += len + r.nextDouble() * 0.04;
    }
    return o;
  }),
  SfxDef('heartbeat', 'Heartbeat', LucideIcons300.heart, (r) {
    final o = _buf(3.0);
    for (var b = 0; b < 3; b++) {
      _mix(o, _thump(0.3, 60), at: b * 1.0);
      _mix(o, _thump(0.25, 52), at: b * 1.0 + 0.22, gain: 0.7);
    }
    return o;
  }),
];

class Sfx {
  static SfxDef byId(String id) => sfxLibrary.firstWhere((s) => s.id == id);

  /// Mono 16-bit PCM WAV bytes, peak-normalised to 0.85 with a 3 ms edge fade.
  static Uint8List wavBytes(List<double> s) {
    var peak = 0.0;
    for (final v in s) {
      if (v.abs() > peak) peak = v.abs();
    }
    final g = peak > 0 ? 0.85 / peak : 1.0;
    final edge = (0.003 * _sr).round();
    final data = ByteData(s.length * 2);
    for (var i = 0; i < s.length; i++) {
      var v = s[i] * g;
      if (i < edge) v *= i / edge;
      if (s.length - 1 - i < edge) v *= (s.length - 1 - i) / edge;
      data.setInt16(i * 2, (v.clamp(-1.0, 1.0) * 32767).round(), Endian.little);
    }
    final h = ByteData(44);
    void str(int o, String t) {
      for (var i = 0; i < 4; i++) {
        h.setUint8(o + i, t.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    h.setUint32(4, 36 + data.lengthInBytes, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little);
    h.setUint16(22, 1, Endian.little);
    h.setUint32(24, _sr, Endian.little);
    h.setUint32(28, _sr * 2, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    str(36, 'data');
    h.setUint32(40, data.lengthInBytes, Endian.little);
    return Uint8List.fromList([
      ...h.buffer.asUint8List(),
      ...data.buffer.asUint8List(),
    ]);
  }

  /// Render (once) and return the path of the effect's WAV in app storage.
  static Future<String> file(String id) async {
    final f = File('${ProjectStore.mediaDir.path}/sfx_$id.wav');
    if (!f.existsSync()) {
      final def = byId(id);
      await f.writeAsBytes(
        wavBytes(def.gen(math.Random(id.hashCode))),
        flush: true,
      );
    }
    return f.path;
  }
}
