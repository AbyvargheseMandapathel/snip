import 'project.dart';

/// Project-level auto-ducking settings.
class DuckSettings {
  bool enabled;
  double level; // music gain while speech is present (0..1), e.g. 0.25 ≈ -12 dB
  int attackMs; // music is already down this long BEFORE speech starts
  int releaseMs; // time for music to come back after speech ends
  bool fromVideo; // also duck under original video audio

  DuckSettings({
    this.enabled = false,
    this.level = 0.25,
    this.attackMs = 300,
    this.releaseMs = 600,
    this.fromVideo = false,
  });

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'level': level,
    'attackMs': attackMs,
    'releaseMs': releaseMs,
    'fromVideo': fromVideo,
  };

  factory DuckSettings.fromJson(Map<String, dynamic>? j) => j == null
      ? DuckSettings()
      : DuckSettings(
          enabled: j['enabled'] ?? false,
          level: (j['level'] as num?)?.toDouble() ?? 0.25,
          attackMs: j['attackMs'] ?? 300,
          releaseMs: j['releaseMs'] ?? 600,
          fromVideo: j['fromVideo'] ?? false,
        );
}

/// Music gain curve over the whole timeline, sampled every [step] ms. The same
/// samples drive preview playback and the exported mix, so they always match.
class DuckEnvelope {
  static const step = 50;
  final List<double> gains;
  final List<({int s, int e})> regions;
  DuckEnvelope(this.gains, this.regions);

  /// Speech regions (timeline ms) that trigger ducking.
  static List<({int s, int e})> regionsOf(Project p) {
    final out = <({int s, int e})>[];
    void add(TClip c, int base) {
      final lo = base, hi = base + c.durationMs;
      final sp = c.speech;
      if (sp == null) {
        out.add((s: lo, e: hi));
        return;
      }
      for (var i = 0; i + 1 < sp.length; i += 2) {
        final s = base + ((sp[i] - c.sourceStartMs) / c.speed).round();
        final e = base + ((sp[i + 1] - c.sourceStartMs) / c.speed).round();
        final cs = s.clamp(lo, hi), ce = e.clamp(lo, hi);
        if (ce > cs) out.add((s: cs, e: ce));
      }
    }

    for (final a in p.audio.where((a) => a.voice)) {
      add(a, a.startMs);
    }
    if (p.duck.fromVideo) {
      var t = 0;
      for (final m in p.main) {
        if (m.kind == MediaKind.video && !m.muted && m.volume > 0) add(m, t);
        t += m.durationMs;
      }
    }
    return out;
  }

  static DuckEnvelope? build(Project p) {
    final d = p.duck;
    if (!d.enabled) return null;
    final regions = regionsOf(p);
    if (regions.isEmpty) return null;
    final total = p.totalMs + d.releaseMs + step;
    final n = total ~/ step + 1;
    final g = List<double>.filled(n, 1.0);
    for (var i = 0; i < n; i++) {
      final t = i * step;
      var env = 0.0;
      for (final r in regions) {
        double e;
        if (t >= r.s && t <= r.e) {
          e = 1;
        } else if (t < r.s && t >= r.s - d.attackMs) {
          e = (t - (r.s - d.attackMs)) / d.attackMs;
        } else if (t > r.e && t <= r.e + d.releaseMs) {
          e = 1 - (t - r.e) / d.releaseMs;
        } else {
          continue;
        }
        if (e > env) env = e;
      }
      g[i] = 1 - (1 - d.level) * env;
    }
    return DuckEnvelope(g, regions);
  }

  double at(int t) {
    if (t <= 0) return gains.first;
    final f = t / step;
    final i = f.floor();
    if (i >= gains.length - 1) return gains.last;
    final u = f - i;
    return gains[i] + (gains[i + 1] - gains[i]) * u;
  }

  /// Gains for one music clip in clip-local time (index i = i*step ms after its start).
  List<double> sliceFor(TClip a) {
    final n = a.durationMs ~/ step + 2;
    return [for (var i = 0; i < n; i++) at(a.startMs + i * step)];
  }
}
