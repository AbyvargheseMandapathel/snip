import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../models/color_math.dart';
import '../models/project.dart';
import '../state/editor_controller.dart';
import '../theme.dart';

import 'package:lucide_icons_flutter/lucide_icons_300.dart';

class PreviewCanvas extends StatelessWidget {
  const PreviewCanvas({super.key, required this.ctl});
  final EditorController ctl;

  @override
  Widget build(BuildContext context) {
    final p = ctl.project;
    return LayoutBuilder(
      builder: (context, box) {
        final r = p.preset.ratio;
        var w = box.maxWidth, h = w / r;
        if (h > box.maxHeight) {
          h = box.maxHeight;
          w = h * r;
        }
        return Center(
          child: RepaintBoundary(
            child: Container(
              width: w,
              height: h,
              decoration: BoxDecoration(
                color: Color(p.bgColor),
                borderRadius: BorderRadius.circular(16),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _VideoLayer(ctl: ctl),
                  _TextLayer(ctl: ctl, w: w, h: h),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VideoLayer extends StatelessWidget {
  const _VideoLayer({required this.ctl});
  final EditorController ctl;

  @override
  Widget build(BuildContext context) {
    final eng = ctl.engine;
    return ListenableBuilder(
      listenable: Listenable.merge([eng.activeTick, ctl]),
      builder: (context, _) {
        final p = ctl.project;
        if (p.main.isEmpty) {
          return const Center(
            child: Icon(
              LucideIcons300.clapperboard,
              color: C.surface3,
              size: 48,
            ),
          );
        }
        final at = eng.mainAt(eng.playhead.value)!;
        final clip = p.main[at.index];
        final content = _clipContent(clip);
        final cf = Grade.of(clip).toColorFilter();
        Widget child = cf == null
            ? content
            : ColorFiltered(colorFilter: cf, child: content);
        final hasTr = clip.transition != 'none' && at.index != 0;
        if (!hasTr && clip.keyframes.isEmpty) return child;
        // Playhead-driven wrapper (transition-in + keyframe animation).
        return ValueListenableBuilder<int>(
          valueListenable: eng.playhead,
          child: child,
          builder: (_, t, c) {
            final local = t - at.start;
            Widget w = c!;
            if (clip.keyframes.isNotEmpty) {
              final k = Keyframe.sample(clip.keyframes, local);
              w = Opacity(
                opacity: k.opacity.clamp(0.0, 1.0),
                child: FractionalTranslation(
                  translation: Offset(k.x / 2, k.y / 2),
                  child: Transform.rotate(
                    angle: k.rotation * math.pi / 180,
                    child: Transform.scale(scale: k.scale, child: w),
                  ),
                ),
              );
            }
            if (hasTr) {
              final d = clip.transitionMs.clamp(
                100,
                math.max(100, clip.durationMs ~/ 2),
              );
              if (local < d) {
                w = _applyTransition(
                  clip.transition,
                  Curves.easeOutCubic.transform(local / d),
                  w,
                );
              }
            }
            return w;
          },
        );
      },
    );
  }

  Widget _clipContent(TClip c) {
    Widget media;
    if (c.kind == MediaKind.image) {
      media = Image.file(
        File(c.path),
        fit: c.fill ? BoxFit.cover : BoxFit.contain,
        gaplessPlayback: true,
      );
    } else {
      final v = ctl.engine.controllerFor(c.id);
      if (v == null) return const SizedBox.expand();
      final sz = v.value.size;
      media = FittedBox(
        fit: c.fill ? BoxFit.cover : BoxFit.contain,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: c.rotation % 180 == 0 ? sz.width : sz.height,
          height: c.rotation % 180 == 0 ? sz.height : sz.width,
          child: RotatedBox(
            quarterTurns: c.rotation ~/ 90,
            child: SizedBox(
              width: sz.width,
              height: sz.height,
              child: VideoPlayer(v),
            ),
          ),
        ),
      );
    }
    if (c.kind == MediaKind.image && c.rotation != 0) {
      media = RotatedBox(quarterTurns: c.rotation ~/ 90, child: media);
    }
    if (c.mirror) media = Transform.flip(flipX: true, child: media);
    return SizedBox.expand(child: media);
  }

  Widget _applyTransition(String type, double p, Widget child) {
    switch (type) {
      case 'fade':
        return Opacity(opacity: p, child: child);
      case 'dip':
        return Opacity(opacity: p < 0.5 ? 0 : (p - 0.5) * 2, child: child);
      case 'slide_l':
        return FractionalTranslation(
          translation: Offset(1 - p, 0),
          child: child,
        );
      case 'slide_r':
        return FractionalTranslation(
          translation: Offset(-(1 - p), 0),
          child: child,
        );
      case 'slide_up':
        return FractionalTranslation(
          translation: Offset(0, 1 - p),
          child: child,
        );
      case 'zoom_in':
        return Opacity(
          opacity: p,
          child: Transform.scale(scale: 1.6 - 0.6 * p, child: child),
        );
      case 'zoom_out':
        return Opacity(
          opacity: p,
          child: Transform.scale(scale: 0.4 + 0.6 * p, child: child),
        );
      case 'wipe_l':
        return ClipRect(clipper: _WipeClipper(p), child: child);
      case 'spin':
        return Opacity(
          opacity: p,
          child: Transform.rotate(
            angle: (1 - p) * math.pi,
            child: Transform.scale(scale: 0.4 + 0.6 * p, child: child),
          ),
        );
    }
    return child;
  }
}

class _WipeClipper extends CustomClipper<Rect> {
  _WipeClipper(this.p);
  final double p;
  @override
  Rect getClip(Size s) => Rect.fromLTWH(0, 0, s.width * p, s.height);
  @override
  bool shouldReclip(_WipeClipper o) => o.p != p;
}

class _TextLayer extends StatefulWidget {
  const _TextLayer({required this.ctl, required this.w, required this.h});
  final EditorController ctl;
  final double w, h;
  @override
  State<_TextLayer> createState() => _TextLayerState();
}

class _TextLayerState extends State<_TextLayer> {
  final _snapV = ValueNotifier(false);
  final _snapH = ValueNotifier(false);
  double _startSize = 0.06, _startRot = 0;

  @override
  void dispose() {
    _snapV.dispose();
    _snapH.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctl = widget.ctl;
    return ListenableBuilder(
      listenable: Listenable.merge([ctl, ctl.engine.playhead]),
      builder: (context, _) {
        final t = ctl.engine.playhead.value;
        final items = ctl.project.texts
            .where((x) => t >= x.startMs && t < x.startMs + x.durMs)
            .toList();
        return Stack(
          fit: StackFit.expand,
          children: [
            for (final x in items) _item(x, t),
            ValueListenableBuilder(
              valueListenable: _snapV,
              builder: (_, v, _) => v
                  ? Center(child: Container(width: 1, color: C.accent))
                  : const SizedBox(),
            ),
            ValueListenableBuilder(
              valueListenable: _snapH,
              builder: (_, v, _) => v
                  ? Center(child: Container(height: 1, color: C.accent))
                  : const SizedBox(),
            ),
          ],
        );
      },
    );
  }

  Widget _item(TextItem x, int t) {
    final ctl = widget.ctl;
    final selected = ctl.selKind == SelKind.text && ctl.selId == x.id;
    final f = fontById(x.fontId);
    final px = x.size * widget.h;
    final local = t - x.startMs;
    double opacity = 1, scale = 1, slide = 0;
    var text = x.text;
    final k = (local / 350).clamp(0.0, 1.0);
    switch (x.anim) {
      case 'fade':
        opacity = k;
      case 'pop':
        scale = 0.5 + 0.5 * Curves.easeOutBack.transform(k);
        opacity = k.clamp(0.0, 1.0);
      case 'slide_up':
        slide = (1 - Curves.easeOutCubic.transform(k)) * px * 1.5;
        opacity = k;
      case 'typewriter':
        final n =
            (x.text.length *
                    (local / math.max(300, math.min(1500, x.durMs ~/ 2))))
                .clamp(0, x.text.length)
                .floor();
        text = x.text.substring(0, n);
    }
    final shadows = x.shadow
        ? const [
            Shadow(
              color: Color(0xAA000000),
              blurRadius: 6,
              offset: Offset(1, 2),
            ),
          ]
        : null;
    TextStyle style(Paint? stroke) => TextStyle(
      fontFamily: f.family,
      fontSize: px,
      height: 1.15,
      fontWeight: FontWeight.w700,
      color: stroke == null ? Color(x.color) : null,
      foreground: stroke,
      shadows: stroke == null ? shadows : null,
    );
    final align = x.align == 0
        ? TextAlign.left
        : (x.align == 2 ? TextAlign.right : TextAlign.center);
    Widget label = Stack(
      children: [
        if (x.strokeWidth > 0 && !x.sticker)
          Text(
            text,
            textAlign: align,
            style: style(
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeJoin = StrokeJoin.round
                ..strokeWidth = x.strokeWidth * px * 0.35
                ..color = Color(x.strokeColor),
            ),
          ),
        Text(text, textAlign: align, style: style(null)),
      ],
    );
    if (x.bgColor != 0 && !x.sticker) {
      label = Container(
        padding: EdgeInsets.symmetric(
          horizontal: px * 0.4,
          vertical: px * 0.15,
        ),
        decoration: BoxDecoration(
          color: Color(x.bgColor),
          borderRadius: BorderRadius.circular(px * 0.25),
        ),
        child: label,
      );
    }
    label = Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: Offset(0, slide),
        child: Transform.scale(scale: scale, child: label),
      ),
    );
    return Align(
      alignment: Alignment(x.dx, x.dy),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => ctl.select(SelKind.text, x.id),
        onScaleStart: (_) {
          ctl.select(SelKind.text, x.id);
          ctl.checkpoint();
          _startSize = x.size;
          _startRot = x.rotation;
        },
        onScaleUpdate: (d) {
          var nx = (x.dx + d.focalPointDelta.dx / (widget.w / 2)).clamp(
            -1.0,
            1.0,
          );
          var ny = (x.dy + d.focalPointDelta.dy / (widget.h / 2)).clamp(
            -1.0,
            1.0,
          );
          final sv = nx.abs() < 0.04, sh = ny.abs() < 0.03;
          if (sv) nx = 0;
          if (sh) ny = 0;
          _snapV.value = sv;
          _snapH.value = sh;
          ctl.edit(
            () {
              x.dx = nx;
              x.dy = ny;
              if (d.pointerCount > 1) {
                x.size = (_startSize * d.scale).clamp(0.025, 0.4);
                x.rotation = _startRot + d.rotation * 180 / math.pi;
              }
            },
            record: false,
            reseek: false,
          );
        },
        onScaleEnd: (_) {
          _snapV.value = false;
          _snapH.value = false;
        },
        child: Transform.rotate(
          angle: x.rotation * math.pi / 180,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: selected
                ? BoxDecoration(
                    border: Border.all(color: Colors.white, width: 1.2),
                    borderRadius: BorderRadius.circular(4),
                  )
                : null,
            child: label,
          ),
        ),
      ),
    );
  }
}
