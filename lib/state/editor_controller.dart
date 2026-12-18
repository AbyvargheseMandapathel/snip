import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';

import 'dart:io';

import '../models/project.dart';
import '../services/project_store.dart';
import 'playback_engine.dart';
import '../services/beat_service.dart';
import '../services/voice_service.dart';
import '../models/ducking.dart';
import '../services/tts_service.dart';
import '../services/sfx.dart';

import 'package:path_provider/path_provider.dart';

enum SelKind { none, main, audio, text }

const _uuid = Uuid();
String newId() => _uuid.v4().substring(0, 8);

class EditorController extends ChangeNotifier {
  EditorController(this.project) {
    engine = PlaybackEngine(() => project);
    engine.duckProvider = () => duckEnv;
    duckEnv = DuckEnvelope.build(project);
    engine.seek(0);
  }

  Project project;
  late final PlaybackEngine engine;

  SelKind selKind = SelKind.none;
  String? selId;

  /// Timeline zoom: pixels per second.
  double pxPerSec = 60;

  final _undo = <String>[];
  final _redo = <String>[];
  Timer? _saveTimer;
  bool importing = false;
  DuckEnvelope? duckEnv;
  bool recording = false;
  int _recStart = 0;
  int get recStartMs => _recStart;
  String? _recPath;
  bool analyzing = false;
  String? toast;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  TClip? get selMain => selKind == SelKind.main
      ? project.main.where((c) => c.id == selId).firstOrNull
      : null;
  TClip? get selAudio => selKind == SelKind.audio
      ? project.audio.where((c) => c.id == selId).firstOrNull
      : null;
  TextItem? get selText => selKind == SelKind.text
      ? project.texts.where((c) => c.id == selId).firstOrNull
      : null;

  // ---------- history / autosave ----------

  void checkpoint() {
    _undo.add(project.encode());
    if (_undo.length > 60) _undo.removeAt(0);
    _redo.clear();
  }

  /// Apply an edit. [record] false for continuous gestures after a checkpoint.
  void edit(void Function() fn, {bool record = true, bool reseek = true}) {
    if (record) checkpoint();
    fn();
    _afterEdit(reseek);
  }

  void _afterEdit(bool reseek) {
    duckEnv = DuckEnvelope.build(project);
    _validateSelection();
    notifyListeners();
    if (reseek) engine.projectChanged();
    _scheduleSave();
  }

  void _validateSelection() {
    final ok = switch (selKind) {
      SelKind.main => selMain != null,
      SelKind.audio => selAudio != null,
      SelKind.text => selText != null,
      SelKind.none => true,
    };
    if (!ok) {
      selKind = SelKind.none;
      selId = null;
    }
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 250), saveNow);
  }

  Future<void> saveNow() async {
    _saveTimer?.cancel();
    await ProjectStore.save(project);
  }

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(project.encode());
    project = Project.decode(_undo.removeLast());
    _afterEdit(true);
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(project.encode());
    project = Project.decode(_redo.removeLast());
    _afterEdit(true);
  }

  // ---------- selection ----------

  void select(SelKind k, String? id) {
    selKind = k;
    selId = id;
    notifyListeners();
  }

  void deselect() => select(SelKind.none, null);

  void setZoom(double v) {
    pxPerSec = v.clamp(12, 400);
    notifyListeners();
  }

  void say(String m) {
    toast = m;
    notifyListeners();
  }

  // ---------- import ----------

  Future<void> importMedia(List<XFile> files) async {
    importing = true;
    notifyListeners();
    checkpoint();
    try {
      for (final f in files) {
        final isVideo = _isVideo(f.path, f.mimeType);
        final id = newId();
        final local = await ProjectStore.importFile(f.path, id);
        if (isVideo) {
          final c = VideoPlayerController.file(File(local));
          await c.initialize();
          final dur = c.value.duration.inMilliseconds;
          await c.dispose();
          project.main.add(
            TClip(
              id: id,
              path: local,
              kind: MediaKind.video,
              sourceTotalMs: dur,
              sourceStartMs: 0,
              sourceDurMs: dur,
              name: f.name,
            ),
          );
        } else {
          project.main.add(
            TClip(
              id: id,
              path: local,
              kind: MediaKind.image,
              sourceTotalMs: 3000,
              sourceStartMs: 0,
              sourceDurMs: 3000,
              name: f.name,
            ),
          );
        }
      }
    } catch (e) {
      say('Could not import: $e');
    }
    importing = false;
    _afterEdit(true);
  }

  Future<void> importAudio(
    String path,
    String name, {
    int? startMs,
    bool voice = false,
  }) async {
    importing = true;
    notifyListeners();
    checkpoint();
    try {
      final id = newId();
      final local = await ProjectStore.importFile(path, id);
      final c = VideoPlayerController.file(File(local));
      await c.initialize();
      final dur = c.value.duration.inMilliseconds;
      await c.dispose();
      project.audio.add(
        TClip(
          id: id,
          path: local,
          kind: MediaKind.audio,
          sourceTotalMs: dur,
          sourceStartMs: 0,
          sourceDurMs: dur,
          startMs: startMs ?? engine.playhead.value,
          lane: _freeLane(startMs ?? engine.playhead.value, dur),
          voice: voice,
          name: name,
        ),
      );
      select(SelKind.audio, id);
    } catch (e) {
      say('Could not import audio: $e');
    }
    importing = false;
    _afterEdit(true);
  }

  int _freeLane(int start, int dur) {
    for (var l = 0; l < 4; l++) {
      final clash = project.audio.any(
        (a) =>
            a.lane == l &&
            a.startMs < start + dur &&
            a.startMs + a.durationMs > start,
      );
      if (!clash) return l;
    }
    return 3;
  }

  static bool _isVideo(String path, String? mime) {
    if (mime != null) return mime.startsWith('video');
    final p = path.toLowerCase();
    return p.endsWith('.mp4') ||
        p.endsWith('.mov') ||
        p.endsWith('.mkv') ||
        p.endsWith('.webm') ||
        p.endsWith('.3gp');
  }

  // ---------- main track ops ----------

  void split() {
    final t = engine.playhead.value;
    // text / audio under selection first
    if (selKind == SelKind.audio && selAudio != null) {
      final a = selAudio!;
      final local = t - a.startMs;
      if (local < 200 || local > a.durationMs - 200) {
        return say('Move playhead inside the clip');
      }
      edit(() {
        final b = a.copy(newId());
        final srcCut = (local * a.speed).round();
        b.sourceStartMs = a.sourceStartMs + srcCut;
        b.sourceDurMs = a.sourceDurMs - srcCut;
        b.startMs = a.startMs + local;
        a.sourceDurMs = srcCut;
        project.audio.insert(project.audio.indexOf(a) + 1, b);
        selId = b.id;
      });
      return;
    }
    if (selKind == SelKind.text && selText != null) {
      final x = selText!;
      final local = t - x.startMs;
      if (local < 200 || local > x.durMs - 200) {
        return say('Move playhead inside the item');
      }
      edit(() {
        final y = x.copy(newId());
        y.startMs = t;
        y.durMs = x.durMs - local;
        x.durMs = local;
        project.texts.add(y);
        selId = y.id;
      });
      return;
    }
    final at = engine.mainAt(t);
    if (at == null) return;
    final c = project.main[at.index];
    final local = t - at.start;
    if (local < 150 || local > c.durationMs - 150) {
      return say('Move playhead inside a clip to split');
    }
    edit(() {
      final b = c.copy(newId());
      b.transition = 'none';
      final srcCut = (local * c.speed).round();
      if (c.keyframes.isNotEmpty) {
        final edge = Keyframe.sample(c.keyframes, local);
        c.keyframes = [
          ...c.keyframes.where((k) => k.tMs < local),
          edge.copy()..tMs = local,
        ];
        b.keyframes = [
          edge.copy()..tMs = 0,
          ...b.keyframes
              .where((k) => k.tMs > local)
              .map((k) => k.copy()..tMs -= local),
        ];
      }
      b.sourceStartMs = c.sourceStartMs + srcCut;
      b.sourceDurMs = c.sourceDurMs - srcCut;
      c.sourceDurMs = srcCut;
      c.fadeOutMs = 0;
      b.fadeInMs = 0;
      project.main.insert(at.index + 1, b);
      selKind = SelKind.main;
      selId = b.id;
    });
  }

  void deleteSelected() {
    if (selId == null) return;
    edit(() {
      switch (selKind) {
        case SelKind.main:
          project.main.removeWhere((c) => c.id == selId);
        case SelKind.audio:
          project.audio.removeWhere((c) => c.id == selId);
        case SelKind.text:
          project.texts.removeWhere((c) => c.id == selId);
        case SelKind.none:
          break;
      }
      selKind = SelKind.none;
      selId = null;
    });
  }

  void duplicateSelected() {
    edit(() {
      if (selMain != null) {
        final c = selMain!;
        final d = c.copy(newId())..transition = 'none';
        project.main.insert(project.main.indexOf(c) + 1, d);
        selId = d.id;
      } else if (selAudio != null) {
        final a = selAudio!;
        final d = a.copy(newId())..startMs = a.startMs + a.durationMs;
        project.audio.add(d);
        selId = d.id;
      } else if (selText != null) {
        final x = selText!;
        final d = x.copy(newId())
          ..startMs = x.startMs + x.durMs
          ..dy = (x.dy + 0.15).clamp(-0.9, 0.9);
        project.texts.add(d);
        selId = d.id;
      }
    });
  }

  void reorderMain(int from, int to) {
    if (from == to) return;
    edit(() {
      final c = project.main.removeAt(from);
      project.main.insert(to, c);
    });
  }

  /// Trim main clip. [fromStart] drags the in-point, else the out-point.
  /// [deltaTimelineMs] is the delta in timeline time.
  void trimMain(
    TClip c, {
    required bool fromStart,
    required int deltaTimelineMs,
  }) {
    final srcDelta = (deltaTimelineMs * c.speed).round();
    if (c.kind == MediaKind.image) {
      final maxMs = 60000;
      final nd = (c.sourceDurMs + (fromStart ? -srcDelta : srcDelta)).clamp(
        300,
        maxMs,
      );
      c.sourceDurMs = nd;
      c.sourceTotalMs = nd > c.sourceTotalMs ? nd : c.sourceTotalMs;
      return;
    }
    if (fromStart) {
      final ns = (c.sourceStartMs + srcDelta).clamp(
        0,
        c.sourceStartMs + c.sourceDurMs - 300,
      );
      final used = ns - c.sourceStartMs;
      c.sourceStartMs = ns;
      c.sourceDurMs -= used;
      final shift = (used / c.speed).round();
      for (final k in c.keyframes) {
        k.tMs -= shift;
      }
    } else {
      c.sourceDurMs = (c.sourceDurMs + srcDelta).clamp(
        300,
        c.sourceTotalMs - c.sourceStartMs,
      );
    }
  }

  void trimAudio(
    TClip a, {
    required bool fromStart,
    required int deltaTimelineMs,
  }) {
    final srcDelta = (deltaTimelineMs * a.speed).round();
    if (fromStart) {
      final ns = (a.sourceStartMs + srcDelta).clamp(
        0,
        a.sourceStartMs + a.sourceDurMs - 300,
      );
      final used = ns - a.sourceStartMs;
      a.sourceStartMs = ns;
      a.sourceDurMs -= used;
      a.startMs = (a.startMs + (used / a.speed).round()).clamp(0, 1 << 30);
    } else {
      a.sourceDurMs = (a.sourceDurMs + srcDelta).clamp(
        300,
        a.sourceTotalMs - a.sourceStartMs,
      );
    }
  }

  void trimText(
    TextItem x, {
    required bool fromStart,
    required int deltaTimelineMs,
  }) {
    if (fromStart) {
      final nd = (x.durMs - deltaTimelineMs).clamp(300, 1 << 30);
      final used = x.durMs - nd;
      x.startMs = (x.startMs + used).clamp(0, 1 << 30);
      x.durMs = nd;
    } else {
      x.durMs = (x.durMs + deltaTimelineMs).clamp(300, 1 << 30);
    }
  }

  // ---------- text & stickers ----------

  void addText({String text = 'Tap to edit', bool sticker = false}) {
    final id = newId();
    final start = engine.playhead.value;
    final total = project.durationMs;
    final dur = sticker ? 3000 : 3000;
    edit(() {
      project.texts.add(
        TextItem(
          id: id,
          text: text,
          sticker: sticker,
          startMs: start,
          durMs: (start + dur > total && total > start + 800)
              ? total - start
              : dur,
          size: sticker ? 0.12 : 0.06,
          shadow: !sticker,
        ),
      );
      selKind = SelKind.text;
      selId = id;
    });
  }

  // ---------- audio helpers ----------

  void extractAudio() {
    final c = selMain;
    if (c == null || c.kind != MediaKind.video) {
      return say('Select a video clip first');
    }
    edit(() {
      final id = newId();
      final start = engine.mainAt(0) == null
          ? 0
          : project.mainStart(project.main.indexOf(c));
      project.audio.add(
        TClip(
          id: id,
          path: c.path,
          kind: MediaKind.audio,
          sourceTotalMs: c.sourceTotalMs,
          sourceStartMs: c.sourceStartMs,
          sourceDurMs: c.sourceDurMs,
          speed: c.speed,
          volume: c.volume,
          startMs: start,
          lane: _freeLane(start, c.durationMs),
          name: 'Extracted audio',
        ),
      );
      c.muted = true;
      selKind = SelKind.audio;
      selId = id;
    });
  }

  // ---------- keyframes ----------

  int localMs(TClip c) {
    final i = project.main.indexOf(c);
    return (engine.playhead.value - project.mainStart(i)).clamp(
      0,
      c.durationMs,
    );
  }

  Keyframe? kfNear(TClip c, {int tol = 80}) {
    final t = localMs(c);
    for (final k in c.keyframes) {
      if ((k.tMs - t).abs() <= tol) return k;
    }
    return null;
  }

  /// Transform in effect at the playhead (animated, or identity).
  Keyframe currentTransform(TClip c) =>
      Keyframe.sample(c.keyframes, localMs(c));

  void toggleKeyframe(TClip c) {
    final near = kfNear(c);
    edit(() {
      if (near != null) {
        c.keyframes.remove(near);
      } else {
        final t = localMs(c);
        final k = Keyframe.sample(c.keyframes, t)..tMs = t;
        c.keyframes
          ..add(k)
          ..sort((a, b) => a.tMs.compareTo(b.tMs));
      }
    }, reseek: false);
  }

  /// Edit a property at the playhead; auto-creates a keyframe there.
  void setKeyframeProp(
    TClip c,
    void Function(Keyframe k) fn, {
    bool record = false,
  }) {
    edit(
      () {
        var k = kfNear(c);
        if (k == null) {
          final t = localMs(c);
          k = Keyframe.sample(c.keyframes, t)..tMs = t;
          c.keyframes
            ..add(k)
            ..sort((a, b) => a.tMs.compareTo(b.tMs));
        }
        fn(k);
      },
      record: record,
      reseek: false,
    );
  }

  void jumpKeyframe(TClip c, bool next) {
    if (c.keyframes.isEmpty) return;
    final t = localMs(c);
    final base = project.mainStart(project.main.indexOf(c));
    final ks = c.keyframes.map((k) => k.tMs).toList()..sort();
    final target = next
        ? ks.where((x) => x > t + 40).firstOrNull
        : ks.where((x) => x < t - 40).lastOrNull;
    if (target != null) engine.seek(base + target);
  }

  void clearKeyframes(TClip c) =>
      edit(() => c.keyframes.clear(), reseek: false);

  // ---------- captions ----------

  static const captionStyles = <String>['classic', 'bold', 'boxed', 'neon'];

  void styleCaption(TextItem x, String style) {
    x.caption = true;
    x.sticker = false;
    x.anim = 'fade';
    x.align = 1;
    x.dx = 0;
    x.rotation = 0;
    switch (style) {
      case 'bold':
        x.fontId = 'anton';
        x.color = 0xFFFFE600;
        x.strokeColor = 0xFF000000;
        x.strokeWidth = 0.8;
        x.bgColor = 0;
        x.size = 0.062;
        x.dy = 0.55;
        x.shadow = true;
      case 'boxed':
        x.fontId = 'poppins';
        x.color = 0xFFFFFFFF;
        x.strokeWidth = 0;
        x.bgColor = 0xB3000000;
        x.size = 0.042;
        x.dy = 0.62;
        x.shadow = false;
      case 'neon':
        x.fontId = 'bebas';
        x.color = 0xFF25F4EE;
        x.strokeColor = 0xFF0A0A0A;
        x.strokeWidth = 0.6;
        x.bgColor = 0;
        x.size = 0.07;
        x.dy = 0.5;
        x.shadow = true;
      default:
        x.fontId = 'poppins';
        x.color = 0xFFFFFFFF;
        x.strokeColor = 0xFF000000;
        x.strokeWidth = 0.7;
        x.bgColor = 0;
        x.size = 0.05;
        x.dy = 0.6;
        x.shadow = true;
    }
  }

  void setCaptionStyle(String style) => edit(() {
    for (final x in project.texts.where((t) => t.caption)) {
      styleCaption(x, style);
    }
  }, reseek: false);

  bool get hasCaptions => project.texts.any((t) => t.caption);

  void replaceCaptions(
    List<({int start, int end, String text})> segs,
    String style,
  ) {
    edit(() {
      project.texts.removeWhere((t) => t.caption);
      for (final s in segs) {
        final x = TextItem(
          id: newId(),
          text: s.text,
          startMs: s.start,
          durMs: (s.end - s.start).clamp(300, 1 << 30),
        );
        styleCaption(x, style);
        project.texts.add(x);
      }
    }, reseek: false);
  }

  void clearCaptions() => edit(() {
    project.texts.removeWhere((t) => t.caption);
    if (selKind == SelKind.text) deselect();
  }, reseek: false);

  void addCaptionAtPlayhead(String style) {
    final id = newId();
    edit(() {
      final x = TextItem(
        id: id,
        text: 'Caption',
        startMs: engine.playhead.value,
        durMs: 2000,
      );
      styleCaption(x, style);
      project.texts.add(x);
      selKind = SelKind.text;
      selId = id;
    }, reseek: false);
  }

  // ---------- beat markers ----------

  bool beatBusy = false;

  /// Timeline position (ms) of a source-time beat for [c], or null if trimmed out.
  int? _beatToTimeline(TClip c, int srcMs, int base) {
    if (srcMs < c.sourceStartMs || srcMs > c.sourceStartMs + c.sourceDurMs) {
      return null;
    }
    return base + ((srcMs - c.sourceStartMs) / c.speed).round();
  }

  /// Timeline x of every beat marker on a clip (audio lane or main track).
  List<int> clipBeats(TClip c, {required bool audioLane}) {
    final base = audioLane
        ? c.startMs
        : project.mainStart(project.main.indexOf(c));
    return [for (final b in c.beats) ?_beatToTimeline(c, b, base)];
  }

  List<int> allBeats() {
    final out = <int>[];
    for (final a in project.audio) {
      out.addAll(clipBeats(a, audioLane: true));
    }
    for (final m in project.main) {
      out.addAll(clipBeats(m, audioLane: false));
    }
    out.sort();
    return out;
  }

  Future<void> detectBeats(TClip c) async {
    if (c.kind == MediaKind.image) return say('Select a video or audio clip');
    beatBusy = true;
    notifyListeners();
    try {
      final r = await BeatService.detect(
        c.path,
        c.sourceStartMs,
        c.sourceDurMs,
      );
      if (r.sourceMs.isEmpty) {
        say('No clear beat found in this clip');
      } else {
        edit(() {
          // keep manual markers? replace – detection is the source of truth
          c.beats = r.sourceMs;
          c.bpm = r.bpm;
        }, reseek: false);
        say(
          r.bpm > 0
              ? '${r.sourceMs.length} beats · ${r.bpm.round()} BPM'
              : '${r.sourceMs.length} beats found',
        );
      }
    } catch (e) {
      say('Beat detection failed: $e');
    }
    beatBusy = false;
    notifyListeners();
  }

  /// Add or remove a manual marker at the playhead on [c].
  void toggleBeatAtPlayhead(TClip c, {required bool audioLane}) {
    final base = audioLane
        ? c.startMs
        : project.mainStart(project.main.indexOf(c));
    final t = engine.playhead.value;
    final src = c.sourceStartMs + ((t - base) * c.speed).round();
    if (src < c.sourceStartMs || src > c.sourceStartMs + c.sourceDurMs) {
      return say('Move playhead inside the clip');
    }
    final tol = (120 * c.speed).round();
    final near = c.beats.where((b) => (b - src).abs() <= tol).firstOrNull;
    edit(() {
      if (near != null) {
        c.beats.remove(near);
      } else {
        c.beats
          ..add(src)
          ..sort();
      }
    }, reseek: false);
  }

  void clearBeats(TClip c) => edit(() {
    c.beats = [];
    c.bpm = 0;
  }, reseek: false);

  void jumpBeat(bool next) {
    final t = engine.playhead.value;
    final bs = allBeats();
    final target = next
        ? bs.where((b) => b > t + 20).firstOrNull
        : bs.where((b) => b < t - 20).lastOrNull;
    if (target != null) engine.seek(target);
  }

  /// Retime the main track so every cut lands on a beat. Photos stretch/shrink
  /// freely; videos are trimmed (or extended up to their source length).
  void syncClipsToBeats() {
    final beats = allBeats();
    if (beats.length < 2 || project.main.isEmpty) {
      return say('Detect beats on a music or video clip first');
    }
    edit(() {
      var cursor = 0;
      for (final c in project.main) {
        final want = cursor + c.durationMs;
        // nearest beat to the desired end, at least 300 ms after cursor
        final cand = beats.where((b) => b >= cursor + 300).toList();
        if (cand.isEmpty) break;
        var end = cand.reduce(
          (a, b) => (a - want).abs() <= (b - want).abs() ? a : b,
        );
        var durTl = end - cursor;
        if (c.kind == MediaKind.image) {
          c.sourceDurMs = durTl;
          c.sourceTotalMs = durTl > c.sourceTotalMs ? durTl : c.sourceTotalMs;
        } else {
          final srcWanted = (durTl * c.speed).round();
          final maxSrc = c.sourceTotalMs - c.sourceStartMs;
          if (srcWanted > maxSrc) {
            // can't extend past the source: land on the last beat that fits
            final fit = cand
                .where((b) => ((b - cursor) * c.speed) <= maxSrc)
                .toList();
            if (fit.isNotEmpty) {
              end = fit.last;
              durTl = end - cursor;
            }
          }
          c.sourceDurMs = (durTl * c.speed).round().clamp(300, maxSrc);
        }
        cursor += c.durationMs;
      }
    });
  }

  // ---------- voiceover & ducking ----------

  Future<void> startRecording() async {
    if (recording) return;
    try {
      final dir = await getTemporaryDirectory();
      _recPath = '${dir.path}/vo_${DateTime.now().millisecondsSinceEpoch}.m4a';
      _recStart = engine.playhead.value;
      await VoiceService.start(_recPath!);
      recording = true;
      notifyListeners();
      engine.play(); // narrate over the picture (use headphones)
    } catch (e) {
      recording = false;
      say('Could not record: $e');
    }
  }

  Future<void> stopRecording() async {
    if (!recording) return;
    recording = false;
    engine.pause();
    notifyListeners();
    final ok = await VoiceService.stop();
    if (!ok || _recPath == null) return say('Recording too short');
    await importAudio(_recPath!, 'Voiceover', startMs: _recStart, voice: true);
    final c = selAudio;
    if (c != null) await analyzeSpeech();
  }

  void setDuck(void Function(DuckSettings d) fn, {bool record = false}) {
    edit(() => fn(project.duck), record: record, reseek: false);
  }

  /// Find speech regions in every ducking source so music dips only while someone talks.
  Future<void> analyzeSpeech() async {
    analyzing = true;
    notifyListeners();
    try {
      final srcs = <TClip>[
        ...project.audio.where((a) => a.voice),
        if (project.duck.fromVideo)
          ...project.main.where((m) => m.kind == MediaKind.video && !m.muted),
      ];
      for (final c in srcs.where((c) => c.speech == null)) {
        final r = await VoiceService.speechRegions(
          c.path,
          c.sourceStartMs,
          c.sourceDurMs,
        );
        edit(() => c.speech = r, record: false, reseek: false);
      }
    } catch (e) {
      say('Speech analysis failed: $e');
    }
    analyzing = false;
    notifyListeners();
  }

  // ---------- text-to-speech & sound effects ----------

  bool speaking = false;

  /// Synthesise [text] on-device and add it as a voice clip (so it ducks music).
  Future<void> addSpeech(String text, {int? startMs, String? label}) async {
    final t = text.trim();
    if (t.isEmpty) return say('Type something to speak');
    if (t.length > 3900) return say('Text is too long — split it into parts');
    speaking = true;
    notifyListeners();
    try {
      final dir = await getTemporaryDirectory();
      final path = await TtsService.synthesize(
        t,
        '${dir.path}/tts_${DateTime.now().millisecondsSinceEpoch}.wav',
      );
      await importAudio(
        path,
        label ?? 'Speech: ${t.length > 24 ? '${t.substring(0, 24)}…' : t}',
        startMs: startMs,
        voice: true,
      );
      if (project.duck.enabled) await analyzeSpeech();
    } catch (e) {
      say('$e');
    }
    speaking = false;
    notifyListeners();
  }

  /// Read a text layer aloud, starting when it appears.
  Future<void> readAloud(TextItem x) => addSpeech(x.text, startMs: x.startMs);

  Future<void> addSfx(String id, {bool select = true}) async {
    try {
      final path = await Sfx.file(id);
      final probe = VideoPlayerController.file(File(path));
      await probe.initialize();
      final dur = probe.value.duration.inMilliseconds;
      await probe.dispose();
      final start = engine.playhead.value;
      final cid = newId();
      edit(() {
        project.audio.add(
          TClip(
            id: cid,
            path: path,
            kind: MediaKind.audio,
            sourceTotalMs: dur,
            sourceStartMs: 0,
            sourceDurMs: dur,
            startMs: start,
            lane: _freeLane(start, dur),
            sfx: true,
            name: Sfx.byId(id).name,
          ),
        );
        if (select) {
          selKind = SelKind.audio;
          selId = cid;
        }
      }, reseek: false);
    } catch (e) {
      say('Could not add sound effect: $e');
    }
  }

  // ---------- project-level ----------

  void setAspect(String id) => edit(() => project.aspect = id, reseek: false);
  void setBg(int color) => edit(() => project.bgColor = color, reseek: false);

  void rename(String n) => edit(() => project.name = n, reseek: false);

  void applyFilterToAll(String id, double intensity) => edit(() {
    for (final c in project.main) {
      c.filterId = id;
      c.filterIntensity = intensity;
    }
  }, reseek: false);

  @override
  void dispose() {
    _saveTimer?.cancel();
    ProjectStore.save(project);
    engine.dispose();
    super.dispose();
  }
}
