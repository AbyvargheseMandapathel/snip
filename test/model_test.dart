import 'package:flutter_test/flutter_test.dart';
import 'package:snip/models/color_math.dart';
import 'package:snip/models/project.dart';
import 'package:snip/services/export_service.dart';
import 'package:snip/models/template.dart';
import 'package:snip/models/ducking.dart';
import 'package:snip/services/sfx.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:snip/services/template_store.dart';

TClip clip(String id, {int dur = 4000, double speed = 1}) => TClip(
    id: id, path: '/x/$id.mp4', kind: MediaKind.video, sourceTotalMs: 10000,
    sourceStartMs: 1000, sourceDurMs: dur, speed: speed);

void main() {
  test('project JSON round-trips losslessly', () {
    final p = Project(id: 'p', name: 'n', createdAt: 1, updatedAt: 2, main: [clip('a'), clip('b', speed: 2)]);
    p.texts.add(TextItem(id: 't', text: 'hi', startMs: 0, durMs: 1000, anim: 'pop'));
    final q = Project.decode(p.encode());
    expect(q.encode(), p.encode());
    expect(q.main[1].durationMs, 2000);
  });

  test('durations & magnetic starts account for speed', () {
    final p = Project(id: 'p', name: 'n', createdAt: 0, updatedAt: 0, main: [clip('a'), clip('b', speed: 4)]);
    expect(p.durationMs, 4000 + 1000);
    expect(p.mainStart(1), 4000);
  });

  test('neutral grade yields no filter; presets change matrix', () {
    expect(Grade.of(clip('a')).isNeutral, isTrue);
    final c = clip('a')..filterId = 'noir';
    final g = Grade.of(c);
    expect(g.isNeutral, isFalse);
    expect(g.matrix().length, 20);
    c.filterIntensity = 0;
    expect(Grade.of(c).isNeutral, isTrue);
  });

  test('export spec: canvas size is even and matches aspect', () {
    final p = Project(id: 'p', name: 'n', createdAt: 0, updatedAt: 0, main: [clip('a')]);
    expect(ExportService.canvasSize(p, 1080), (1080, 1920));
    p.aspect = '16:9';
    expect(ExportService.canvasSize(p, 720), (1280, 720));
    final spec = ExportService.buildSpec(p, ExportOptions(height: 720, fps: 60));
    expect((spec['clips'] as List).length, 1);
    expect(spec['fps'], 60);
  });

  test('keyframes interpolate, hold at ends and survive JSON', () {
    final ks = [Keyframe(tMs: 0), Keyframe(tMs: 1000, scale: 2, opacity: 0, x: 1)];
    expect(Keyframe.sample(ks, -50).scale, 1);
    expect(Keyframe.sample(ks, 500).scale, closeTo(1.5, 1e-9));
    expect(Keyframe.sample(ks, 500).opacity, closeTo(0.5, 1e-9));
    expect(Keyframe.sample(ks, 5000).x, 1);
    final c = clip('a')..keyframes = ks;
    final back = TClip.fromJson(c.toJson());
    expect(back.keyframes.length, 2);
    expect(back.keyframes.last.scale, 2);
    final spec = ExportService.buildSpec(
        Project(id: 'p', name: 'n', createdAt: 0, updatedAt: 0, main: [c]), ExportOptions());
    expect(((spec['clips'] as List).first as Map)['keyframes'], hasLength(2));
  });

  test('caption flag persists', () {
    final x = TextItem(id: 't', text: 'hi', startMs: 0, durMs: 900, caption: true);
    expect(TextItem.fromJson(x.toJson()).caption, isTrue);
  });

  test('template strips media but keeps the look; JSON round-trips', () {
    final p = Project(id: 'p', name: 'n', createdAt: 0, updatedAt: 0, main: [clip('a')..filterId = 'warm'..keyframes = [Keyframe(tMs: 0), Keyframe(tMs: 500, scale: 2)]..beats = [1200, 1700]]);
    p.texts.add(TextItem(id: 't', text: 'TITLE', startMs: 0, durMs: 1000));
    final t = Template.fromProject(p, 'Mine');
    expect(t.graph.main.single.path, '');
    expect(t.graph.main.single.filterId, 'warm');
    expect(t.graph.main.single.keyframes.length, 2);
    expect(t.graph.main.single.beats, isEmpty);
    expect(p.main.single.path, isNot(''), reason: 'source project untouched');
    final back = Template.fromJson(Template.fromJson(t.toJson()).toJson());
    expect(back.slots, 1);
    expect(back.graph.texts.single.text, 'TITLE');
  });

  test('built-in templates are valid, have slots and survive JSON', () {
    final all = TemplateStore.builtins();
    expect(all.length, greaterThanOrEqualTo(5));
    for (final t in all) {
      expect(t.slots, greaterThan(0), reason: t.name);
      expect(t.durationMs, greaterThan(0));
      expect(Template.fromJson(t.toJson()).slots, t.slots);
    }
  });

  test('beat markers are stored in source time and survive JSON', () {
    final c = clip('a')..beats = [1500, 2500]..bpm = 120;
    final b = TClip.fromJson(c.toJson());
    expect(b.beats, [1500, 2500]);
    expect(b.bpm, 120);
  });

  Project duckProject({List<int>? speech}) {
    final p = Project(id: 'p', name: 'n', createdAt: 0, updatedAt: 0, main: [clip('v', dur: 10000)]);
    p.audio.add(TClip(id: 'm', path: '/m.mp3', kind: MediaKind.audio, sourceTotalMs: 20000, sourceStartMs: 0, sourceDurMs: 10000, startMs: 0));
    p.audio.add(TClip(id: 'vo', path: '/v.m4a', kind: MediaKind.audio, sourceTotalMs: 3000, sourceStartMs: 0, sourceDurMs: 3000, startMs: 4000, voice: true, speech: speech));
    p.duck = DuckSettings(enabled: true, level: 0.2, attackMs: 300, releaseMs: 600);
    return p;
  }

  test('ducking dips music under voiceover, ramps before and recovers after', () {
    final env = DuckEnvelope.build(duckProject())!;
    expect(env.at(1000), 1.0); // far from speech
    expect(env.at(5000), closeTo(0.2, 1e-9)); // under voiceover
    expect(env.at(3850), lessThan(1.0)); // attack ramp already started
    expect(env.at(3850), greaterThan(0.2));
    expect(env.at(7300), closeTo(0.6, 0.05)); // halfway through release
    expect(env.at(9000), 1.0);
  });

  test('speech analysis restricts ducking to talking parts', () {
    // voiceover source 0..3000: speech only 0..1000 => timeline 4000..5000
    final env = DuckEnvelope.build(duckProject(speech: [0, 1000]))!;
    expect(env.at(4500), closeTo(0.2, 1e-9));
    expect(env.at(6500), 1.0); // pause in narration: music is back
  });

  test('ducking off or no voice sources gives no envelope; JSON keeps settings', () {
    final p = duckProject();
    p.duck.enabled = false;
    expect(DuckEnvelope.build(p), isNull);
    p.duck.enabled = true;
    final q = Project.decode(p.encode());
    expect(q.duck.level, 0.2);
    expect(q.audio.last.voice, isTrue);
    q.audio.removeWhere((a) => a.voice);
    expect(DuckEnvelope.build(q), isNull);
    final spec = ExportService.buildSpec(p, ExportOptions());
    final audio = (spec['audio'] as List).cast<Map>();
    expect(audio.firstWhere((a) => a['lane'] == 0 && a['startMs'] == 0).containsKey('duck'), isTrue);
    expect(audio.any((a) => a['startMs'] == 4000 && a.containsKey('duck')), isFalse, reason: 'voiceover itself is never ducked');
  });

  test('every synthesised sound effect renders valid, audible, normalised WAV', () {
    expect(sfxLibrary.length, greaterThanOrEqualTo(15));
    for (final d in sfxLibrary) {
      final b = Sfx.wavBytes(d.gen(math.Random(1)));
      final bd = ByteData.sublistView(Uint8List.fromList(b));
      expect(String.fromCharCodes(b.sublist(0, 4)), 'RIFF', reason: d.id);
      expect(String.fromCharCodes(b.sublist(8, 12)), 'WAVE');
      final n = (b.length - 44) ~/ 2;
      expect(bd.getUint32(40, Endian.little), n * 2);
      expect(n, inInclusiveRange(500, 44100 * 4), reason: '${d.id} length');
      var peak = 0;
      for (var i = 0; i < n; i++) {
        peak = math.max(peak, bd.getInt16(44 + i * 2, Endian.little).abs());
      }
      expect(peak, inInclusiveRange(10000, 32000), reason: '${d.id} audible but not clipping');
    }
  });

  test('sfx and voice flags persist; sfx is never ducked in the export spec', () {
    final p = duckProject();
    p.audio.add(TClip(id: 'fx', path: '/fx.wav', kind: MediaKind.audio, sourceTotalMs: 800, sourceStartMs: 0, sourceDurMs: 800, startMs: 4100, lane: 2, sfx: true));
    final q = Project.decode(p.encode());
    expect(q.audio.last.sfx, isTrue);
    final audio = (ExportService.buildSpec(p, ExportOptions())['audio'] as List).cast<Map>();
    expect(audio.firstWhere((a) => a['lane'] == 2).containsKey('duck'), isFalse);
  });

  test('text animation presets are sent to the exporter', () {
    final p = Project(id: 'p', name: 'n', createdAt: 0, updatedAt: 0, main: [clip('a')]);
    for (final a in ['none', 'fade', 'pop', 'slide_up', 'typewriter']) {
      p.texts.add(TextItem(id: a, text: 'x', startMs: 0, durMs: 1000, anim: a));
    }
    final spec = ExportService.buildSpec(p, ExportOptions());
    final anims = [for (final t in spec['texts'] as List) (t as Map)['anim']];
    expect(anims, ['none', 'fade', 'pop', 'slide_up', 'typewriter']);
  });
}
