import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/project.dart';
import '../state/editor_controller.dart';
import '../theme.dart';
import '../widgets/panels.dart';
import '../widgets/preview.dart';
import '../widgets/timeline.dart';
import 'export_screen.dart';
import '../models/template.dart';
import '../services/template_store.dart';

import 'package:share_plus/share_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';

enum Panel {
  none,
  speed,
  volume,
  filter,
  adjust,
  transition,
  canvas,
  text,
  sticker,
  keyframe,
  caption,
  beats,
  audio,
  tts,
  sfx,
}

class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    required this.project,
    this.pickOnOpen = false,
  });
  final Project project;
  final bool pickOnOpen;
  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen>
    with WidgetsBindingObserver {
  late final EditorController ctl;
  Panel panel = Panel.none;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ctl = EditorController(widget.project)..addListener(_onCtl);
    if (widget.pickOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _addMedia());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) {
      ctl.engine.pause();
      ctl.saveNow(); // crash safety: persist whenever we leave the foreground
    }
  }

  void _onCtl() {
    final t = ctl.toast;
    if (t != null) {
      ctl.toast = null;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(t),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ctl.removeListener(_onCtl);
    ctl.dispose();
    super.dispose();
  }

  Future<void> _addMedia() async {
    ctl.engine.pause();
    try {
      final files = await ImagePicker().pickMultipleMedia();
      if (files.isNotEmpty) await ctl.importMedia(files);
    } catch (e) {
      ctl.say('Picker error: $e');
    }
  }

  Future<void> _addMusic() async {
    ctl.engine.pause();
    final r = await FilePicker.pickFiles(type: FileType.audio);
    final f = r.firstOrNull;
    if (f != null && f.path != null) await ctl.importAudio(f.path!, f.name);
  }

  void _open(Panel p) => setState(() => panel = p);
  void _close() => setState(() => panel = Panel.none);

  /// Ensure a main clip is selected (auto-pick the clip under the playhead).
  TClip? _needMain() {
    if (ctl.project.main.isEmpty) {
      ctl.say('Add a clip first');
      return null;
    }
    if (ctl.selMain == null) {
      final at = ctl.engine.mainAt(ctl.engine.playhead.value)!;
      ctl.select(SelKind.main, ctl.project.main[at.index].id);
    }
    return ctl.selMain;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (_, _) => ctl.saveNow(),
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _topBar(),
              Expanded(
                flex: 5,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: PreviewCanvas(ctl: ctl),
                ),
              ),
              _controls(),
              Expanded(
                flex: 3,
                child: TimelineView(
                  ctl: ctl,
                  onAddMedia: _addMedia,
                  onTransition: (c) {
                    ctl.select(SelKind.main, c.id);
                    _open(Panel.transition);
                  },
                ),
              ),
              ListenableBuilder(
                listenable: ctl,
                builder: (_, _) => AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.bottomCenter,
                  child: panel == Panel.none ? _toolbar() : _panel(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _templateMenu() async {
    ctl.engine.pause();
    final act = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.surface2,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(LucideIcons300.layoutTemplate),
              title: const Text('Save as template'),
              subtitle: const Text('Keep this look to reuse with new media'),
              onTap: () => Navigator.pop(context, 'save'),
            ),
            ListTile(
              leading: const Icon(LucideIcons300.share),
              title: const Text('Share as template file'),
              onTap: () => Navigator.pop(context, 'share'),
            ),
          ],
        ),
      ),
    );
    if (act == null || !mounted) return;
    if (ctl.project.main.isEmpty) return ctl.say('Add clips first');
    final tc = TextEditingController(text: ctl.project.name);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: C.surface2,
        title: const Text('Template name'),
        content: TextField(controller: tc, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, tc.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    final t = Template.fromProject(ctl.project, name);
    if (act == 'save') {
      await TemplateStore.save(t);
      ctl.say('Saved "$name" to Templates');
    } else {
      final path = await TemplateStore.exportFile(t);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(path, mimeType: 'application/json')]),
      );
    }
  }

  Widget _circleBtn(
    IconData i,
    VoidCallback? tap, {
    double size = 20,
    Color? color,
  }) => GestureDetector(
    onTap: tap,
    behavior: HitTestBehavior.opaque,
    child: SizedBox(
      width: 44,
      height: 44,
      child: Icon(i, size: size, color: color ?? Colors.white),
    ),
  );

  Widget _topBar() => SizedBox(
    height: 52,
    child: ListenableBuilder(
      listenable: ctl,
      builder: (_, _) => Row(
        children: [
          const SizedBox(width: 6),
          _circleBtn(LucideIcons300.x, () => Navigator.pop(context), size: 22),
          const Spacer(),
          _circleBtn(
            LucideIcons300.undo2,
            ctl.canUndo ? ctl.undo : null,
            color: ctl.canUndo ? Colors.white : Colors.white24,
          ),
          _circleBtn(
            LucideIcons300.redo2,
            ctl.canRedo ? ctl.redo : null,
            color: ctl.canRedo ? Colors.white : Colors.white24,
          ),
          const Spacer(),
          if (ctl.importing)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: C.accent,
                ),
              ),
            ),
          _circleBtn(LucideIcons300.layoutTemplate, _templateMenu, size: 19),
          GestureDetector(
            onTap: () async {
              ctl.engine.pause();
              await ctl.saveNow();
              if (!mounted) return;
              if (ctl.project.main.isEmpty) {
                return ctl.say('Nothing to export yet');
              }
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ExportScreen(project: ctl.project),
                ),
              );
            },
            child: Container(
              height: 34,
              margin: const EdgeInsets.only(left: 2, right: 14),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: C.accent,
                borderRadius: BorderRadius.circular(17),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons300.arrowUpFromLine,
                    size: 15,
                    color: Colors.black,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Export',
                    style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _controls() => SizedBox(
    height: 54,
    child: Row(
      children: [
        const SizedBox(width: 14),
        ValueListenableBuilder<bool>(
          valueListenable: ctl.engine.playing,
          builder: (_, p, _) => GestureDetector(
            onTap: ctl.engine.toggle,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white38, width: 1.2),
              ),
              child: Icon(
                p ? LucideIcons300.pause : LucideIcons300.play,
                size: 17,
                color: Colors.white,
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        ValueListenableBuilder<int>(
          valueListenable: ctl.engine.playhead,
          builder: (_, t, _) => ListenableBuilder(
            listenable: ctl,
            builder: (_, _) => Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: fmtTime(t, frac: true),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextSpan(
                    text: '  /  ${fmtTime(ctl.project.totalMs, frac: true)}',
                    style: const TextStyle(color: C.dim),
                  ),
                ],
              ),
              style: const TextStyle(
                fontSize: 13,
                letterSpacing: 0.3,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const Spacer(),
        _circleBtn(
          LucideIcons300.zoomOut,
          () => ctl.setZoom(ctl.pxPerSec / 1.5),
          size: 19,
        ),
        _circleBtn(
          LucideIcons300.zoomIn,
          () => ctl.setZoom(ctl.pxPerSec * 1.5),
          size: 19,
        ),
        const SizedBox(width: 6),
      ],
    ),
  );

  // ---------- toolbars ----------

  Widget _toolbar() {
    final tools = <_Tool>[];
    switch (ctl.selKind) {
      case SelKind.none:
        tools.addAll([
          _Tool(LucideIcons300.imagePlus, 'Media', _addMedia),
          _Tool(LucideIcons300.music, 'Audio', () => _open(Panel.audio)),
          _Tool(LucideIcons300.type, 'Text', () {
            ctl.addText();
            _open(Panel.text);
          }),
          _Tool(LucideIcons300.smile, 'Stickers', () => _open(Panel.sticker)),
          _Tool(
            LucideIcons300.wandSparkles,
            'Filters',
            () => _needMain() == null ? null : _open(Panel.filter),
          ),
          _Tool(
            LucideIcons300.slidersHorizontal,
            'Adjust',
            () => _needMain() == null ? null : _open(Panel.adjust),
          ),
          _Tool(
            LucideIcons300.captions,
            'Captions',
            () => _open(Panel.caption),
          ),
          _Tool(LucideIcons300.audioLines, 'Beats', () {
            final a = ctl.project.audio.firstOrNull;
            if (a != null) {
              ctl.select(SelKind.audio, a.id);
              _open(Panel.beats);
            } else if (_needMain() != null) {
              _open(Panel.beats);
            }
          }),
          _Tool(LucideIcons300.ratio, 'Canvas', () => _open(Panel.canvas)),
          _Tool(LucideIcons300.scissors, 'Split', () {
            _needMain();
            ctl.split();
          }),
        ]);
      case SelKind.main:
        final c = ctl.selMain!;
        tools.addAll([
          _Tool(LucideIcons300.scissors, 'Split', ctl.split),
          _Tool(
            LucideIcons300.gauge,
            'Speed',
            c.kind == MediaKind.image
                ? () => ctl.say('Speed applies to video clips')
                : () => _open(Panel.speed),
          ),
          if (c.kind == MediaKind.video)
            _Tool(LucideIcons300.volume2, 'Volume', () => _open(Panel.volume)),
          _Tool(
            LucideIcons300.diamond,
            'Keyframes',
            () => _open(Panel.keyframe),
          ),
          if (c.kind == MediaKind.video)
            _Tool(LucideIcons300.audioLines, 'Beats', () => _open(Panel.beats)),
          _Tool(
            LucideIcons300.wandSparkles,
            'Filters',
            () => _open(Panel.filter),
          ),
          _Tool(
            LucideIcons300.slidersHorizontal,
            'Adjust',
            () => _open(Panel.adjust),
          ),
          _Tool(
            LucideIcons300.layers,
            'Transition',
            () => _open(Panel.transition),
          ),
          _Tool(
            LucideIcons300.rotateCw,
            'Rotate',
            () => ctl.edit(
              () => c.rotation = (c.rotation + 90) % 360,
              reseek: false,
            ),
          ),
          _Tool(
            LucideIcons300.flipHorizontal2,
            'Mirror',
            () => ctl.edit(() => c.mirror = !c.mirror, reseek: false),
          ),
          _Tool(
            c.fill ? LucideIcons300.minimize : LucideIcons300.maximize,
            c.fill ? 'Fit' : 'Fill',
            () => ctl.edit(() => c.fill = !c.fill, reseek: false),
          ),
          if (c.kind == MediaKind.video)
            _Tool(LucideIcons300.listMusic, 'Extract', ctl.extractAudio),
          _Tool(LucideIcons300.copy, 'Duplicate', ctl.duplicateSelected),
          _Tool(
            LucideIcons300.trash2,
            'Delete',
            ctl.deleteSelected,
            danger: true,
          ),
        ]);
      case SelKind.audio:
        tools.addAll([
          _Tool(LucideIcons300.scissors, 'Split', ctl.split),
          _Tool(LucideIcons300.volume2, 'Volume', () => _open(Panel.volume)),
          _Tool(LucideIcons300.gauge, 'Speed', () => _open(Panel.speed)),
          _Tool(LucideIcons300.audioLines, 'Beats', () => _open(Panel.beats)),
          _Tool(LucideIcons300.copy, 'Duplicate', ctl.duplicateSelected),
          _Tool(
            LucideIcons300.trash2,
            'Delete',
            ctl.deleteSelected,
            danger: true,
          ),
        ]);
      case SelKind.text:
        final x = ctl.selText!;
        tools.addAll([
          if (!x.sticker)
            _Tool(LucideIcons300.pencil, 'Edit', () => _open(Panel.text)),
          if (!x.sticker)
            _Tool(LucideIcons300.speech, 'Read aloud', () => ctl.readAloud(x)),
          _Tool(LucideIcons300.scissors, 'Split', ctl.split),
          _Tool(LucideIcons300.copy, 'Duplicate', ctl.duplicateSelected),
          _Tool(
            LucideIcons300.trash2,
            'Delete',
            ctl.deleteSelected,
            danger: true,
          ),
        ]);
    }
    return Container(
      height: 70,
      margin: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: C.hairline),
      ),
      child: Row(
        children: [
          if (ctl.selKind != SelKind.none)
            GestureDetector(
              onTap: ctl.deselect,
              behavior: HitTestBehavior.opaque,
              child: Container(
                width: 40,
                height: 40,
                margin: const EdgeInsets.only(left: 10),
                decoration: const BoxDecoration(
                  color: C.surface3,
                  shape: BoxShape.circle,
                ),
                child: const Icon(LucideIcons300.chevronLeft, size: 20),
              ),
            ),
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              itemCount: tools.length,
              itemBuilder: (_, i) => _ToolButton(tool: tools[i]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel() {
    switch (panel) {
      case Panel.canvas:
        return CanvasPanel(ctl: ctl, onDone: _close);
      case Panel.audio:
        return AudioPanel(
          ctl: ctl,
          onMusic: _addMusic,
          onTts: () => _open(Panel.tts),
          onSfx: () => _open(Panel.sfx),
          onDone: _close,
        );
      case Panel.tts:
        return TtsPanel(ctl: ctl, onDone: () => _open(Panel.audio));
      case Panel.sfx:
        return SfxPanel(ctl: ctl, onDone: () => _open(Panel.audio));
      case Panel.caption:
        return CaptionPanel(ctl: ctl, onDone: _close);
      case Panel.sticker:
        return StickerPanel(ctl: ctl, onDone: _close);
      case Panel.text:
        final x = ctl.selText;
        return x == null
            ? _toolbar()
            : TextPanel(key: ValueKey(x.id), ctl: ctl, item: x, onDone: _close);
      default:
        final c = ctl.selKind == SelKind.audio ? ctl.selAudio : ctl.selMain;
        if (c == null) return _toolbar();
        return switch (panel) {
          Panel.speed => SpeedPanel(ctl: ctl, clip: c, onDone: _close),
          Panel.volume => VolumePanel(ctl: ctl, clip: c, onDone: _close),
          Panel.filter => FilterPanel(ctl: ctl, clip: c, onDone: _close),
          Panel.adjust => AdjustPanel(ctl: ctl, clip: c, onDone: _close),
          Panel.keyframe => KeyframePanel(ctl: ctl, clip: c, onDone: _close),
          Panel.beats => BeatPanel(
            ctl: ctl,
            clip: c,
            audioLane: ctl.selKind == SelKind.audio,
            onDone: _close,
          ),
          Panel.transition => TransitionPanel(
            ctl: ctl,
            clip: c,
            onDone: _close,
          ),
          _ => _toolbar(),
        };
    }
  }
}

class _Tool {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;
  _Tool(this.icon, this.label, this.onTap, {this.danger = false});
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.tool});
  final _Tool tool;
  @override
  Widget build(BuildContext context) {
    final color = tool.danger ? C.accent2 : Colors.white;
    return GestureDetector(
      onTap: tool.onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 64,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(tool.icon, size: 22, color: color, weight: 300),
            const SizedBox(height: 6),
            Text(
              tool.label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 0.1,
                color: tool.danger ? C.accent2 : C.dim,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
