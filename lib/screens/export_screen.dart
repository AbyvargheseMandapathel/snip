import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import '../models/project.dart';
import '../services/export_service.dart';
import '../theme.dart';

import 'package:lucide_icons_flutter/lucide_icons_300.dart';

class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key, required this.project});
  final Project project;
  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

enum _Phase { settings, working, done, failed }

class _ExportScreenState extends State<ExportScreen> {
  final opts = ExportOptions();
  _Phase phase = _Phase.settings;
  double progress = 0;
  String? path, error;
  StreamSubscription<ExportEvent>? _sub;

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    await Permission.notification.request();
    _sub?.cancel();
    _sub = ExportService.events.listen((e) {
      if (!mounted) return;
      setState(() {
        if (e.type == 'progress') progress = e.progress;
        if (e.type == 'done') {
          phase = _Phase.done;
          path = e.path;
        }
        if (e.type == 'error') {
          phase = _Phase.failed;
          error = e.message;
        }
      });
    });
    setState(() {
      phase = _Phase.working;
      progress = 0;
    });
    try {
      await ExportService.start(widget.project, opts);
    } catch (e) {
      setState(() {
        phase = _Phase.failed;
        error = '$e';
      });
    }
  }

  String _mb(int b) => '${(b / 1048576).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    final (w, h) = ExportService.canvasSize(p, opts.height);
    return PopScope(
      canPop: phase != _Phase.working,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: const Text(
            'Export',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          automaticallyImplyLeading: phase != _Phase.working,
        ),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: switch (phase) {
            _Phase.settings => _settings(p, w, h),
            _Phase.working => _working(),
            _Phase.done => _done(),
            _Phase.failed => _failed(),
          },
        ),
      ),
    );
  }

  Widget _chips<T>(
    String title,
    List<T> values,
    T cur,
    String Function(T) label,
    void Function(T) set,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 10),
          child: Text(
            title,
            style: const TextStyle(color: C.dim, fontSize: 13),
          ),
        ),
        Row(
          children: [
            for (final v in values)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: GestureDetector(
                  onTap: () => setState(() => set(v)),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: v == cur ? C.accent : C.surface2,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      label(v),
                      style: TextStyle(
                        color: v == cur ? Colors.black : Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _settings(Project p, int w, int h) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _chips<int>(
          'Resolution',
          [720, 1080],
          opts.height,
          (v) => '${v}p',
          (v) => opts.height = v,
        ),
        _chips<int>(
          'Frame rate',
          [24, 30, 60],
          opts.fps,
          (v) => '$v fps',
          (v) => opts.fps = v,
        ),
        _chips<bool>(
          'Codec',
          [false, true],
          opts.hevc,
          (v) => v ? 'HEVC' : 'H.264',
          (v) => opts.hevc = v,
        ),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: C.surface2,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              _row('Canvas', '$w × $h  (${p.aspect})'),
              _row('Duration', fmtTime(p.durationMs, frac: true)),
              _row(
                'Estimated size',
                '~${_mb(ExportService.estimateBytes(p, opts))}',
              ),
            ],
          ),
        ),
        const Spacer(),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: C.accent,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: p.main.isEmpty ? null : _start,
            child: const Text(
              'Export to gallery',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _row(String a, String b) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(a, style: const TextStyle(color: C.dim)),
        Text(b, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );

  Widget _working() => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      SizedBox(
        width: 150,
        height: 150,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: progress <= 0 ? null : progress,
                strokeWidth: 8,
                color: C.accent,
                backgroundColor: C.surface3,
              ),
            ),
            Text(
              '${(progress * 100).round()}%',
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
      const SizedBox(height: 30),
      const Text(
        'Exporting…',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 6),
      const Text(
        'Runs in the background — you can switch apps.',
        style: TextStyle(color: C.dim, fontSize: 12.5),
      ),
      const SizedBox(height: 26),
      TextButton(
        onPressed: () async {
          await ExportService.cancel();
          if (mounted) setState(() => phase = _Phase.settings);
        },
        child: const Text('Cancel', style: TextStyle(color: C.accent2)),
      ),
    ],
  );

  Widget _done() => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      const Icon(LucideIcons300.circleCheck, color: C.accent, size: 84),
      const SizedBox(height: 18),
      const Text(
        'Saved to gallery',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      const Text('Movies/Snip', style: TextStyle(color: C.dim)),
      const SizedBox(height: 34),
      SizedBox(
        width: double.infinity,
        height: 52,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: C.accent,
            foregroundColor: Colors.black,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          icon: const Icon(LucideIcons300.share),
          label: const Text(
            'Share',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          onPressed: path == null
              ? null
              : () => SharePlus.instance.share(
                  ShareParams(files: [XFile(path!, mimeType: 'video/mp4')]),
                ),
        ),
      ),
      const SizedBox(height: 10),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Back to editor'),
      ),
    ],
  );

  Widget _failed() => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      const Icon(LucideIcons300.circleAlert, color: C.accent2, size: 72),
      const SizedBox(height: 16),
      const Text(
        'Export failed',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      Text(
        error ?? 'Unknown error',
        textAlign: TextAlign.center,
        style: const TextStyle(color: C.dim, fontSize: 12.5),
      ),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: () => setState(() => phase = _Phase.settings),
        child: const Text('Try again'),
      ),
    ],
  );
}
