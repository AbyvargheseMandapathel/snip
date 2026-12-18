import 'dart:convert';
import 'dart:ui';

import 'ducking.dart';

/// Non-destructive JSON project graph (see PRD Â§6). Every edit mutates this
/// graph, which is persisted as JSON by [ProjectStore].

enum MediaKind { video, image, audio }

class AspectPreset {
  final String id;
  final String label;
  final int w;
  final int h;
  const AspectPreset(this.id, this.label, this.w, this.h);
  double get ratio => w / h;
}

const aspectPresets = <AspectPreset>[
  AspectPreset('9:16', '9:16', 9, 16),
  AspectPreset('16:9', '16:9', 16, 9),
  AspectPreset('1:1', '1:1', 1, 1),
  AspectPreset('4:5', '4:5', 4, 5),
  AspectPreset('3:4', '3:4', 3, 4),
  AspectPreset('21:9', '21:9', 21, 9),
];

AspectPreset aspectById(String id) => aspectPresets.firstWhere(
  (a) => a.id == id,
  orElse: () => aspectPresets.first,
);

/// A colour-grade preset. Values are *deltas* from neutral so intensity can
/// lerp between "off" and "full". Shared by preview (ColorFilter) and export.
class FilterPreset {
  final String id;
  final String name;
  final double brightness; // -1..1
  final double contrast; // -1..1
  final double saturation; // -1..1 (0 neutral)
  final double r, g, b; // channel gain, 1 neutral
  final Color swatch;
  const FilterPreset(
    this.id,
    this.name, {
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.r = 1,
    this.g = 1,
    this.b = 1,
    required this.swatch,
  });
}

const filterPresets = <FilterPreset>[
  FilterPreset('none', 'Original', swatch: Color(0xFF8A8A8A)),
  FilterPreset(
    'vivid',
    'Vivid',
    contrast: 0.18,
    saturation: 0.45,
    swatch: Color(0xFFFF4D8D),
  ),
  FilterPreset(
    'warm',
    'Warm',
    brightness: 0.03,
    saturation: 0.12,
    r: 1.10,
    g: 1.0,
    b: 0.86,
    swatch: Color(0xFFFFA24D),
  ),
  FilterPreset(
    'cool',
    'Cool',
    saturation: 0.05,
    r: 0.88,
    g: 1.0,
    b: 1.14,
    swatch: Color(0xFF4DA6FF),
  ),
  FilterPreset(
    'mono',
    'Mono',
    contrast: 0.1,
    saturation: -1,
    swatch: Color(0xFFBDBDBD),
  ),
  FilterPreset(
    'noir',
    'Noir',
    brightness: -0.06,
    contrast: 0.45,
    saturation: -1,
    swatch: Color(0xFF2B2B2B),
  ),
  FilterPreset(
    'vintage',
    'Vintage',
    brightness: 0.02,
    contrast: -0.08,
    saturation: -0.35,
    r: 1.12,
    g: 1.0,
    b: 0.78,
    swatch: Color(0xFFC9A66B),
  ),
  FilterPreset(
    'fade',
    'Fade',
    brightness: 0.1,
    contrast: -0.3,
    saturation: -0.25,
    swatch: Color(0xFFD7CFC7),
  ),
  FilterPreset(
    'cinema',
    'Cinema',
    contrast: 0.25,
    saturation: 0.1,
    r: 1.05,
    g: 0.98,
    b: 1.1,
    swatch: Color(0xFF2E7D8C),
  ),
  FilterPreset(
    'sunset',
    'Sunset',
    brightness: 0.02,
    contrast: 0.1,
    saturation: 0.3,
    r: 1.2,
    g: 0.92,
    b: 0.8,
    swatch: Color(0xFFFF6B3D),
  ),
  FilterPreset(
    'mint',
    'Mint',
    brightness: 0.05,
    saturation: 0.1,
    r: 0.9,
    g: 1.08,
    b: 1.02,
    swatch: Color(0xFF5CE0B8),
  ),
  FilterPreset(
    'pop',
    'Pop',
    brightness: 0.04,
    contrast: 0.3,
    saturation: 0.7,
    swatch: Color(0xFFB04DFF),
  ),
];

FilterPreset filterById(String id) => filterPresets.firstWhere(
  (f) => f.id == id,
  orElse: () => filterPresets.first,
);

class TransitionType {
  final String id;
  final String name;
  const TransitionType(this.id, this.name);
}

const transitionTypes = <TransitionType>[
  TransitionType('none', 'None'),
  TransitionType('fade', 'Crossfade'),
  TransitionType('dip', 'Dip to black'),
  TransitionType('slide_l', 'Slide left'),
  TransitionType('slide_r', 'Slide right'),
  TransitionType('slide_up', 'Slide up'),
  TransitionType('zoom_in', 'Zoom in'),
  TransitionType('zoom_out', 'Zoom out'),
  TransitionType('wipe_l', 'Wipe'),
  TransitionType('spin', 'Spin'),
];

class FontChoice {
  final String id;
  final String label;
  final String family;
  final String asset; // basename in assets/fonts (export side)
  const FontChoice(this.id, this.label, this.family, this.asset);
}

const fontChoices = <FontChoice>[
  FontChoice('poppins', 'Poppins', 'Poppins', 'Poppins-Bold.ttf'),
  FontChoice('bebas', 'Bebas', 'Bebas', 'BebasNeue-Regular.ttf'),
  FontChoice('anton', 'Anton', 'Anton', 'Anton-Regular.ttf'),
  FontChoice('pacifico', 'Pacifico', 'Pacifico', 'Pacifico-Regular.ttf'),
  FontChoice('lobster', 'Lobster', 'Lobster', 'Lobster-Regular.ttf'),
  FontChoice('caveat', 'Caveat', 'Caveat', 'Caveat.ttf'),
  FontChoice('playfair', 'Playfair', 'Playfair', 'PlayfairDisplay.ttf'),
];

FontChoice fontById(String id) =>
    fontChoices.firstWhere((f) => f.id == id, orElse: () => fontChoices.first);

/// Animatable transform sample, time is relative to the clip's timeline start.
class Keyframe {
  int tMs;
  double x; // -1..1 of half canvas width
  double y; // -1..1 of half canvas height
  double scale; // 0.1..5
  double rotation; // degrees
  double opacity; // 0..1
  Keyframe({
    required this.tMs,
    this.x = 0,
    this.y = 0,
    this.scale = 1,
    this.rotation = 0,
    this.opacity = 1,
  });

  Keyframe copy() => Keyframe(
    tMs: tMs,
    x: x,
    y: y,
    scale: scale,
    rotation: rotation,
    opacity: opacity,
  );

  Map<String, dynamic> toJson() => {
    't': tMs,
    'x': x,
    'y': y,
    's': scale,
    'r': rotation,
    'o': opacity,
  };
  factory Keyframe.fromJson(Map<String, dynamic> j) => Keyframe(
    tMs: j['t'],
    x: (j['x'] as num).toDouble(),
    y: (j['y'] as num).toDouble(),
    scale: (j['s'] as num).toDouble(),
    rotation: (j['r'] as num).toDouble(),
    opacity: (j['o'] as num).toDouble(),
  );

  /// Value of the animated transform at [t]; held flat before the first and
  /// after the last keyframe, eased (smoothstep) in between.
  static Keyframe sample(List<Keyframe> ks, int t) {
    if (ks.isEmpty) return Keyframe(tMs: t);
    if (t <= ks.first.tMs) return ks.first.copy()..tMs = t;
    if (t >= ks.last.tMs) return ks.last.copy()..tMs = t;
    for (var i = 0; i < ks.length - 1; i++) {
      final a = ks[i], b = ks[i + 1];
      if (t >= a.tMs && t <= b.tMs) {
        final u = (t - a.tMs) / (b.tMs - a.tMs);
        final e = u * u * (3 - 2 * u);
        double l(double p, double q) => p + (q - p) * e;
        return Keyframe(
          tMs: t,
          x: l(a.x, b.x),
          y: l(a.y, b.y),
          scale: l(a.scale, b.scale),
          rotation: l(a.rotation, b.rotation),
          opacity: l(a.opacity, b.opacity),
        );
      }
    }
    return ks.last;
  }
}

class TClip {
  String id;
  String path;
  MediaKind kind;
  int sourceTotalMs; // full length of the source file
  int sourceStartMs; // trim in-point
  int sourceDurMs; // trimmed length in source time
  double speed;
  double volume; // 0..2
  int fadeInMs;
  int fadeOutMs;
  bool muted;
  String filterId;
  double filterIntensity; // 0..1
  double brightness; // -1..1
  double contrast; // -1..1
  double saturation; // -1..1
  int rotation; // 0, 90, 180, 270
  bool mirror;
  bool fill; // true = cover canvas, false = fit (letterbox)
  String transition; // transition INTO this clip (main track)
  int transitionMs;
  int startMs; // timeline start (audio lane only; main track is magnetic)
  int lane; // audio lane 0/1
  String? name;
  List<Keyframe> keyframes;
  List<int> beats; // beat markers in SOURCE time (move with the clip)
  double bpm;
  bool voice; // recorded voiceover / narration (triggers ducking)
  bool sfx; // sound effect (never ducked)
  List<int>? speech; // analysed speech regions, flat [s,e,s,e..] in SOURCE ms; null = not analysed

  TClip({
    required this.id,
    required this.path,
    required this.kind,
    required this.sourceTotalMs,
    required this.sourceStartMs,
    required this.sourceDurMs,
    this.speed = 1.0,
    this.volume = 1.0,
    this.fadeInMs = 0,
    this.fadeOutMs = 0,
    this.muted = false,
    this.filterId = 'none',
    this.filterIntensity = 1.0,
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.rotation = 0,
    this.mirror = false,
    this.fill = true,
    this.transition = 'none',
    this.transitionMs = 500,
    this.startMs = 0,
    this.lane = 0,
    this.name,
    List<Keyframe>? keyframes,
    List<int>? beats,
    this.bpm = 0,
    this.voice = false,
    this.sfx = false,
    this.speech,
  }) : keyframes = keyframes ?? [],
       beats = beats ?? [];

  int get durationMs => (sourceDurMs / speed).round().clamp(1, 1 << 40);

  TClip copy(String newId) => TClip.fromJson(toJson())..id = newId;

  Map<String, dynamic> toJson() => {
    'id': id,
    'sourceUri': path,
    'kind': kind.name,
    'sourceTotalMs': sourceTotalMs,
    'sourceStartMs': sourceStartMs,
    'sourceDurMs': sourceDurMs,
    'speed': speed,
    'volume': volume,
    'fadeInMs': fadeInMs,
    'fadeOutMs': fadeOutMs,
    'muted': muted,
    'filterId': filterId,
    'filterIntensity': filterIntensity,
    'brightness': brightness,
    'contrast': contrast,
    'saturation': saturation,
    'rotation': rotation,
    'mirror': mirror,
    'fill': fill,
    'transition': transition,
    'transitionMs': transitionMs,
    'timelineStartMs': startMs,
    'lane': lane,
    'name': name,
    'keyframes': keyframes.map((k) => k.toJson()).toList(),
    'beats': beats,
    'bpm': bpm,
    'voice': voice,
    'sfx': sfx,
    if (speech != null) 'speech': speech,
  };

  factory TClip.fromJson(Map<String, dynamic> j) => TClip(
    id: j['id'],
    path: j['sourceUri'],
    kind: MediaKind.values.firstWhere((k) => k.name == j['kind']),
    sourceTotalMs: j['sourceTotalMs'],
    sourceStartMs: j['sourceStartMs'],
    sourceDurMs: j['sourceDurMs'],
    speed: (j['speed'] as num).toDouble(),
    volume: (j['volume'] as num).toDouble(),
    fadeInMs: j['fadeInMs'] ?? 0,
    fadeOutMs: j['fadeOutMs'] ?? 0,
    muted: j['muted'] ?? false,
    filterId: j['filterId'] ?? 'none',
    filterIntensity: (j['filterIntensity'] as num?)?.toDouble() ?? 1,
    brightness: (j['brightness'] as num?)?.toDouble() ?? 0,
    contrast: (j['contrast'] as num?)?.toDouble() ?? 0,
    saturation: (j['saturation'] as num?)?.toDouble() ?? 0,
    rotation: j['rotation'] ?? 0,
    mirror: j['mirror'] ?? false,
    fill: j['fill'] ?? true,
    transition: j['transition'] ?? 'none',
    transitionMs: j['transitionMs'] ?? 500,
    startMs: j['timelineStartMs'] ?? 0,
    lane: j['lane'] ?? 0,
    name: j['name'],
    keyframes: ((j['keyframes'] as List?) ?? [])
        .map((k) => Keyframe.fromJson(Map<String, dynamic>.from(k)))
        .toList(),
    beats: ((j['beats'] as List?) ?? [])
        .map((e) => (e as num).toInt())
        .toList(),
    bpm: (j['bpm'] as num?)?.toDouble() ?? 0,
    voice: j['voice'] ?? false,
    sfx: j['sfx'] ?? false,
    speech: (j['speech'] as List?)?.map((e) => (e as num).toInt()).toList(),
  );
}

class TextItem {
  String id;
  String text;
  bool sticker; // emoji sticker
  bool caption; // generated/auto caption
  int startMs;
  int durMs;
  String fontId;
  int color; // ARGB
  int strokeColor;
  double strokeWidth; // 0..1 (relative)
  int bgColor; // 0 = none
  bool shadow;
  double size; // fraction of canvas height (0.03..0.3)
  double dx; // -1..1 horizontal anchor
  double dy; // -1..1 vertical anchor
  double rotation; // degrees
  int align; // 0 left 1 center 2 right
  String anim; // none, fade, pop, slide_up, typewriter

  TextItem({
    required this.id,
    required this.text,
    this.sticker = false,
    this.caption = false,
    required this.startMs,
    required this.durMs,
    this.fontId = 'poppins',
    this.color = 0xFFFFFFFF,
    this.strokeColor = 0xFF000000,
    this.strokeWidth = 0,
    this.bgColor = 0,
    this.shadow = true,
    this.size = 0.06,
    this.dx = 0,
    this.dy = 0,
    this.rotation = 0,
    this.align = 1,
    this.anim = 'none',
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'sticker': sticker,
    'caption': caption,
    'startMs': startMs,
    'durMs': durMs,
    'fontId': fontId,
    'color': color,
    'strokeColor': strokeColor,
    'strokeWidth': strokeWidth,
    'bgColor': bgColor,
    'shadow': shadow,
    'size': size,
    'dx': dx,
    'dy': dy,
    'rotation': rotation,
    'align': align,
    'anim': anim,
  };

  factory TextItem.fromJson(Map<String, dynamic> j) => TextItem(
    id: j['id'],
    text: j['text'],
    sticker: j['sticker'] ?? false,
    caption: j['caption'] ?? false,
    startMs: j['startMs'],
    durMs: j['durMs'],
    fontId: j['fontId'] ?? 'poppins',
    color: j['color'] ?? 0xFFFFFFFF,
    strokeColor: j['strokeColor'] ?? 0xFF000000,
    strokeWidth: (j['strokeWidth'] as num?)?.toDouble() ?? 0,
    bgColor: j['bgColor'] ?? 0,
    shadow: j['shadow'] ?? true,
    size: (j['size'] as num?)?.toDouble() ?? 0.06,
    dx: (j['dx'] as num?)?.toDouble() ?? 0,
    dy: (j['dy'] as num?)?.toDouble() ?? 0,
    rotation: (j['rotation'] as num?)?.toDouble() ?? 0,
    align: j['align'] ?? 1,
    anim: j['anim'] ?? 'none',
  );

  TextItem copy(String newId) => TextItem.fromJson(toJson())..id = newId;
}

class Project {
  String id;
  String name;
  int createdAt;
  int updatedAt;
  String aspect;
  int fps;
  int bgColor;
  List<TClip> main;
  List<TClip> audio;
  List<TextItem> texts;
  DuckSettings duck;

  Project({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.aspect = '9:16',
    this.fps = 30,
    this.bgColor = 0xFF000000,
    List<TClip>? main,
    List<TClip>? audio,
    List<TextItem>? texts,
    DuckSettings? duck,
  }) : duck = duck ?? DuckSettings(),
       main = main ?? [],
       audio = audio ?? [],
       texts = texts ?? [];

  AspectPreset get preset => aspectById(aspect);

  int get durationMs {
    var t = main.fold<int>(0, (a, c) => a + c.durationMs);
    return t;
  }

  /// Start time of main clip [index] on the timeline.
  int mainStart(int index) {
    var t = 0;
    for (var i = 0; i < index; i++) {
      t += main[i].durationMs;
    }
    return t;
  }

  int get totalMs {
    var t = durationMs;
    for (final a in audio) {
      final e = a.startMs + a.durationMs;
      if (e > t) t = e;
    }
    for (final x in texts) {
      final e = x.startMs + x.durMs;
      if (e > t) t = e;
    }
    return t;
  }

  Map<String, dynamic> toJson() => {
    'projectId': id,
    'version': 1,
    'name': name,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'canvas': {'aspect': aspect, 'fps': fps, 'bgColor': bgColor},
    'duck': duck.toJson(),
    'tracks': [
      {
        'id': 't_video_1',
        'type': 'video',
        'clips': main.map((c) => c.toJson()).toList(),
      },
      {
        'id': 't_audio',
        'type': 'audio',
        'clips': audio.map((c) => c.toJson()).toList(),
      },
      {
        'id': 't_text',
        'type': 'text',
        'items': texts.map((t) => t.toJson()).toList(),
      },
    ],
  };

  factory Project.fromJson(Map<String, dynamic> j) {
    final tracks = (j['tracks'] as List).cast<Map<String, dynamic>>();
    List<Map<String, dynamic>> listOf(String type, String key) =>
        ((tracks.firstWhere(
                  (t) => t['type'] == type,
                  orElse: () => {key: []},
                )[key])
                as List)
            .cast<Map<String, dynamic>>();
    final canvas = j['canvas'] as Map<String, dynamic>;
    return Project(
      id: j['projectId'],
      name: j['name'] ?? 'Untitled',
      createdAt: j['createdAt'],
      updatedAt: j['updatedAt'],
      aspect: canvas['aspect'] ?? '9:16',
      fps: canvas['fps'] ?? 30,
      bgColor: canvas['bgColor'] ?? 0xFF000000,
      main: listOf('video', 'clips').map(TClip.fromJson).toList(),
      audio: listOf('audio', 'clips').map(TClip.fromJson).toList(),
      texts: listOf('text', 'items').map(TextItem.fromJson).toList(),
      duck: DuckSettings.fromJson(
        j['duck'] == null ? null : Map<String, dynamic>.from(j['duck']),
      ),
    );
  }

  String encode() => jsonEncode(toJson());
  static Project decode(String s) => Project.fromJson(jsonDecode(s));
}
