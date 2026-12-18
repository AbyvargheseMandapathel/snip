import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../models/template.dart';
import '../services/template_store.dart';
import '../models/project.dart';
import '../services/project_store.dart';
import '../services/thumbs.dart';
import '../theme.dart';
import 'editor_screen.dart';

import 'package:lucide_icons_flutter/lucide_icons_300.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Project>? _drafts;
  List<Template> _templates = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await ProjectStore.list();
    final u = await TemplateStore.user();
    if (mounted) {
      setState(() {
        _drafts = l;
        _templates = [...TemplateStore.builtins(), ...u];
      });
    }
  }

  Future<void> _open(Project p, {bool pick = false}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EditorScreen(project: p, pickOnOpen: pick),
      ),
    );
    _load();
  }

  void _newProject() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final p = Project(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      name: 'Project ${(_drafts?.length ?? 0) + 1}',
      createdAt: now,
      updatedAt: now,
    );
    _open(p, pick: true);
  }

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(content: Text(m), behavior: SnackBarBehavior.floating),
    );

  Future<void> _useTemplate(Template t) async {
    final files = await ImagePicker().pickMultipleMedia(
      limit: t.slots < 2 ? 2 : t.slots,
    );
    if (files.isEmpty) return;
    setState(() => _busy = true);
    try {
      final p = await TemplateStore.apply(t, files);
      await ProjectStore.save(p);
      if (!mounted) return;
      setState(() => _busy = false);
      if (files.length < t.slots) {
        _toast('Used ${files.length} of ${t.slots} slots');
      }
      await _open(p);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        _toast('Could not apply template: $e');
      }
    }
  }

  Future<void> _importTemplate() async {
    final r = await FilePicker.pickFiles(type: FileType.any);
    final f = r.firstOrNull;
    if (f == null || f.path == null) return;
    try {
      final t = await TemplateStore.importFile(f.path!);
      await _load();
      _toast('Imported "${t.name}"');
    } catch (e) {
      _toast('Not a valid Snip template');
    }
  }

  Future<void> _templateSheet(Template t) async {
    final act = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.surface2,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _TemplateThumb(t: t, size: 96),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.name,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          t.blurb,
                          style: const TextStyle(color: C.dim, fontSize: 12.5),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${t.slots} clips · ${fmtTime(t.durationMs)} · ${t.graph.aspect}',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: C.accent,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.pop(context, 'use'),
                  child: Text(
                    'Use template (${t.slots} clips)',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () => Navigator.pop(context, 'share'),
                    icon: const Icon(LucideIcons300.share, size: 18),
                    label: const Text('Share file'),
                  ),
                  const Spacer(),
                  if (!t.builtin)
                    TextButton.icon(
                      onPressed: () => Navigator.pop(context, 'del'),
                      icon: const Icon(
                        LucideIcons300.trash2,
                        size: 18,
                        color: C.accent2,
                      ),
                      label: const Text(
                        'Delete',
                        style: TextStyle(color: C.accent2),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (act == 'use') {
      await _useTemplate(t);
    } else if (act == 'share') {
      final path = await TemplateStore.exportFile(t);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(path, mimeType: 'application/json')]),
      );
    } else if (act == 'del') {
      await TemplateStore.delete(t);
      _load();
    }
  }

  Future<void> _duplicate(Project p) async {
    final now = DateTime.now();
    final c = Project.decode(p.encode())
      ..id = now.microsecondsSinceEpoch.toRadixString(36)
      ..name = '${p.name} copy'
      ..createdAt = now.millisecondsSinceEpoch
      ..updatedAt = now.millisecondsSinceEpoch;
    await ProjectStore.save(c);
    _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Duplicated "${p.name}"')));
  }

  Future<void> _menu(Project p) async {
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
              leading: const Icon(LucideIcons300.pencil),
              title: const Text('Rename'),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: const Icon(LucideIcons300.copy),
              title: const Text('Duplicate'),
              onTap: () => Navigator.pop(context, 'dup'),
            ),
            ListTile(
              leading: const Icon(LucideIcons300.trash2, color: C.accent2),
              title: const Text('Delete', style: TextStyle(color: C.accent2)),
              onTap: () => Navigator.pop(context, 'del'),
            ),
          ],
        ),
      ),
    );
    if (act == 'del') {
      await ProjectStore.delete(p.id);
    } else if (act == 'dup') {
      await _duplicate(p);
    } else if (act == 'rename') {
      final ctl = TextEditingController(text: p.name);
      if (!mounted) return;
      final n = await showDialog<String>(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: C.surface2,
          title: const Text('Rename'),
          content: TextField(controller: ctl, autofocus: true),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, ctl.text.trim()),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (n != null && n.isNotEmpty) {
        p.name = n;
        await ProjectStore.save(p);
      }
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [C.accent, Color(0xFF7FDB8A)],
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            LucideIcons300.scissors,
                            color: Colors.black,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'Snip',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                    child: GestureDetector(
                      onTap: _newProject,
                      child: Container(
                        height: 132,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF1B2806), Color(0xFF0A0A0B)],
                          ),
                          border: Border.all(
                            color: C.accent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            const SizedBox(width: 22),
                            Container(
                              width: 58,
                              height: 58,
                              decoration: const BoxDecoration(
                                color: C.accent,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                LucideIcons300.plus,
                                color: Colors.black,
                                size: 34,
                              ),
                            ),
                            const SizedBox(width: 18),
                            const Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'New project',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  SizedBox(height: 4),
                                  Text(
                                    'Import clips, cut, add music & text, export in minutes',
                                    style: TextStyle(
                                      color: C.dim,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
                    child: Row(
                      children: [
                        const Text(
                          'Templates',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: _importTemplate,
                          child: const Text(
                            'Import',
                            style: TextStyle(
                              color: C.accent,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 176,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: _templates.length,
                      itemBuilder: (_, i) {
                        final t = _templates[i];
                        return GestureDetector(
                          onTap: () => _templateSheet(t),
                          child: Container(
                            width: 112,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: _TemplateThumb(t: t)),
                                const SizedBox(height: 6),
                                Text(
                                  t.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '${t.slots} clips · ${fmtTime(t.durationMs)}',
                                  style: const TextStyle(
                                    color: C.dim,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 22, 20, 10),
                    child: Text(
                      'Drafts',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (_drafts == null)
                  const SliverToBoxAdapter(child: SizedBox())
                else if (_drafts!.isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(top: 60),
                      child: Column(
                        children: [
                          Icon(
                            LucideIcons300.clapperboard,
                            size: 56,
                            color: C.surface3,
                          ),
                          SizedBox(height: 10),
                          Text('No drafts yet', style: TextStyle(color: C.dim)),
                        ],
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    sliver: SliverGrid.builder(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 14,
                            crossAxisSpacing: 14,
                            childAspectRatio: 0.72,
                          ),
                      itemCount: _drafts!.length,
                      itemBuilder: (_, i) => _DraftCard(
                        p: _drafts![i],
                        onTap: () => _open(_drafts![i]),
                        onMenu: () => _menu(_drafts![i]),
                        onDuplicate: () => _duplicate(_drafts![i]),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (_busy)
            Container(
              color: Colors.black54,
              child: const Center(
                child: CircularProgressIndicator(color: C.accent),
              ),
            ),
        ],
      ),
    );
  }
}

class _DraftCard extends StatelessWidget {
  const _DraftCard({
    required this.p,
    required this.onTap,
    required this.onMenu,
    required this.onDuplicate,
  });
  final Project p;
  final VoidCallback onTap;
  final VoidCallback onMenu;
  final VoidCallback onDuplicate;

  @override
  Widget build(BuildContext context) {
    final first = p.main.isEmpty ? null : p.main.first;
    final d = DateTime.fromMillisecondsSinceEpoch(p.updatedAt);
    return GestureDetector(
      onTap: onTap,
      onLongPress: onMenu,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(color: C.surface2),
                  if (first != null && first.kind == MediaKind.image)
                    Image.file(
                      File(first.path),
                      fit: BoxFit.cover,
                      cacheWidth: 400,
                    )
                  else if (first != null)
                    FutureBuilder(
                      future: Thumbs.frame(
                        first.path,
                        first.sourceStartMs,
                        height: 320,
                      ),
                      builder: (_, s) => s.data == null
                          ? const SizedBox()
                          : Image.memory(
                              s.data!,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                            ),
                    )
                  else
                    const Center(
                      child: Icon(
                        LucideIcons300.videoOff,
                        color: C.surface3,
                        size: 36,
                      ),
                    ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        fmtTime(p.durationMs),
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 2,
                    top: 2,
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Duplicate',
                          icon: const Icon(LucideIcons300.copy, size: 19),
                          onPressed: onDuplicate,
                        ),
                        IconButton(
                          tooltip: 'More',
                          icon: const Icon(LucideIcons300.ellipsis, size: 20),
                          onPressed: onMenu,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            p.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          Text(
            '${d.day}/${d.month}/${d.year}  ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}',
            style: const TextStyle(color: C.dim, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/// Mini storyboard of a template: coloured bar per slot, sized by duration.
class _TemplateThumb extends StatelessWidget {
  const _TemplateThumb({required this.t, this.size});
  final Template t;
  final double? size;
  @override
  Widget build(BuildContext context) {
    final g = t.graph;
    final total = g.durationMs == 0 ? 1 : g.durationMs;
    final box = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            filterById(g.main.first.filterId).swatch.withValues(alpha: 0.85),
            const Color(0xFF15151A),
          ],
        ),
      ),
      child: Stack(
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: g.preset.ratio,
              child: FractionallySizedBox(
                widthFactor: g.preset.ratio >= 1 ? 0.7 : 0.5,
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white70, width: 1.4),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          ),
          if (g.texts.isNotEmpty)
            Center(
              child: Text(
                g.texts.first.text,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: fontById(g.texts.first.fontId).family,
                  fontSize: 13,
                  color: Color(g.texts.first.color),
                  shadows: const [Shadow(blurRadius: 4)],
                ),
              ),
            ),
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            height: 5,
            child: Row(
              children: [
                for (final c in g.main)
                  Expanded(
                    flex: (c.durationMs * 100 / total).round().clamp(1, 1000),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return size == null ? box : SizedBox(width: size, height: size, child: box);
  }
}
