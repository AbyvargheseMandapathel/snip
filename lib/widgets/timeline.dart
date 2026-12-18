import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/project.dart';
import '../services/thumbs.dart';
import '../state/editor_controller.dart';
import '../theme.dart';

import 'package:lucide_icons_flutter/lucide_icons_300.dart';

const double _rulerH = 24;
const double _mainH = 58;
const double _laneH = 32;
const double _gap = 6;

class TimelineView extends StatefulWidget {
  const TimelineView({
    super.key,
    required this.ctl,
    required this.onAddMedia,
    required this.onTransition,
  });
  final EditorController ctl;
  final VoidCallback onAddMedia;
  final void Function(TClip) onTransition;
  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> {
  final sc = ScrollController();
  bool _userScrolling = false;
  bool _multi = false;
  final _ptrs = <int, Offset>{};
  double _baseDist = 0, _baseZoom = 60;
  double _lastZoom = 60;
  int? _dragIdx;
  double _dragDx = 0;

  EditorController get ctl => widget.ctl;
  double get pxMs => ctl.pxPerSec / 1000;

  @override
  void initState() {
    super.initState();
    ctl.engine.playhead.addListener(_followPlayhead);
    ctl.addListener(_onCtl);
    _lastZoom = ctl.pxPerSec;
  }

  @override
  void dispose() {
    ctl.engine.playhead.removeListener(_followPlayhead);
    ctl.removeListener(_onCtl);
    sc.dispose();
    super.dispose();
  }

  void _followPlayhead() {
    if (_userScrolling || !sc.hasClients) return;
    final target = ctl.engine.playhead.value * pxMs;
    if ((sc.offset - target).abs() > 0.5) {
      sc.jumpTo(target.clamp(0.0, sc.position.maxScrollExtent));
    }
  }

  void _onCtl() {
    if (_lastZoom != ctl.pxPerSec) {
      _lastZoom = ctl.pxPerSec;
      WidgetsBinding.instance.addPostFrameCallback((_) => _followPlayhead());
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final vw = box.maxWidth;
        final pad = vw / 2;
        return Stack(
          children: [
            Listener(
              onPointerDown: (e) {
                _ptrs[e.pointer] = e.position;
                if (_ptrs.length == 2) {
                  final l = _ptrs.values.toList();
                  _baseDist = (l[0] - l[1]).distance;
                  _baseZoom = ctl.pxPerSec;
                  setState(() => _multi = true);
                }
              },
              onPointerMove: (e) {
                if (!_ptrs.containsKey(e.pointer)) return;
                _ptrs[e.pointer] = e.position;
                if (_ptrs.length == 2 && _baseDist > 10) {
                  final l = _ptrs.values.toList();
                  ctl.setZoom(_baseZoom * (l[0] - l[1]).distance / _baseDist);
                }
              },
              onPointerUp: (e) {
                _ptrs.remove(e.pointer);
                if (_ptrs.length < 2 && _multi) setState(() => _multi = false);
              },
              onPointerCancel: (e) {
                _ptrs.remove(e.pointer);
                if (_ptrs.length < 2 && _multi) setState(() => _multi = false);
              },
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n is ScrollStartNotification && n.dragDetails != null) {
                    _userScrolling = true;
                    if (ctl.engine.playing.value) ctl.engine.pause();
                  } else if (n is ScrollUpdateNotification && _userScrolling) {
                    ctl.engine.seek((sc.offset / pxMs).round());
                  } else if (n is ScrollEndNotification) {
                    _userScrolling = false;
                  }
                  return false;
                },
                child: SingleChildScrollView(
                  scrollDirection: Axis.vertical,
                  physics: const ClampingScrollPhysics(),
                  child: SingleChildScrollView(
                    controller: sc,
                    scrollDirection: Axis.horizontal,
                    physics: _multi
                        ? const NeverScrollableScrollPhysics()
                        : const ClampingScrollPhysics(),
                    child: ListenableBuilder(
                      listenable: ctl,
                      builder: (_, _) => _content(pad),
                    ),
                  ),
                ),
              ),
            ),
            // Fixed centre playhead with a rounded cap
            IgnorePointer(
              child: Align(
                alignment: Alignment.topCenter,
                child: Column(
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(3),
                          bottom: Radius.circular(6),
                        ),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 4),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Container(
                        width: 2,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          boxShadow: [
                            BoxShadow(color: Colors.black54, blurRadius: 3),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  List<int> _textRows(List<TextItem> items) {
    final ends = <int>[];
    final rows = <int>[];
    final sorted = [...items]..sort((a, b) => a.startMs.compareTo(b.startMs));
    final map = <String, int>{};
    for (final x in sorted) {
      var r = ends.indexWhere((e) => e <= x.startMs);
      if (r < 0) {
        ends.add(0);
        r = ends.length - 1;
      }
      ends[r] = x.startMs + x.durMs;
      map[x.id] = r;
    }
    for (final x in items) {
      rows.add(map[x.id]!);
    }
    return rows;
  }

  Widget _content(double pad) {
    final p = ctl.project;
    final total = p.totalMs;
    final contentW = pad * 2 + total * pxMs + 80;
    final audioLanes = p.audio.isEmpty
        ? 0
        : p.audio.map((a) => a.lane).reduce(math.max) + 1;
    final textRows = _textRows(p.texts);
    final nTextRows = p.texts.isEmpty ? 0 : textRows.reduce(math.max) + 1;
    final mainTop = _rulerH + 6;
    final audioTop = mainTop + _mainH + _gap + 2;
    final textTop =
        audioTop + audioLanes * (_laneH + 4) + (audioLanes > 0 ? _gap : 0);
    final h = textTop + nTextRows * (_laneH + 4) + 40;

    final children = <Widget>[
      Positioned(
        left: 0,
        top: 0,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(contentW, _rulerH),
            painter: _RulerPainter(ctl.pxPerSec, pad, total),
          ),
        ),
      ),
    ];

    // main clips
    var start = 0;
    for (var i = 0; i < p.main.length; i++) {
      final c = p.main[i];
      final w = math.max(8.0, c.durationMs * pxMs);
      final left = pad + start * pxMs;
      final sel = ctl.selKind == SelKind.main && ctl.selId == c.id;
      final dragging = _dragIdx == i;
      children.add(
        Positioned(
          key: ValueKey('m${c.id}'),
          left: left,
          top: mainTop,
          width: w,
          height: _mainH,
          child: Transform.translate(
            offset: Offset(dragging ? _dragDx : 0, dragging ? -6 : 0),
            child: _mainTile(c, i, w, sel),
          ),
        ),
      );
      if (i < p.main.length - 1) {
        final nxt = p.main[i + 1];
        final active = nxt.transition != 'none';
        children.add(
          Positioned(
            left: left + w - 12,
            top: mainTop + _mainH / 2 - 12,
            child: GestureDetector(
              onTap: () => widget.onTransition(nxt),
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: active ? C.accent : Colors.black87,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white24),
                ),
                child: Icon(
                  active ? LucideIcons300.sparkles : LucideIcons300.plus,
                  size: 14,
                  color: active ? Colors.black : Colors.white,
                ),
              ),
            ),
          ),
        );
      }
      start += c.durationMs;
    }
    children.add(
      Positioned(
        left: pad + start * pxMs + 10,
        top: mainTop,
        child: GestureDetector(
          onTap: widget.onAddMedia,
          child: Container(
            width: 54,
            height: _mainH,
            decoration: BoxDecoration(
              color: C.accent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              LucideIcons300.plus,
              color: Colors.black,
              size: 28,
            ),
          ),
        ),
      ),
    );

    for (final a in p.audio) {
      final sel = ctl.selKind == SelKind.audio && ctl.selId == a.id;
      final w = math.max(10.0, a.durationMs * pxMs);
      children.add(
        Positioned(
          key: ValueKey('a${a.id}'),
          left: pad + a.startMs * pxMs,
          top: audioTop + a.lane * (_laneH + 4),
          width: w,
          height: _laneH,
          child: _laneTile(
            selected: sel,
            color: C.audioClip,
            onTap: () => ctl.select(SelKind.audio, a.id),
            onMove: (dx) => ctl.edit(
              () => a.startMs = math.max(0, a.startMs + (dx / pxMs).round()),
              record: false,
              reseek: false,
            ),
            onTrim: (fromStart, dx) => ctl.edit(
              () => ctl.trimAudio(
                a,
                fromStart: fromStart,
                deltaTimelineMs: (dx / pxMs).round(),
              ),
              record: false,
              reseek: false,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _WavePainter(
                    a.path.hashCode ^ a.sourceStartMs,
                    a.volume,
                    a.voice
                        ? C.accent
                        : (a.sfx ? const Color(0xFFFFB347) : Colors.white),
                  ),
                ),
                if (!a.voice && !a.sfx && ctl.duckEnv != null)
                  CustomPaint(
                    painter: _DuckPainter(ctl.duckEnv!.sliceFor(a), pxMs * 50),
                  ),
                if (a.beats.isNotEmpty)
                  CustomPaint(
                    painter: _BeatPainter([
                      for (final t in ctl.clipBeats(a, audioLane: true))
                        (t - a.startMs) * pxMs,
                    ], full: true),
                  ),
                Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    margin: const EdgeInsets.only(left: 5, top: 3),
                    padding: const EdgeInsets.fromLTRB(5, 1, 7, 1),
                    constraints: BoxConstraints(
                      maxWidth: math.max(20.0, w - 12),
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          a.voice
                              ? LucideIcons300.mic
                              : (a.sfx
                                    ? LucideIcons300.zap
                                    : LucideIcons300.music),
                          size: 10,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            a.name ?? 'Audio',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 9.5,
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    for (var i = 0; i < p.texts.length; i++) {
      final x = p.texts[i];
      final sel = ctl.selKind == SelKind.text && ctl.selId == x.id;
      children.add(
        Positioned(
          key: ValueKey('t${x.id}'),
          left: pad + x.startMs * pxMs,
          top: textTop + textRows[i] * (_laneH + 4),
          width: math.max(10.0, x.durMs * pxMs),
          height: _laneH,
          child: _laneTile(
            selected: sel,
            color: C.textClip,
            onTap: () {
              ctl.select(SelKind.text, x.id);
            },
            onMove: (dx) => ctl.edit(
              () => x.startMs = math.max(0, x.startMs + (dx / pxMs).round()),
              record: false,
              reseek: false,
            ),
            onTrim: (fromStart, dx) => ctl.edit(
              () => ctl.trimText(
                x,
                fromStart: fromStart,
                deltaTimelineMs: (dx / pxMs).round(),
              ),
              record: false,
              reseek: false,
            ),
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Row(
                children: [
                  Icon(
                    x.sticker
                        ? LucideIcons300.smile
                        : (x.caption
                              ? LucideIcons300.captions
                              : LucideIcons300.type),
                    size: 11,
                    color: Colors.white70,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      x.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: contentW,
      height: math.max(h, 150),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: ctl.deselect,
        child: Stack(clipBehavior: Clip.none, children: children),
      ),
    );
  }

  Widget _mainTile(TClip c, int i, double w, bool sel) {
    final p = ctl.project;
    return GestureDetector(
      onTap: () => ctl.select(SelKind.main, c.id),
      onLongPressStart: (_) {
        ctl.select(SelKind.main, c.id);
        setState(() {
          _dragIdx = i;
          _dragDx = 0;
        });
      },
      onLongPressMoveUpdate: (d) =>
          setState(() => _dragDx = d.offsetFromOrigin.dx),
      onLongPressEnd: (_) {
        final from = _dragIdx;
        if (from != null) {
          final centers = <double>[];
          var s = 0;
          for (final m in p.main) {
            centers.add(s + m.durationMs / 2);
            s += m.durationMs;
          }
          final target = centers[from] + _dragDx / pxMs;
          var to = 0;
          var acc = 0;
          for (var k = 0; k < p.main.length; k++) {
            acc += p.main[k].durationMs;
            if (target >= acc) to = k + 1;
          }
          to = to.clamp(0, p.main.length - 1);
          setState(() {
            _dragIdx = null;
            _dragDx = 0;
          });
          ctl.reorderMain(from, to);
        }
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 0.75),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: sel ? Border.all(color: C.accent, width: 2) : null,
                boxShadow: _dragIdx == i
                    ? const [BoxShadow(color: Colors.black87, blurRadius: 12)]
                    : null,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(sel ? 6 : 8),
                child: RepaintBoundary(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _Strip(clip: c, width: w, height: _mainH),
                      Positioned(
                        left: 6,
                        bottom: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${c.speed != 1 ? '${c.speed.toStringAsFixed(c.speed % 1 == 0 ? 0 : 1)}x Â· ' : ''}${fmtTime(c.durationMs, frac: true)}',
                            style: const TextStyle(fontSize: 9.5),
                          ),
                        ),
                      ),
                      if (c.muted)
                        const Positioned(
                          right: 6,
                          top: 4,
                          child: Icon(
                            LucideIcons300.volumeX,
                            size: 13,
                            color: Colors.white70,
                          ),
                        ),
                      if (c.beats.isNotEmpty)
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _BeatPainter([
                              for (final t in ctl.clipBeats(
                                c,
                                audioLane: false,
                              ))
                                (t - p.mainStart(i)) * pxMs,
                            ], full: false),
                          ),
                        ),
                      for (final k in c.keyframes)
                        Positioned(
                          left: (k.tMs * pxMs - 5).clamp(0.0, w - 10),
                          top: 4,
                          child: Transform.rotate(
                            angle: math.pi / 4,
                            child: Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: C.accent,
                                border: Border.all(
                                  color: Colors.black,
                                  width: 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (sel) ...[
            _handle(
              true,
              (dx) => ctl.edit(
                () => ctl.trimMain(
                  c,
                  fromStart: true,
                  deltaTimelineMs: (dx / pxMs).round(),
                ),
                record: false,
                reseek: false,
              ),
            ),
            _handle(
              false,
              (dx) => ctl.edit(
                () => ctl.trimMain(
                  c,
                  fromStart: false,
                  deltaTimelineMs: (dx / pxMs).round(),
                ),
                record: false,
                reseek: false,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _handle(bool left, void Function(double dx) onDrag) {
    return Positioned(
      left: left ? -10 : null,
      right: left ? null : -10,
      top: 0,
      bottom: 0,
      width: 26,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => ctl.checkpoint(),
        onHorizontalDragUpdate: (d) => onDrag(d.delta.dx),
        onHorizontalDragEnd: (_) => ctl.edit(() {}, record: false),
        child: Align(
          alignment: left ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 14,
            decoration: BoxDecoration(
              color: C.accent,
              borderRadius: BorderRadius.horizontal(
                left: Radius.circular(left ? 7 : 0),
                right: Radius.circular(left ? 0 : 7),
              ),
            ),
            child: Center(
              child: Container(
                width: 2,
                height: 16,
                decoration: BoxDecoration(
                  color: Colors.black38,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _laneTile({
    required bool selected,
    required Color color,
    required VoidCallback onTap,
    required void Function(double dx) onMove,
    required void Function(bool fromStart, double dx) onTrim,
    required Widget child,
  }) {
    return GestureDetector(
      onTap: onTap,
      onHorizontalDragStart: (_) {
        onTap();
        ctl.checkpoint();
      },
      onHorizontalDragUpdate: (d) => onMove(d.delta.dx),
      onHorizontalDragEnd: (_) => ctl.edit(() {}, record: false),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(7),
                border: selected
                    ? Border.all(color: C.accent, width: 1.8)
                    : Border.all(color: C.hairline),
              ),
              clipBehavior: Clip.antiAlias,
              child: child,
            ),
          ),
          if (selected) ...[
            _handle(true, (dx) => onTrim(true, dx)),
            _handle(false, (dx) => onTrim(false, dx)),
          ],
        ],
      ),
    );
  }
}

class _Strip extends StatelessWidget {
  const _Strip({required this.clip, required this.width, required this.height});
  final TClip clip;
  final double width, height;

  @override
  Widget build(BuildContext context) {
    final n = (width / height).round().clamp(1, 48);
    return Row(
      children: [
        for (var i = 0; i < n; i++)
          Expanded(
            child: clip.kind == MediaKind.image
                ? Image.file(
                    File(clip.path),
                    fit: BoxFit.cover,
                    height: height,
                    cacheHeight: 120,
                  )
                : _Thumb(
                    path: clip.path,
                    ms:
                        clip.sourceStartMs +
                        ((i + 0.5) / n * clip.sourceDurMs).round(),
                  ),
          ),
      ],
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.path, required this.ms});
  final String path;
  final int ms;
  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: Thumbs.frame(path, ms),
      builder: (_, s) => s.data == null
          ? const ColoredBox(color: C.videoClip)
          : Image.memory(
              s.data!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              height: _mainH,
            ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  _RulerPainter(this.pxPerSec, this.pad, this.totalMs);
  final double pxPerSec, pad;
  final int totalMs;

  @override
  void paint(Canvas canvas, Size size) {
    const steps = [0.5, 1, 2, 5, 10, 15, 30, 60, 120];
    final step = steps.firstWhere((s) => s * pxPerSec >= 64, orElse: () => 120);
    final paint = Paint()
      ..color = const Color(0xFF55555A)
      ..strokeWidth = 1;
    final total = totalMs / 1000 + 2;
    for (double s = 0; s <= total; s += step / 2) {
      final x = pad + s * pxPerSec;
      final major = ((s / step) % 1).abs() < 0.001;
      canvas.drawLine(
        Offset(x, size.height - (major ? 8 : 4)),
        Offset(x, size.height),
        paint,
      );
      if (major) {
        final tp = TextPainter(
          text: TextSpan(
            text: fmtTime((s * 1000).round()),
            style: const TextStyle(
              fontSize: 9.5,
              color: C.dim,
              fontFamily: 'Poppins',
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, 3));
      }
    }
  }

  @override
  bool shouldRepaint(_RulerPainter o) =>
      o.pxPerSec != pxPerSec || o.pad != pad || o.totalMs != totalMs;
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.seed, this.volume, this.tint);
  final int seed;
  final double volume;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(seed);
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final mid = size.height / 2 + 6;
    var env = 0.5;
    for (double x = 4; x < size.width; x += 4) {
      env = (env * 0.7 + rnd.nextDouble() * 0.6).clamp(0.12, 1.0);
      final h = env * (size.height - 16) * (0.5 + volume.clamp(0, 2) / 4);
      canvas.drawLine(Offset(x, mid - h / 2), Offset(x, mid + h / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_WavePainter o) =>
      o.seed != seed || o.volume != volume || o.tint != tint;
}

class _BeatPainter extends CustomPainter {
  _BeatPainter(this.xs, {required this.full});
  final List<double> xs;
  final bool full;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = C.accent
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (final x in xs) {
      if (x < 1 || x > size.width - 1) continue;
      canvas.drawLine(
        Offset(x, size.height - 7),
        Offset(x, size.height - 1),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BeatPainter o) =>
      o.xs.length != xs.length ||
      (xs.isNotEmpty && o.xs.first != xs.first) ||
      o.full != full;
}

/// Volume line showing where auto-ducking dips the music.
class _DuckPainter extends CustomPainter {
  _DuckPainter(this.gains, this.pxPerStep);
  final List<double> gains;
  final double pxPerStep;
  @override
  void paint(Canvas canvas, Size size) {
    if (gains.length < 2) return;
    final path = Path();
    for (var i = 0; i < gains.length; i++) {
      final x = i * pxPerStep;
      final y = 4 + (1 - gains[i]) * (size.height - 8);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeJoin = StrokeJoin.round
        ..color = C.accent,
    );
  }

  @override
  bool shouldRepaint(_DuckPainter o) =>
      o.pxPerStep != pxPerStep ||
      o.gains.length != gains.length ||
      o.gains.fold(0.0, (a, b) => a + b) != gains.fold(0.0, (a, b) => a + b);
}
