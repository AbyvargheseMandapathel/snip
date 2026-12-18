import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/caption_service.dart';
import '../services/voice_service.dart';
import '../services/tts_service.dart';
import '../services/sfx.dart';
import '../services/thumbs.dart';
import '../models/color_math.dart';

import 'dart:io';

import 'package:video_player/video_player.dart';

import '../models/project.dart';
import '../state/editor_controller.dart';
import '../theme.dart';

import 'package:lucide_icons_flutter/lucide_icons_300.dart';

class PanelShell extends StatelessWidget {
  const PanelShell({
    super.key,
    required this.title,
    required this.onDone,
    required this.child,
    this.height = 210,
  });
  final String title;
  final VoidCallback onDone;
  final Widget child;
  final double height;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      child: Material(
        color: C.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: const BorderSide(color: C.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: height + 6,
          child: Column(
            children: [
              SizedBox(
                height: 52,
                child: Row(
                  children: [
                    const SizedBox(width: 22),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.1,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: onDone,
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        width: 34,
                        height: 34,
                        margin: const EdgeInsets.only(right: 14),
                        decoration: const BoxDecoration(
                          color: C.accent,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          LucideIcons300.check,
                          color: Colors.black,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class LabeledSlider extends StatelessWidget {
  const LabeledSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.display,
    required this.onStart,
    required this.onChanged,
    required this.onEnd,
    this.divisions,
  });
  final String label;
  final double value, min, max;
  final String display;
  final int? divisions;
  final VoidCallback onStart, onEnd;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(
              label,
              style: const TextStyle(color: C.dim, fontSize: 12.5),
            ),
          ),
          Expanded(
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChangeStart: (_) => onStart(),
              onChanged: onChanged,
              onChangeEnd: (_) => onEnd(),
            ),
          ),
          SizedBox(
            width: 52,
            child: Text(
              display,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _chip(String label, bool on, VoidCallback tap) => GestureDetector(
  onTap: tap,
  child: Container(
    margin: const EdgeInsets.only(right: 8),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: on ? C.accent : C.surface3,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: on ? Colors.black : Colors.white,
      ),
    ),
  ),
);

// ---------------- Speed ----------------
class SpeedPanel extends StatelessWidget {
  const SpeedPanel({
    super.key,
    required this.ctl,
    required this.clip,
    required this.onDone,
  });
  final EditorController ctl;
  final TClip clip;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) {
    void setSpeed(double s, {bool rec = true}) => ctl.edit(() {
      final sp = (s * 10).round() / 10;
      if (clip.kind == MediaKind.image) return;
      final ns = sp.clamp(0.2, 4.0);
      final ratio = clip.speed / ns;
      for (final k in clip.keyframes) {
        k.tMs = (k.tMs * ratio).round();
      }
      clip.speed = ns;
    }, record: rec);
    return PanelShell(
      title: 'Speed',
      onDone: onDone,
      height: 170,
      child: Column(
        children: [
          LabeledSlider(
            label: 'Speed',
            value: clip.speed,
            min: 0.2,
            max: 4.0,
            display: '${clip.speed.toStringAsFixed(1)}x',
            onStart: ctl.checkpoint,
            onChanged: (v) => setSpeed(v, rec: false),
            onEnd: () => ctl.edit(() {}, record: false),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                for (final s in [0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0])
                  _chip(
                    '${s}x',
                    (clip.speed - s).abs() < 0.01,
                    () => setSpeed(s),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- Volume ----------------
class VolumePanel extends StatelessWidget {
  const VolumePanel({
    super.key,
    required this.ctl,
    required this.clip,
    required this.onDone,
  });
  final EditorController ctl;
  final TClip clip;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) {
    return PanelShell(
      title: 'Volume',
      onDone: onDone,
      height: 230,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          LabeledSlider(
            label: 'Volume',
            value: clip.volume,
            min: 0,
            max: 2,
            display: '${(clip.volume * 100).round()}%',
            onStart: ctl.checkpoint,
            onChanged: (v) =>
                ctl.edit(() => clip.volume = v, record: false, reseek: false),
            onEnd: () => ctl.edit(() {}, record: false),
          ),
          LabeledSlider(
            label: 'Fade in',
            value: clip.fadeInMs / 1000,
            min: 0,
            max: 5,
            display: '${(clip.fadeInMs / 1000).toStringAsFixed(1)}s',
            onStart: ctl.checkpoint,
            onChanged: (v) => ctl.edit(
              () => clip.fadeInMs = (v * 1000).round(),
              record: false,
              reseek: false,
            ),
            onEnd: () => ctl.edit(() {}, record: false),
          ),
          LabeledSlider(
            label: 'Fade out',
            value: clip.fadeOutMs / 1000,
            min: 0,
            max: 5,
            display: '${(clip.fadeOutMs / 1000).toStringAsFixed(1)}s',
            onStart: ctl.checkpoint,
            onChanged: (v) => ctl.edit(
              () => clip.fadeOutMs = (v * 1000).round(),
              record: false,
              reseek: false,
            ),
            onEnd: () => ctl.edit(() {}, record: false),
          ),
          if (clip.kind == MediaKind.video)
            SwitchListTile(
              dense: true,
              title: const Text(
                'Mute original audio',
                style: TextStyle(fontSize: 13),
              ),
              value: clip.muted,
              activeThumbColor: C.accent,
              onChanged: (v) => ctl.edit(() => clip.muted = v),
            ),
        ],
      ),
    );
  }
}

// ---------------- Filters ----------------
/// A real frame from the clip, so filter tiles show the actual look.
class _FrameThumb extends StatelessWidget {
  const _FrameThumb({required this.clip});
  final TClip clip;
  @override
  Widget build(BuildContext context) {
    if (clip.kind == MediaKind.image) {
      return Image.file(
        File(clip.path),
        fit: BoxFit.cover,
        errorBuilder: (_, e, _) {
          return const ColoredBox(color: C.surface3);
        },
      );
    }
    return FutureBuilder(
      future: Thumbs.frame(
        clip.path,
        clip.sourceStartMs + clip.sourceDurMs ~/ 3,
        height: 220,
      ),
      builder: (_, s) => s.data == null
          ? const ColoredBox(color: C.surface3)
          : Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true),
    );
  }
}

class FilterPanel extends StatelessWidget {
  const FilterPanel({
    super.key,
    required this.ctl,
    required this.clip,
    required this.onDone,
  });
  final EditorController ctl;
  final TClip clip;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) {
    return PanelShell(
      title: 'Filters',
      onDone: onDone,
      height: 226,
      child: Column(
        children: [
          SizedBox(
            height: 104,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              itemCount: filterPresets.length,
              itemBuilder: (_, i) {
                final f = filterPresets[i];
                final on = clip.filterId == f.id;
                return GestureDetector(
                  onTap: () =>
                      ctl.edit(() => clip.filterId = f.id, reseek: false),
                  child: Container(
                    width: 74,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: on ? C.accent : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColorFiltered(
                            colorFilter:
                                Grade(
                                  f.brightness,
                                  f.contrast,
                                  f.saturation,
                                  f.r,
                                  f.g,
                                  f.b,
                                ).toColorFilter() ??
                                const ColorFilter.mode(
                                  Colors.transparent,
                                  BlendMode.dst,
                                ),
                            child: _FrameThumb(clip: clip),
                          ),
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: 0.7),
                                  ],
                                  stops: const [0.5, 1],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 4,
                            right: 4,
                            bottom: 6,
                            child: Text(
                              f.name,
                              maxLines: 1,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: on ? C.accent : Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          LabeledSlider(
            label: 'Intensity',
            value: clip.filterIntensity,
            min: 0,
            max: 1,
            display: '${(clip.filterIntensity * 100).round()}',
            onStart: ctl.checkpoint,
            onChanged: (v) => ctl.edit(
              () => clip.filterIntensity = v,
              record: false,
              reseek: false,
            ),
            onEnd: () => ctl.edit(() {}, record: false, reseek: false),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () =>
                  ctl.applyFilterToAll(clip.filterId, clip.filterIntensity),
              child: const Text(
                'Apply to all clips',
                style: TextStyle(color: C.accent, fontSize: 12.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- Adjust ----------------
class AdjustPanel extends StatelessWidget {
  const AdjustPanel({
    super.key,
    required this.ctl,
    required this.clip,
    required this.onDone,
  });
  final EditorController ctl;
  final TClip clip;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) {
    Widget s(String l, double v, void Function(double) set) => LabeledSlider(
      label: l,
      value: v,
      min: -1,
      max: 1,
      display: '${(v * 100).round()}',
      onStart: ctl.checkpoint,
      onChanged: (x) => ctl.edit(() => set(x), record: false, reseek: false),
      onEnd: () => ctl.edit(() {}, record: false, reseek: false),
    );
    return PanelShell(
      title: 'Adjust',
      onDone: onDone,
      height: 200,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          s('Brightness', clip.brightness, (x) => clip.brightness = x),
          s('Contrast', clip.contrast, (x) => clip.contrast = x),
          s('Saturation', clip.saturation, (x) => clip.saturation = x),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => ctl.edit(() {
                clip.brightness = 0;
                clip.contrast = 0;
                clip.saturation = 0;
              }, reseek: false),
              child: const Text(
                'Reset',
                style: TextStyle(color: C.accent, fontSize: 12.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- Transitions ----------------
class TransitionPanel extends StatelessWidget {
  const TransitionPanel({
    super.key,
    required this.ctl,
    required this.clip,
    required this.onDone,
  });
  final EditorController ctl;
  final TClip clip;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) {
    final idx = ctl.project.main.indexOf(clip);
    return PanelShell(
      title: 'Transition',
      onDone: onDone,
      height: 200,
      child: idx <= 0
          ? const Center(
              child: Text(
                'Select a clip after the first one',
                style: TextStyle(color: C.dim),
              ),
            )
          : Column(
              children: [
                SizedBox(
                  height: 90,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: transitionTypes.length,
                    itemBuilder: (_, i) {
                      final t = transitionTypes[i];
                      final on = clip.transition == t.id;
                      return GestureDetector(
                        onTap: () => ctl.edit(
                          () => clip.transition = t.id,
                          reseek: false,
                        ),
                        child: Container(
                          width: 68,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            children: [
                              Container(
                                width: 60,
                                height: 60,
                                decoration: BoxDecoration(
                                  color: C.surface3,
                                  borderRadius: BorderRadius.circular(12),
                                  border: on
                                      ? Border.all(color: C.accent, width: 2.5)
                                      : null,
                                ),
                                child: Icon(
                                  _tIcon(t.id),
                                  color: on ? C.accent : Colors.white70,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                t.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: on ? C.accent : C.dim,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                LabeledSlider(
                  label: 'Duration',
                  value: clip.transitionMs / 1000,
                  min: 0.2,
                  max: 1.5,
                  display: '${(clip.transitionMs / 1000).toStringAsFixed(1)}s',
                  onStart: ctl.checkpoint,
                  onChanged: (v) => ctl.edit(
                    () => clip.transitionMs = (v * 1000).round(),
                    record: false,
                    reseek: false,
                  ),
                  onEnd: () => ctl.edit(() {}, record: false, reseek: false),
                ),
              ],
            ),
    );
  }

  IconData _tIcon(String id) => switch (id) {
    'none' => LucideIcons300.ban,
    'fade' => LucideIcons300.blend,
    'dip' => LucideIcons300.moon,
    'slide_l' => LucideIcons300.arrowLeft,
    'slide_r' => LucideIcons300.arrowRight,
    'slide_up' => LucideIcons300.arrowUp,
    'zoom_in' => LucideIcons300.zoomIn,
    'zoom_out' => LucideIcons300.zoomOut,
    'wipe_l' => LucideIcons300.columns2,
    _ => LucideIcons300.refreshCw,
  };
}

// ---------------- Canvas ----------------
const bgColors = <int>[
  0xFF000000,
  0xFFFFFFFF,
  0xFF1B1B1F,
  0xFFFE2C55,
  0xFF25F4EE,
  0xFFFFC700,
  0xFF3D5AFE,
  0xFF00C853,
  0xFFFF6D00,
  0xFF9C27B0,
];

class CanvasPanel extends StatelessWidget {
  const CanvasPanel({super.key, required this.ctl, required this.onDone});
  final EditorController ctl;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) {
    final p = ctl.project;
    return PanelShell(
      title: 'Canvas',
      onDone: onDone,
      height: 190,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 4),
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                for (final a in aspectPresets)
                  GestureDetector(
                    onTap: () => ctl.setAspect(a.id),
                    child: Container(
                      width: 64,
                      margin: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(
                        color: p.aspect == a.id ? C.accent : C.surface3,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: a.ratio >= 1 ? 22 : 22 * a.ratio,
                            height: a.ratio >= 1 ? 22 / a.ratio : 22,
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: p.aspect == a.id
                                    ? Colors.black
                                    : Colors.white70,
                                width: 1.6,
                              ),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            a.label,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: p.aspect == a.id
                                  ? Colors.black
                                  : Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 14, 0, 8),
            child: Text(
              'Background',
              style: TextStyle(color: C.dim, fontSize: 12.5),
            ),
          ),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                for (final c in bgColors)
                  GestureDetector(
                    onTap: () => ctl.setBg(c),
                    child: Container(
                      width: 34,
                      margin: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: p.bgColor == c ? C.accent : Colors.white24,
                          width: p.bgColor == c ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- Text ----------------
const textColors = <int>[
  0xFFFFFFFF,
  0xFF000000,
  0xFFFE2C55,
  0xFF25F4EE,
  0xFFFFE600,
  0xFF7CFF4D,
  0xFFFF9500,
  0xFF9B5CFF,
  0xFFFF7AC6,
  0xFF3D8BFF,
];

class TextPanel extends StatefulWidget {
  const TextPanel({
    super.key,
    required this.ctl,
    required this.item,
    required this.onDone,
  });
  final EditorController ctl;
  final TextItem item;
  final VoidCallback onDone;
  @override
  State<TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends State<TextPanel> {
  late final TextEditingController _tc;
  int _tab = 0; // 0 keyboard,1 font,2 style,3 animation

  @override
  void initState() {
    super.initState();
    _tc = TextEditingController(text: widget.item.text);
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  EditorController get ctl => widget.ctl;
  TextItem get x => widget.item;

  Widget _colorRow(int cur, void Function(int) set, {bool allowNone = false}) =>
      SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          children: [
            if (allowNone)
              GestureDetector(
                onTap: () => ctl.edit(() => set(0), reseek: false),
                child: Container(
                  width: 32,
                  margin: const EdgeInsets.only(right: 10),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: cur == 0 ? C.accent : Colors.white38,
                      width: 2,
                    ),
                  ),
                  child: const Icon(
                    LucideIcons300.ban,
                    size: 18,
                    color: Colors.white54,
                  ),
                ),
              ),
            for (final c in textColors)
              GestureDetector(
                onTap: () => ctl.edit(() => set(c), reseek: false),
                child: Container(
                  width: 32,
                  margin: const EdgeInsets.only(right: 10),
                  decoration: BoxDecoration(
                    color: Color(c),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: cur == c ? C.accent : Colors.white24,
                      width: cur == c ? 3 : 1,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final tabs = ['Text', 'Font', 'Style', 'Animation'];
    return PanelShell(
      title: 'Text',
      onDone: widget.onDone,
      height: 270,
      child: Column(
        children: [
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (var i = 0; i < tabs.length; i++)
                  _chip(tabs[i], _tab == i, () => setState(() => _tab = i)),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: switch (_tab) {
              0 => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _tc,
                  maxLines: 3,
                  onTap: ctl.checkpoint,
                  onChanged: (v) => ctl.edit(
                    () => x.text = v.isEmpty ? ' ' : v,
                    record: false,
                    reseek: false,
                  ),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: C.surface3,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    hintText: 'Enter text',
                  ),
                ),
              ),
              1 => GridView.count(
                crossAxisCount: 3,
                childAspectRatio: 2.3,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                children: [
                  for (final f in fontChoices)
                    GestureDetector(
                      onTap: () =>
                          ctl.edit(() => x.fontId = f.id, reseek: false),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: C.surface3,
                          borderRadius: BorderRadius.circular(12),
                          border: x.fontId == f.id
                              ? Border.all(color: C.accent, width: 2)
                              : null,
                        ),
                        child: Text(
                          f.label,
                          style: TextStyle(fontFamily: f.family, fontSize: 17),
                        ),
                      ),
                    ),
                ],
              ),
              2 => ListView(
                padding: EdgeInsets.zero,
                children: [
                  _colorRow(x.color, (c) => x.color = c),
                  const SizedBox(height: 4),
                  LabeledSlider(
                    label: 'Size',
                    value: x.size,
                    min: 0.025,
                    max: 0.25,
                    display: '${(x.size * 100).round()}',
                    onStart: ctl.checkpoint,
                    onChanged: (v) => ctl.edit(
                      () => x.size = v,
                      record: false,
                      reseek: false,
                    ),
                    onEnd: () {},
                  ),
                  LabeledSlider(
                    label: 'Outline',
                    value: x.strokeWidth,
                    min: 0,
                    max: 1,
                    display: '${(x.strokeWidth * 100).round()}',
                    onStart: ctl.checkpoint,
                    onChanged: (v) => ctl.edit(
                      () => x.strokeWidth = v,
                      record: false,
                      reseek: false,
                    ),
                    onEnd: () {},
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(18, 2, 0, 6),
                    child: Text(
                      'Background',
                      style: TextStyle(color: C.dim, fontSize: 12.5),
                    ),
                  ),
                  _colorRow(x.bgColor, (c) => x.bgColor = c, allowNone: true),
                  Row(
                    children: [
                      const SizedBox(width: 8),
                      for (var i = 0; i < 3; i++)
                        IconButton(
                          icon: Icon(
                            [
                              LucideIcons300.alignLeft,
                              LucideIcons300.alignCenter,
                              LucideIcons300.alignRight,
                            ][i],
                            color: x.align == i ? C.accent : Colors.white70,
                          ),
                          onPressed: () =>
                              ctl.edit(() => x.align = i, reseek: false),
                        ),
                      const Spacer(),
                      const Text('Shadow', style: TextStyle(fontSize: 12.5)),
                      Switch(
                        value: x.shadow,
                        activeThumbColor: C.accent,
                        onChanged: (v) =>
                            ctl.edit(() => x.shadow = v, reseek: false),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ],
              ),
              _ => ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(14),
                children: [
                  for (final a in const [
                    ('none', 'None'),
                    ('fade', 'Fade'),
                    ('pop', 'Pop'),
                    ('slide_up', 'Slide up'),
                    ('typewriter', 'Typewriter'),
                  ])
                    _chip(
                      a.$2,
                      x.anim == a.$1,
                      () => ctl.edit(() => x.anim = a.$1, reseek: false),
                    ),
                ],
              ),
            },
          ),
        ],
      ),
    );
  }
}

// ---------------- Stickers ----------------
const stickerSet = [
  'ðŸ˜€',
  'ðŸ˜‚',
  'ðŸ¥¹',
  'ðŸ˜',
  'ðŸ˜Ž',
  'ðŸ¤©',
  'ðŸ¥³',
  'ðŸ˜­',
  'ðŸ˜¡',
  'ðŸ¤¯',
  'ðŸ™Œ',
  'ðŸ‘',
  'ðŸ‘',
  'ðŸ”¥',
  'ðŸ’¯',
  'âœ¨',
  'â¤ï¸',
  'ðŸ’”',
  'â­',
  'ðŸŽ‰',
  'ðŸŽ¬',
  'ðŸŽµ',
  'ðŸ“¸',
  'ðŸš€',
  'ðŸ’Ž',
  'ðŸ‘‘',
  'ðŸŒˆ',
  'â˜€ï¸',
  'ðŸŒ™',
  'âš¡',
  'ðŸ•',
  'ðŸ”',
  'ðŸ¿',
  'â˜•',
  'ðŸŽ®',
  'âš½',
  'ðŸ†',
  'ðŸ’¸',
  'ðŸ“',
  'âœ…',
  'âŒ',
  'âš ï¸',
  'âž¡ï¸',
  'â¬‡ï¸',
  'ðŸ””',
  'ðŸ’¬',
  'ðŸ‘€',
  'ðŸ«¶',
];

class StickerPanel extends StatelessWidget {
  const StickerPanel({super.key, required this.ctl, required this.onDone});
  final EditorController ctl;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) {
    return PanelShell(
      title: 'Stickers',
      onDone: onDone,
      height: 230,
      child: GridView.count(
        crossAxisCount: 8,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        children: [
          for (final s in stickerSet)
            GestureDetector(
              onTap: () => ctl.addText(text: s, sticker: true),
              child: Center(
                child: Text(s, style: const TextStyle(fontSize: 26)),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------- Keyframes ----------------
class KeyframePanel extends StatelessWidget {
  const KeyframePanel({
    super.key,
    required this.ctl,
    required this.clip,
    required this.onDone,
  });
  final EditorController ctl;
  final TClip clip;
  final VoidCallback onDone;

  void _preset(String id) {
    final d = clip.durationMs;
    Keyframe k(
      int t, {
      double x = 0,
      double y = 0,
      double s = 1,
      double r = 0,
      double o = 1,
    }) => Keyframe(tMs: t, x: x, y: y, scale: s, rotation: r, opacity: o);
    ctl.edit(() {
      clip.keyframes = switch (id) {
        'zoom_in' => [k(0), k(d, s: 1.3)],
        'zoom_out' => [k(0, s: 1.3), k(d)],
        'pan_l' => [k(0, x: 0.15, s: 1.3), k(d, x: -0.15, s: 1.3)],
        'pan_r' => [k(0, x: -0.15, s: 1.3), k(d, x: 0.15, s: 1.3)],
        'fade_in' => [k(0, o: 0), k(math.min(d, 700))],
        'fade_out' => [k(math.max(0, d - 700)), k(d, o: 0)],
        'spin' => [k(0, r: -20, s: 0.6, o: 0), k(math.min(d, 600))],
        _ => [],
      };
    }, reseek: false);
  }

  @override
  Widget build(BuildContext context) {
    return PanelShell(
      title: 'Keyframes',
      onDone: onDone,
      height: 330,
      child: ListenableBuilder(
        listenable: ctl.engine.playhead,
        builder: (_, _) {
          final k = ctl.currentTransform(clip);
          final onKf = ctl.kfNear(clip) != null;
          Widget s(
            String l,
            double v,
            double mn,
            double mx,
            String d,
            void Function(Keyframe, double) set,
          ) => LabeledSlider(
            label: l,
            value: v,
            min: mn,
            max: mx,
            display: d,
            onStart: ctl.checkpoint,
            onChanged: (x) => ctl.setKeyframeProp(clip, (kf) => set(kf, x)),
            onEnd: () {},
          );
          return ListView(
            padding: EdgeInsets.zero,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    icon: const Icon(LucideIcons300.skipBack),
                    onPressed: () => ctl.jumpKeyframe(clip, false),
                  ),
                  GestureDetector(
                    onTap: () => ctl.toggleKeyframe(clip),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 14),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: onKf ? C.accent : C.surface3,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            onKf
                                ? LucideIcons300.diamond
                                : LucideIcons300.diamond,
                            size: 18,
                            color: onKf ? Colors.black : C.accent,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            onKf ? 'Remove keyframe' : 'Add keyframe',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: onKf ? Colors.black : Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons300.skipForward),
                    onPressed: () => ctl.jumpKeyframe(clip, true),
                  ),
                ],
              ),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  children: [
                    for (final p in const [
                      ('zoom_in', 'Zoom in'),
                      ('zoom_out', 'Zoom out'),
                      ('pan_l', 'Pan left'),
                      ('pan_r', 'Pan right'),
                      ('fade_in', 'Fade in'),
                      ('fade_out', 'Fade out'),
                      ('spin', 'Spin in'),
                      ('clear', 'Clear'),
                    ])
                      _chip(p.$2, false, () => _preset(p.$1)),
                  ],
                ),
              ),
              s(
                'Position X',
                k.x,
                -1,
                1,
                '${(k.x * 100).round()}',
                (kf, v) => kf.x = v,
              ),
              s(
                'Position Y',
                k.y,
                -1,
                1,
                '${(k.y * 100).round()}',
                (kf, v) => kf.y = v,
              ),
              s(
                'Scale',
                k.scale,
                0.2,
                3,
                '${(k.scale * 100).round()}%',
                (kf, v) => kf.scale = v,
              ),
              s(
                'Rotate',
                k.rotation,
                -180,
                180,
                '${k.rotation.round()}°',
                (kf, v) => kf.rotation = v,
              ),
              s(
                'Opacity',
                k.opacity,
                0,
                1,
                '${(k.opacity * 100).round()}%',
                (kf, v) => kf.opacity = v,
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------- Captions ----------------
class CaptionPanel extends StatefulWidget {
  const CaptionPanel({super.key, required this.ctl, required this.onDone});
  final EditorController ctl;
  final VoidCallback onDone;
  @override
  State<CaptionPanel> createState() => _CaptionPanelState();
}

class _CaptionPanelState extends State<CaptionPanel> {
  String lang = 'en-US';
  String style = 'classic';
  bool busy = false;
  double progress = 0;
  String? error;

  Future<void> _generate() async {
    final ctl = widget.ctl;
    ctl.engine.pause();
    if (!await Permission.microphone.request().isGranted) {
      setState(
        () => error =
            'Microphone permission is required by Android speech recognition.',
      );
      return;
    }
    setState(() {
      busy = true;
      progress = 0;
      error = null;
    });
    try {
      final segs = await CaptionService.generate(
        ctl.project,
        lang,
        onProgress: (p) {
          if (mounted) setState(() => progress = p);
        },
      );
      if (segs.isEmpty) {
        error = 'No speech detected.';
      } else {
        ctl.replaceCaptions([
          for (final s in segs) (start: s.start, end: s.end, text: s.text),
        ], style);
      }
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final ctl = widget.ctl;
    return PanelShell(
      title: 'Auto captions',
      onDone: widget.onDone,
      height: 300,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        children: [
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final l in captionLanguages)
                  _chip(
                    l.label,
                    lang == l.tag,
                    () => setState(() => lang = l.tag),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final st in EditorController.captionStyles)
                  _chip(st[0].toUpperCase() + st.substring(1), style == st, () {
                    setState(() => style = st);
                    if (ctl.hasCaptions) ctl.setCaptionStyle(st);
                  }),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (busy)
            Column(
              children: [
                LinearProgressIndicator(
                  value: progress <= 0 ? null : progress,
                  color: C.accent,
                  backgroundColor: C.surface3,
                ),
                const SizedBox(height: 8),
                Text(
                  'Transcribing on-device… ${(progress * 100).round()}%',
                  style: const TextStyle(fontSize: 12, color: C.dim),
                ),
                TextButton(
                  onPressed: CaptionService.cancel,
                  child: const Text('Cancel'),
                ),
              ],
            )
          else ...[
            SizedBox(
              height: 46,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: C.accent,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _generate,
                icon: const Icon(LucideIcons300.captions),
                label: Text(
                  ctl.hasCaptions ? 'Regenerate captions' : 'Generate captions',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => ctl.addCaptionAtPlayhead(style),
                  icon: const Icon(LucideIcons300.plus, size: 18),
                  label: const Text('Add manually'),
                ),
                const Spacer(),
                if (ctl.hasCaptions)
                  TextButton(
                    onPressed: ctl.clearCaptions,
                    child: const Text(
                      'Clear all',
                      style: TextStyle(color: C.accent2),
                    ),
                  ),
              ],
            ),
          ],
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                error!,
                style: const TextStyle(color: C.accent2, fontSize: 12),
              ),
            ),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Captions are normal text layers — tap one on the timeline to edit wording, timing or style.',
              style: TextStyle(color: C.dim, fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- Beat markers ----------------
class BeatPanel extends StatelessWidget {
  const BeatPanel({
    super.key,
    required this.ctl,
    required this.clip,
    required this.audioLane,
    required this.onDone,
  });
  final EditorController ctl;
  final TClip clip;
  final bool audioLane;
  final VoidCallback onDone;

  Widget _btn(
    IconData i,
    String l,
    VoidCallback? tap, {
    bool primary = false,
    bool danger = false,
  }) => GestureDetector(
    onTap: tap,
    child: Opacity(
      opacity: tap == null ? 0.4 : 1,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: primary ? C.accent : C.surface3,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              i,
              size: 18,
              color: primary
                  ? Colors.black
                  : (danger ? C.accent2 : Colors.white),
            ),
            const SizedBox(width: 6),
            Text(
              l,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: primary
                    ? Colors.black
                    : (danger ? C.accent2 : Colors.white),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return PanelShell(
      title: 'Beat markers',
      onDone: onDone,
      height: 250,
      child: ListenableBuilder(
        listenable: ctl,
        builder: (_, _) => ListView(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          children: [
            Text(
              clip.beats.isEmpty
                  ? 'No markers yet. Detect beats automatically or tap Mark to place them by hand.'
                  : '${clip.beats.length} markers${clip.bpm > 0 ? ' · ${clip.bpm.round()} BPM' : ''}',
              style: const TextStyle(color: C.dim, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _btn(
                  ctl.beatBusy
                      ? LucideIcons300.hourglass
                      : LucideIcons300.audioLines,
                  ctl.beatBusy ? 'Analysing…' : 'Detect beats',
                  ctl.beatBusy ? null : () => ctl.detectBeats(clip),
                  primary: true,
                ),
                _btn(
                  LucideIcons300.flag,
                  'Mark / unmark',
                  () => ctl.toggleBeatAtPlayhead(clip, audioLane: audioLane),
                ),
                _btn(
                  LucideIcons300.skipBack,
                  'Prev',
                  () => ctl.jumpBeat(false),
                ),
                _btn(
                  LucideIcons300.skipForward,
                  'Next',
                  () => ctl.jumpBeat(true),
                ),
                _btn(
                  LucideIcons300.scissors,
                  'Sync clips to beats',
                  ctl.allBeats().length < 2 ? null : ctl.syncClipsToBeats,
                ),
                if (clip.beats.isNotEmpty)
                  _btn(
                    LucideIcons300.trash2,
                    'Clear',
                    () => ctl.clearBeats(clip),
                    danger: true,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Audio: voiceover, music, ducking ----------------
class AudioPanel extends StatefulWidget {
  const AudioPanel({
    super.key,
    required this.ctl,
    required this.onMusic,
    required this.onTts,
    required this.onSfx,
    required this.onDone,
  });
  final EditorController ctl;
  final VoidCallback onMusic, onTts, onSfx;
  final VoidCallback onDone;
  @override
  State<AudioPanel> createState() => _AudioPanelState();
}

class _AudioPanelState extends State<AudioPanel> {
  Timer? _meter;
  double _level = 0;

  EditorController get ctl => widget.ctl;

  @override
  void dispose() {
    _meter?.cancel();
    if (ctl.recording) ctl.stopRecording();
    super.dispose();
  }

  Future<void> _record() async {
    if (!await Permission.microphone.request().isGranted) {
      return ctl.say('Microphone permission is needed to record');
    }
    await ctl.startRecording();
    _meter = Timer.periodic(const Duration(milliseconds: 80), (_) async {
      final l = await VoiceService.level();
      if (mounted) setState(() => _level = _level * 0.5 + l * 0.5);
    });
  }

  Future<void> _stop() async {
    _meter?.cancel();
    setState(() => _level = 0);
    await ctl.stopRecording();
  }

  Widget _action(IconData i, String l, VoidCallback tap, Color color) =>
      GestureDetector(
        onTap: tap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 58,
          child: Column(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(i, color: color, size: 24),
              ),
              const SizedBox(height: 6),
              Text(
                l,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: C.dim,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return PanelShell(
      title: 'Audio',
      onDone: widget.onDone,
      height: 330,
      child: ListenableBuilder(
        listenable: ctl,
        builder: (_, _) {
          final d = ctl.project.duck;
          if (ctl.recording) return _recording();
          return ListView(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _action(LucideIcons300.mic, 'Record', _record, C.accent2),
                    _action(
                      LucideIcons300.speech,
                      'Speech',
                      widget.onTts,
                      C.accent,
                    ),
                    _action(
                      LucideIcons300.zap,
                      'Sound FX',
                      widget.onSfx,
                      const Color(0xFFFFE600),
                    ),
                    _action(
                      LucideIcons300.listMusic,
                      'Music',
                      widget.onMusic,
                      const Color(0xFF6EA8FF),
                    ),
                    _action(
                      LucideIcons300.fileAudio,
                      'Extract',
                      ctl.extractAudio,
                      Colors.white70,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                activeThumbColor: C.accent,
                title: const Text(
                  'Auto-duck music',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                subtitle: const Text(
                  'Lowers music while someone is speaking',
                  style: TextStyle(fontSize: 11.5, color: C.dim),
                ),
                value: d.enabled,
                onChanged: (v) {
                  ctl.setDuck((x) => x.enabled = v, record: true);
                  if (v) ctl.analyzeSpeech();
                },
              ),
              if (d.enabled) ...[
                LabeledSlider(
                  label: 'Music level',
                  value: d.level,
                  min: 0.05,
                  max: 0.8,
                  display: '${(d.level * 100).round()}%',
                  onStart: ctl.checkpoint,
                  onChanged: (v) => ctl.setDuck((x) => x.level = v),
                  onEnd: () {},
                ),
                LabeledSlider(
                  label: 'Release',
                  value: d.releaseMs / 1000,
                  min: 0.1,
                  max: 2,
                  display: '${(d.releaseMs / 1000).toStringAsFixed(1)}s',
                  onStart: ctl.checkpoint,
                  onChanged: (v) =>
                      ctl.setDuck((x) => x.releaseMs = (v * 1000).round()),
                  onEnd: () {},
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  activeThumbColor: C.accent,
                  title: const Text(
                    'Also duck under video sound',
                    style: TextStyle(fontSize: 13),
                  ),
                  value: d.fromVideo,
                  onChanged: (v) {
                    ctl.setDuck((x) => x.fromVideo = v, record: true);
                    if (v) ctl.analyzeSpeech();
                  },
                ),
                if (ctl.analyzing)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: C.accent,
                          ),
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Finding speech…',
                          style: TextStyle(fontSize: 12, color: C.dim),
                        ),
                      ],
                    ),
                  )
                else if (ctl.duckEnv == null)
                  const Text(
                    'Record a voiceover (or enable video sound) to see ducking in action.',
                    style: TextStyle(fontSize: 11.5, color: C.dim),
                  ),
              ],
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'Tip: wear headphones when recording so the speaker audio isn’t picked up.',
                  style: TextStyle(fontSize: 11, color: C.dim),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _recording() => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      ValueListenableBuilder<int>(
        valueListenable: ctl.engine.playhead,
        builder: (_, t, _) => Text(
          fmtTime(math.max(0, t - ctl.recStartMs), frac: true),
          style: const TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
      const SizedBox(height: 10),
      SizedBox(
        height: 28,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < 24; i++)
              Container(
                width: 5,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                height:
                    4 +
                    24 *
                        (_level *
                                (0.5 + 0.5 * math.sin(i * 0.9 + _level * 9))
                                    .abs())
                            .clamp(0.0, 1.0),
                decoration: BoxDecoration(
                  color: C.accent2,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      GestureDetector(
        onTap: _stop,
        child: Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(
            color: C.accent2,
            shape: BoxShape.circle,
          ),
          child: const Icon(LucideIcons300.square, size: 34),
        ),
      ),
      const SizedBox(height: 8),
      const Text(
        'Recording… tap to finish',
        style: TextStyle(color: C.dim, fontSize: 12),
      ),
    ],
  );
}

// ---------------- Text to speech ----------------
class TtsPanel extends StatefulWidget {
  const TtsPanel({super.key, required this.ctl, required this.onDone});
  final EditorController ctl;
  final VoidCallback onDone;
  @override
  State<TtsPanel> createState() => _TtsPanelState();
}

class _TtsPanelState extends State<TtsPanel> {
  final _tc = TextEditingController();
  List<TtsVoice>? _voices;
  String? _lang;
  String? _err;
  bool _speaking = false;

  EditorController get ctl => widget.ctl;

  @override
  void initState() {
    super.initState();
    TtsService.voices()
        .then((v) {
          if (!mounted) return;
          setState(() {
            _voices = v;
            final cur = v.where((x) => x.name == TtsSettings.voice).firstOrNull;
            _lang =
                cur?.language ??
                (v.any((x) => x.language == 'en')
                    ? 'en'
                    : v.firstOrNull?.language);
            if (v.isEmpty) _err = 'No offline voices installed. Add one in Settings → System → Languages → Text-to-speech.';
          });
        })
        .catchError((e) {
          if (mounted) setState(() => _err = '$e');
        });
  }

  @override
  void dispose() {
    TtsService.stop();
    _tc.dispose();
    super.dispose();
  }

  Future<void> _preview() async {
    if (_tc.text.trim().isEmpty) return;
    setState(() => _speaking = true);
    try {
      await TtsService.speak(_tc.text);
    } catch (e) {
      _err = '$e';
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (mounted) setState(() => _speaking = false);
  }

  @override
  Widget build(BuildContext context) {
    final langs = {for (final v in _voices ?? <TtsVoice>[]) v.language};
    final voices = (_voices ?? <TtsVoice>[])
        .where((v) => v.language == _lang)
        .toList();
    return PanelShell(
      title: 'Text to speech',
      onDone: widget.onDone,
      height: 360,
      child: ListenableBuilder(
        listenable: ctl,
        builder: (_, _) => ListView(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          children: [
            TextField(
              controller: _tc,
              maxLines: 3,
              decoration: InputDecoration(
                filled: true,
                fillColor: C.surface3,
                hintText: 'Type what the voice should say…',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (_voices == null && _err == null)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: C.accent,
                    ),
                  ),
                ),
              )
            else ...[
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final l in langs)
                      _chip(
                        languageName(l),
                        _lang == l,
                        () => setState(() => _lang = l),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (var i = 0; i < voices.length; i++)
                      _chip(
                        '${voices[i].locale.split('-').skip(1).join('-')} · ${i + 1}',
                        TtsSettings.voice == voices[i].name,
                        () =>
                            setState(() => TtsSettings.voice = voices[i].name),
                      ),
                  ],
                ),
              ),
              LabeledSlider(
                label: 'Speed',
                value: TtsSettings.rate,
                min: 0.5,
                max: 2,
                display: '${TtsSettings.rate.toStringAsFixed(1)}x',
                onStart: () {},
                onChanged: (v) => setState(() => TtsSettings.rate = v),
                onEnd: () {},
              ),
              LabeledSlider(
                label: 'Pitch',
                value: TtsSettings.pitch,
                min: 0.5,
                max: 1.8,
                display: TtsSettings.pitch.toStringAsFixed(1),
                onStart: () {},
                onChanged: (v) => setState(() => TtsSettings.pitch = v),
                onEnd: () {},
              ),
            ],
            if (_err != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  _err!,
                  style: const TextStyle(color: C.accent2, fontSize: 12),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: OutlinedButton.icon(
                      onPressed: _speaking ? null : _preview,
                      icon: const Icon(LucideIcons300.play),
                      label: const Text('Listen'),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 44,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: C.accent,
                        foregroundColor: Colors.black,
                      ),
                      onPressed: ctl.speaking
                          ? null
                          : () => ctl.addSpeech(_tc.text),
                      icon: ctl.speaking
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.black,
                              ),
                            )
                          : const Icon(LucideIcons300.plus),
                      label: Text(
                        ctl.speaking ? 'Generating…' : 'Add at playhead',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Sound effects ----------------
class SfxPanel extends StatefulWidget {
  const SfxPanel({super.key, required this.ctl, required this.onDone});
  final EditorController ctl;
  final VoidCallback onDone;
  @override
  State<SfxPanel> createState() => _SfxPanelState();
}

class _SfxPanelState extends State<SfxPanel> {
  VideoPlayerController? _aud;
  String? _playing;

  @override
  void dispose() {
    _aud?.dispose();
    super.dispose();
  }

  Future<void> _audition(String id) async {
    await _aud?.dispose();
    _aud = null;
    setState(() => _playing = id);
    try {
      final c = VideoPlayerController.file(File(await Sfx.file(id)));
      _aud = c;
      await c.initialize();
      await c.play();
      c.addListener(() {
        if (mounted && c.value.position >= c.value.duration && _playing == id) {
          setState(() => _playing = null);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _playing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PanelShell(
      title: 'Sound effects',
      onDone: widget.onDone,
      height: 300,
      child: GridView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          childAspectRatio: 1.55,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: sfxLibrary.length,
        itemBuilder: (_, i) {
          final d = sfxLibrary[i];
          final on = _playing == d.id;
          return GestureDetector(
            onTap: () => _audition(d.id),
            child: Container(
              decoration: BoxDecoration(
                color: C.surface3,
                borderRadius: BorderRadius.circular(12),
                border: on ? Border.all(color: C.accent, width: 2) : null,
              ),
              child: Stack(
                children: [
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          d.icon,
                          size: 22,
                          color: on ? C.accent : Colors.white,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          d.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 2,
                    top: 2,
                    child: GestureDetector(
                      onTap: () => widget.ctl.addSfx(d.id),
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: const BoxDecoration(
                          color: C.accent,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          LucideIcons300.plus,
                          size: 18,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
