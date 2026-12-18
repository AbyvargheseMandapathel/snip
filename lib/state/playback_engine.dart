import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:video_player/video_player.dart';

import '../models/project.dart';
import '../models/ducking.dart';

class _Tp implements TickerProvider {
  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

/// Master-clock playback across clips. One VideoPlayerController per clip
/// (only the current/next kept alive) plus controllers for audio lane clips.
class PlaybackEngine {
  PlaybackEngine(this.getProject) {
    _ticker = _Tp().createTicker(_onTick);
  }

  final Project Function() getProject;
  DuckEnvelope? Function()? duckProvider;
  late final Ticker _ticker;
  final _ctrls = <String, VideoPlayerController>{};
  final _initFuture = <String, Future<void>>{};
  final _seeking = <String, bool>{};
  final _pendingSeek = <String, Duration>{};

  /// Timeline playhead in ms. Listened to by timeline + preview.
  final playhead = ValueNotifier<int>(0);

  /// Bumped when the active clip/controller changes so the preview rebuilds.
  final activeTick = ValueNotifier<int>(0);

  final playing = ValueNotifier<bool>(false);

  String? activeMainId;
  int _baseMs = 0;
  final _sw = Stopwatch();

  VideoPlayerController? controllerFor(String clipId) {
    final c = _ctrls[clipId];
    return (c != null && c.value.isInitialized) ? c : null;
  }

  ({int index, int start})? mainAt(int t) {
    final p = getProject();
    var s = 0;
    for (var i = 0; i < p.main.length; i++) {
      final d = p.main[i].durationMs;
      if (t < s + d || i == p.main.length - 1) return (index: i, start: s);
      s += d;
    }
    return null;
  }

  Future<void> _ensure(TClip c) {
    if (c.kind == MediaKind.image) return Future.value();
    return _initFuture[c.id] ??= () async {
      final ctrl = VideoPlayerController.file(
        File(c.path),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _ctrls[c.id] = ctrl;
      try {
        await ctrl.initialize();
        await ctrl.setLooping(false);
      } catch (_) {
        _ctrls.remove(c.id);
        _initFuture.remove(c.id);
        return;
      }
      activeTick.value++;
    }();
  }

  void _drop(String id) {
    _initFuture.remove(id);
    _ctrls.remove(id)?.dispose();
  }

  /// Called after the project graph changes (trim, speed, delete...).
  void projectChanged() {
    final p = getProject();
    final live = {...p.main.map((c) => c.id), ...p.audio.map((c) => c.id)};
    for (final id in _ctrls.keys.toList()) {
      if (!live.contains(id)) _drop(id);
    }
    if (playhead.value > p.totalMs) playhead.value = p.totalMs;
    seek(playhead.value);
  }

  Future<void> _seekCtrl(
    String id,
    VideoPlayerController c,
    Duration to,
  ) async {
    if (_seeking[id] == true) {
      _pendingSeek[id] = to;
      return;
    }
    _seeking[id] = true;
    try {
      await c.seekTo(to);
    } catch (_) {}
    _seeking[id] = false;
    final next = _pendingSeek.remove(id);
    if (next != null) _seekCtrl(id, c, next);
  }

  double _fade(TClip c, int localMs) {
    final d = c.durationMs;
    var f = 1.0;
    if (c.fadeInMs > 0 && localMs < c.fadeInMs) f = localMs / c.fadeInMs;
    if (c.fadeOutMs > 0 && localMs > d - c.fadeOutMs) {
      f = f.clamp(0, (d - localMs) / c.fadeOutMs);
    }
    return f.clamp(0.0, 1.0);
  }

  void _syncMain(int t, {required bool forceSeek}) {
    final p = getProject();
    if (p.main.isEmpty) return;
    final at = mainAt(t)!;
    final clip = p.main[at.index];
    final local = (t - at.start).clamp(0, clip.durationMs);
    final changed = activeMainId != clip.id;
    if (changed) {
      final old = activeMainId == null ? null : _ctrls[activeMainId!];
      old?.pause();
      activeMainId = clip.id;
      activeTick.value++;
    }
    if (clip.kind == MediaKind.video) {
      _ensure(clip).then((_) {
        final c = controllerFor(clip.id);
        if (c == null || activeMainId != clip.id) return;
        final src = Duration(
          milliseconds: (clip.sourceStartMs + local * clip.speed).round(),
        );
        c.setPlaybackSpeed(clip.speed);
        c.setVolume(
          clip.muted ? 0 : (clip.volume.clamp(0.0, 1.0) * _fade(clip, local)),
        );
        if (changed || forceSeek || !playing.value) {
          _seekCtrl(clip.id, c, src);
        } else {
          final drift = (c.value.position - src).inMilliseconds.abs();
          if (drift > 350) _seekCtrl(clip.id, c, src);
        }
        if (playing.value && !c.value.isPlaying) {
          c.play();
        } else if (!playing.value && c.value.isPlaying) {
          c.pause();
        }
      });
    }
    // Pre-roll next clip so cuts are seamless.
    if (playing.value && at.index + 1 < p.main.length) {
      final left = clip.durationMs - local;
      if (left < 1500) {
        final n = p.main[at.index + 1];
        _ensure(n).then((_) {
          final c = controllerFor(n.id);
          if (c != null && n.id != activeMainId) {
            _seekCtrl(n.id, c, Duration(milliseconds: n.sourceStartMs));
          }
        });
      }
    }
    // Evict controllers far from the playhead (memory budget).
    final keep = <String>{clip.id};
    if (at.index > 0) keep.add(p.main[at.index - 1].id);
    if (at.index + 1 < p.main.length) keep.add(p.main[at.index + 1].id);
    keep.addAll(p.audio.map((a) => a.id));
    for (final id in _ctrls.keys.toList()) {
      if (!keep.contains(id)) _drop(id);
    }
  }

  void _syncAudio(int t, {required bool forceSeek}) {
    final p = getProject();
    for (final a in p.audio) {
      final active = t >= a.startMs && t < a.startMs + a.durationMs;
      final c = _ctrls[a.id];
      if (active && playing.value) {
        _ensure(a).then((_) {
          final ctrl = controllerFor(a.id);
          if (ctrl == null || !playing.value) return;
          final local = playhead.value - a.startMs;
          final src = Duration(
            milliseconds: (a.sourceStartMs + local * a.speed).round(),
          );
          ctrl.setPlaybackSpeed(a.speed);
          final duck = (a.voice || a.sfx)
              ? 1.0
              : (duckProvider?.call()?.at(playhead.value) ?? 1.0);
          ctrl.setVolume(
            a.muted ? 0 : (a.volume * duck).clamp(0.0, 1.0) * _fade(a, local),
          );
          if (!ctrl.value.isPlaying) {
            _seekCtrl(a.id, ctrl, src);
            ctrl.play();
          } else if (forceSeek ||
              (ctrl.value.position - src).inMilliseconds.abs() > 400) {
            _seekCtrl(a.id, ctrl, src);
          }
        });
      } else if (c != null && c.value.isInitialized && c.value.isPlaying) {
        c.pause();
      }
    }
  }

  void seek(int t) {
    final p = getProject();
    t = t.clamp(0, p.totalMs);
    playhead.value = t;
    _baseMs = t;
    _sw
      ..reset()
      ..start();
    if (!playing.value) _sw.stop();
    _syncMain(t, forceSeek: true);
    _syncAudio(t, forceSeek: true);
  }

  void play() {
    final p = getProject();
    if (p.main.isEmpty) return;
    if (playhead.value >= p.totalMs - 30) playhead.value = 0;
    playing.value = true;
    _baseMs = playhead.value;
    _sw
      ..reset()
      ..start();
    if (!_ticker.isActive) _ticker.start();
    _syncMain(playhead.value, forceSeek: true);
    _syncAudio(playhead.value, forceSeek: true);
  }

  void pause() {
    playing.value = false;
    _sw.stop();
    if (_ticker.isActive) _ticker.stop();
    for (final c in _ctrls.values) {
      if (c.value.isInitialized && c.value.isPlaying) c.pause();
    }
  }

  void toggle() => playing.value ? pause() : play();

  void _onTick(Duration _) {
    if (!playing.value) return;
    final p = getProject();
    var t = _baseMs + _sw.elapsedMilliseconds;
    if (t >= p.totalMs) {
      playhead.value = p.totalMs;
      pause();
      return;
    }
    playhead.value = t;
    _syncMain(t, forceSeek: false);
    _syncAudio(t, forceSeek: false);
  }

  void dispose() {
    _ticker.dispose();
    for (final c in _ctrls.values) {
      c.dispose();
    }
    _ctrls.clear();
    playhead.dispose();
    activeTick.dispose();
    playing.dispose();
  }
}
