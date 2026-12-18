import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../models/project.dart';
import '../models/template.dart';
import '../state/editor_controller.dart' show newId;
import 'project_store.dart';

import 'package:path_provider/path_provider.dart';

class TemplateStore {
  static late Directory _dir;

  static Future<void> init() async {
    final docs = await getApplicationDocumentsDirectory();
    _dir = Directory('${docs.path}/templates')..createSync(recursive: true);
  }

  // ---------- built-ins ----------

  static TClip _slot(
    int dur, {
    String filter = 'none',
    double speed = 1,
    String tr = 'none',
    int trMs = 500,
    List<Keyframe>? kf,
    bool fill = true,
  }) => TClip(
    id: newId(),
    path: '',
    kind: MediaKind.video,
    sourceTotalMs: dur,
    sourceStartMs: 0,
    sourceDurMs: (dur * speed).round(),
    speed: speed,
    filterId: filter,
    filterIntensity: 0.85,
    transition: tr,
    transitionMs: trMs,
    keyframes: kf,
    fill: fill,
  );

  static Keyframe _k(
    int t, {
    double s = 1,
    double x = 0,
    double y = 0,
    double r = 0,
    double o = 1,
  }) => Keyframe(tMs: t, scale: s, x: x, y: y, rotation: r, opacity: o);

  static TextItem _t(
    String text,
    int start,
    int dur, {
    String font = 'anton',
    int color = 0xFFFFFFFF,
    double size = 0.09,
    double dy = 0,
    String anim = 'pop',
    double stroke = 0.6,
    int bg = 0,
  }) => TextItem(
    id: newId(),
    text: text,
    startMs: start,
    durMs: dur,
    fontId: font,
    color: color,
    size: size,
    dy: dy,
    anim: anim,
    strokeWidth: stroke,
    bgColor: bg,
  );

  static Project _g(String aspect, List<TClip> main, List<TextItem> texts) =>
      Project(
        id: 'tpl',
        name: 'tpl',
        createdAt: 0,
        updatedAt: 0,
        aspect: aspect,
        main: main,
        texts: texts,
      );

  static List<Template> builtins() => [
    Template(
      id: 'b_vlog',
      name: 'Quick Vlog',
      blurb: 'Warm look, soft crossfades, title card',
      builtin: true,
      graph: _g(
        '9:16',
        [
          for (var i = 0; i < 4; i++)
            _slot(
              2500,
              filter: 'warm',
              tr: i == 0 ? 'none' : 'fade',
              kf: [_k(0), _k(2500, s: 1.08)],
            ),
        ],
        [_t('MY DAY', 200, 2200, dy: -0.55, size: 0.11)],
      ),
    ),
    Template(
      id: 'b_beat',
      name: 'Beat Flash',
      blurb: 'Fast punch-in cuts for music edits',
      builtin: true,
      graph: _g('9:16', [
        for (var i = 0; i < 8; i++)
          _slot(
            700,
            filter: i.isEven ? 'vivid' : 'pop',
            tr: i == 0 ? 'none' : 'zoom_in',
            trMs: 200,
            kf: i.isEven
                ? [_k(0), _k(700, s: 1.25)]
                : [_k(0, s: 1.25), _k(700)],
          ),
      ], []),
    ),
    Template(
      id: 'b_cine',
      name: 'Cinematic',
      blurb: 'Widescreen, teal-orange grade, slow push',
      builtin: true,
      graph: _g(
        '16:9',
        [
          for (var i = 0; i < 3; i++)
            _slot(
              4000,
              filter: 'cinema',
              tr: i == 0 ? 'none' : 'dip',
              trMs: 700,
              kf: [
                _k(0),
                _k(4000, s: 1.12, x: i.isEven ? 0.05 : -0.05),
              ],
            ),
        ],
        [
          _t(
            'TITLE',
            400,
            3200,
            font: 'playfair',
            size: 0.1,
            anim: 'fade',
            stroke: 0,
          ),
        ],
      ),
    ),
    Template(
      id: 'b_memories',
      name: 'Memories',
      blurb: 'Vintage photo slideshow with slow zoom',
      builtin: true,
      graph: _g(
        '1:1',
        [
          for (var i = 0; i < 5; i++)
            _slot(
              2200,
              filter: 'vintage',
              tr: i == 0 ? 'none' : 'fade',
              trMs: 600,
              kf: [
                _k(0),
                _k(2200, s: 1.15, y: i.isEven ? 0.04 : -0.04),
              ],
            ),
        ],
        [
          _t(
            'Memories',
            200,
            2000,
            font: 'pacifico',
            dy: 0.65,
            size: 0.09,
            anim: 'slide_up',
            stroke: 0,
          ),
        ],
      ),
    ),
    Template(
      id: 'b_promo',
      name: 'Product Promo',
      blurb: 'Bold headline, punchy colour, call-to-action',
      builtin: true,
      graph: _g(
        '9:16',
        [
          _slot(3000, filter: 'pop', kf: [_k(0, s: 1.2), _k(3000)]),
          _slot(3000, filter: 'vivid', tr: 'slide_l', trMs: 300),
          _slot(
            3000,
            filter: 'pop',
            tr: 'slide_up',
            trMs: 300,
            kf: [_k(0), _k(3000, s: 1.1)],
          ),
        ],
        [
          _t('NEW DROP', 150, 2600, color: 0xFFFFE600, dy: -0.5, size: 0.12),
          _t(
            'SHOP NOW',
            6300,
            2600,
            color: 0xFFFFFFFF,
            dy: 0.55,
            size: 0.08,
            bg: 0xFFFE2C55,
            stroke: 0,
          ),
        ],
      ),
    ),
    Template(
      id: 'b_travel',
      name: 'Travel Reel',
      blurb: 'Bright, punchy city-to-city cuts with a location tag',
      builtin: true,
      graph: _g(
        '9:16',
        [
          for (var i = 0; i < 6; i++)
            _slot(
              1600,
              filter: 'vivid',
              tr: i == 0 ? 'none' : (i.isEven ? 'slide_l' : 'slide_r'),
              trMs: 250,
              kf: [_k(0), _k(1600, s: 1.1)],
            ),
        ],
        [_t('WANDER', 150, 1800, font: 'bebas', dy: 0.55, size: 0.12)],
      ),
    ),
    Template(
      id: 'b_slowmo',
      name: 'Slow-Mo Hero',
      blurb: 'Dramatic slowed shot with a zoom-in hit',
      builtin: true,
      graph: _g(
        '9:16',
        [
          _slot(1500, filter: 'cinema', kf: [_k(0), _k(1500, s: 1.15)]),
          _slot(
            3000,
            filter: 'cinema',
            speed: 0.5,
            tr: 'zoom_in',
            trMs: 200,
            kf: [_k(0, s: 1.2), _k(3000)],
          ),
        ],
        [_t('LEGEND', 1600, 2600, font: 'anton', size: 0.13, dy: 0.5)],
      ),
    ),
    Template(
      id: 'b_glitch',
      name: 'Glitch Intro',
      blurb: 'Spin and zoom transitions, hard colour',
      builtin: true,
      graph: _g(
        '9:16',
        [
          for (var i = 0; i < 5; i++)
            _slot(
              900,
              filter: 'pop',
              tr: i == 0 ? 'none' : (i.isEven ? 'spin' : 'zoom_out'),
              trMs: 200,
              kf: [
                _k(0, s: 1.15, r: i.isEven ? 0.03 : -0.03),
                _k(900),
              ],
            ),
        ],
        [_t('GLITCH', 100, 1800, font: 'anton', color: 0xFF00F0FF, size: 0.14)],
      ),
    ),
    Template(
      id: 'b_story',
      name: 'Photo Story',
      blurb: 'Handwritten caption over soft fading photos',
      builtin: true,
      graph: _g(
        '9:16',
        [
          for (var i = 0; i < 4; i++)
            _slot(
              2800,
              filter: 'warm',
              tr: i == 0 ? 'none' : 'fade',
              trMs: 700,
              kf: [_k(0, y: 0.03), _k(2800, s: 1.1, y: -0.03)],
            ),
        ],
        [
          _t(
            'a little story',
            300,
            2400,
            font: 'caveat',
            dy: 0.6,
            size: 0.1,
            anim: 'fade',
            stroke: 0,
          ),
        ],
      ),
    ),
    Template(
      id: 'b_wide',
      name: 'Landscape Title',
      blurb: '16:9 opener with a bold serif title',
      builtin: true,
      graph: _g(
        '16:9',
        [
          _slot(4000, filter: 'cinema', kf: [_k(0), _k(4000, s: 1.1)]),
          _slot(4000, filter: 'cinema', tr: 'dip', trMs: 600),
        ],
        [
          _t(
            'THE STORY',
            300,
            3400,
            font: 'playfair',
            size: 0.11,
            anim: 'fade',
            stroke: 0,
          ),
        ],
      ),
    ),
    Template(
      id: 'b_ugc',
      name: 'Review / UGC',
      blurb: 'Quick cuts with a yellow hook and rating card',
      builtin: true,
      graph: _g(
        '9:16',
        [
          _slot(2000, filter: 'pop'),
          _slot(2000, filter: 'pop', tr: 'slide_up', trMs: 250),
          _slot(2000, filter: 'pop', tr: 'slide_up', trMs: 250),
        ],
        [
          _t(
            'HONEST REVIEW',
            100,
            1800,
            color: 0xFFFFE600,
            dy: -0.5,
            size: 0.1,
          ),
          _t(
            '10/10',
            4200,
            1800,
            dy: 0.5,
            size: 0.12,
            bg: 0xFFFE2C55,
            stroke: 0,
          ),
        ],
      ),
    ),
  ];

  // ---------- user templates ----------

  static Future<List<Template>> user() async {
    final out = <Template>[];
    for (final f in _dir.listSync().whereType<File>().where(
      (f) => f.path.endsWith('.json'),
    )) {
      try {
        out.add(Template.fromJson(jsonDecode(await f.readAsString())));
      } catch (_) {}
    }
    return out;
  }

  static Future<void> save(Template t) async =>
      File('${_dir.path}/${t.id}.json').writeAsString(t.encode(), flush: true);

  static Future<void> delete(Template t) async {
    final f = File('${_dir.path}/${t.id}.json');
    if (f.existsSync()) f.deleteSync();
  }

  /// Import a shared .json template. Throws FormatException if invalid.
  static Future<Template> importFile(String path) async {
    final j = jsonDecode(await File(path).readAsString());
    if (j is! Map || j['snipTemplate'] == null) {
      throw const FormatException('Not a Snip template');
    }
    final t = Template.fromJson(Map<String, dynamic>.from(j));
    final copy = Template(
      id: 'u${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      name: t.name,
      blurb: t.blurb,
      graph: t.graph,
    );
    await save(copy);
    return copy;
  }

  /// Write a template to a temp file for sharing.
  static Future<String> exportFile(Template t) async {
    final dir = await getTemporaryDirectory();
    final safe = t.name.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final f = File('${dir.path}/$safe.snip.json');
    await f.writeAsString(t.encode());
    return f.path;
  }

  // ---------- apply ----------

  /// Fill the template's slots with [files] in order and return a new project.
  static Future<Project> apply(Template t, List<XFile> files) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final g = Project.decode(t.graph.encode())
      ..id = DateTime.now().microsecondsSinceEpoch.toRadixString(36)
      ..name = t.name
      ..createdAt = now
      ..updatedAt = now;
    final slots = g.main;
    final filled = <TClip>[];
    for (var i = 0; i < slots.length && i < files.length; i++) {
      final slot = slots[i];
      final f = files[i];
      final id = newId();
      final local = await ProjectStore.importFile(f.path, id);
      final isVideo =
          (f.mimeType ?? '').startsWith('video') ||
          RegExp(
            r'\.(mp4|mov|mkv|webm|3gp)$',
            caseSensitive: false,
          ).hasMatch(f.path);
      final slotMs = slot.durationMs;
      slot.id = id;
      slot.path = local;
      slot.name = f.name;
      if (isVideo) {
        final c = VideoPlayerController.file(File(local));
        await c.initialize();
        final total = c.value.duration.inMilliseconds;
        await c.dispose();
        slot.kind = MediaKind.video;
        slot.sourceTotalMs = total;
        slot.sourceStartMs = 0;
        slot.sourceDurMs = (slotMs * slot.speed).round().clamp(300, total);
      } else {
        slot.kind = MediaKind.image;
        slot.speed = 1;
        slot.sourceTotalMs = slotMs;
        slot.sourceStartMs = 0;
        slot.sourceDurMs = slotMs;
      }
      filled.add(slot);
    }
    g.main = filled;
    // Drop text that starts after the (possibly shorter) timeline ends.
    final end = g.durationMs;
    g.texts.removeWhere((x) => x.startMs >= end);
    for (final x in g.texts) {
      if (x.startMs + x.durMs > end) x.durMs = end - x.startMs;
    }
    return g;
  }
}
