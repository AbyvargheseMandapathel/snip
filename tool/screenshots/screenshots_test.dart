// Renders the README screenshots from the app's real widgets.
//
//   flutter test tool/screenshots --update-goldens
//
// Output: docs/images/*.png. Media is generated placeholder imagery, rendered
// headlessly (no device needed), so the UI is real but the "photos" are not.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:snip/models/project.dart';
import 'package:snip/screens/editor_screen.dart';
import 'package:snip/screens/export_screen.dart';
import 'package:snip/screens/home_screen.dart';
import 'package:snip/services/project_store.dart';
import 'package:snip/services/template_store.dart';
import 'package:snip/theme.dart';

class _FakePaths extends PathProviderPlatform {
  _FakePaths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
  @override
  Future<String?> getTemporaryPath() async => dir;
}

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(rootBundle.load('assets/fonts/$f'));
  }
  await l.load();
}

Future<void> _icons() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? 'C:/src/flutter';
  final f = File(
    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  final l = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  await l.load();
}

Future<void> _lucide() async {
  final dir =
      '${Platform.environment['LOCALAPPDATA'] ?? ''}/Pub/Cache/hosted/pub.dev/lucide_icons_flutter-4.0.5/assets/build_font';
  final f = File('$dir/LucideVariable-w300.ttf');
  final l = FontLoader('packages/lucide_icons_flutter/Lucide300')
    ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  await l.load();
}

Future<String> _photo(
  Directory d,
  String name,
  List<Color> sky,
  Color sun,
  Color hill,
) async {
  const w = 1080.0, h = 1920.0;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        const Offset(0, h),
        sky,
      ),
  );
  c.drawCircle(const Offset(760, 620), 150, Paint()..color = sun);
  final p1 = Path()
    ..moveTo(0, 1250)
    ..quadraticBezierTo(300, 900, 620, 1180)
    ..quadraticBezierTo(850, 1000, w, 1150)
    ..lineTo(w, h)
    ..lineTo(0, h)
    ..close();
  c.drawPath(p1, Paint()..color = hill);
  final p2 = Path()
    ..moveTo(0, 1500)
    ..quadraticBezierTo(400, 1260, w, 1520)
    ..lineTo(w, h)
    ..lineTo(0, h)
    ..close();
  c.drawPath(p2, Paint()..color = Color.lerp(hill, Colors.black, 0.35)!);
  final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
  final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!;
  final f = File('${d.path}/$name.png');
  await f.writeAsBytes(bytes.buffer.asUint8List());
  return f.path;
}

late List<String> photos;

TClip _clip(
  String id,
  String path,
  int ms, {
  String filter = 'none',
  String tr = 'none',
}) => TClip(
  id: id,
  path: path,
  kind: MediaKind.image,
  sourceTotalMs: ms,
  sourceStartMs: 0,
  sourceDurMs: ms,
  filterId: filter,
  transition: tr,
);

Project _project({String name = 'Summer trip'}) {
  final p = Project(
    id: 'p_${name.hashCode}',
    name: name,
    createdAt: 0,
    updatedAt: DateTime.now().millisecondsSinceEpoch,
  );
  p.main = [
    _clip('c1', photos[0], 3200, filter: 'warm'),
    _clip('c2', photos[1], 2600, filter: 'vivid', tr: 'fade'),
    _clip('c3', photos[2], 3800, filter: 'cinema', tr: 'slide_l'),
    _clip('c4', photos[3], 2400, filter: 'sunset', tr: 'zoom_in'),
  ];
  p.texts = [
    TextItem(
      id: 't1',
      text: 'SUMMER VIBES',
      startMs: 300,
      durMs: 2800,
      fontId: 'anton',
      color: 0xFFFFE600,
      size: 0.085,
      dy: -0.15,
      strokeWidth: 0.6,
      anim: 'pop',
    ),
    TextItem(
      id: 't2',
      text: 'golden hour',
      startMs: 3600,
      durMs: 2600,
      fontId: 'pacifico',
      size: 0.06,
      dy: 0.5,
    ),
  ];
  p.audio = [
    TClip(
      id: 'a1',
      path: '/music.mp3',
      kind: MediaKind.audio,
      sourceTotalMs: 20000,
      sourceStartMs: 0,
      sourceDurMs: 12000,
      startMs: 0,
      name: 'Chill beat',
      beats: [
        0,
        500,
        1000,
        1500,
        2000,
        2500,
        3000,
        3500,
        4000,
        4500,
        5000,
        5500,
        6000,
        6500,
        7000,
        7500,
        8000,
        8500,
        9000,
        9500,
        10000,
        10500,
        11000,
        11500,
      ],
      bpm: 120,
    ),
    TClip(
      id: 'a2',
      path: '/vo.m4a',
      kind: MediaKind.audio,
      sourceTotalMs: 4000,
      sourceStartMs: 0,
      sourceDurMs: 4000,
      startMs: 600,
      lane: 1,
      voice: true,
      name: 'Voiceover',
      speech: [0, 3600],
    ),
  ];
  p.duck.enabled = true;
  return p;
}

Future<void> _settle(WidgetTester t, {int ms = 700}) async {
  for (var i = 0; i < 3; i++) {
    await t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.pump(const Duration(milliseconds: 400));
}

/// The tool strip scrolls sideways; bring [label] into view then tap it.
Future<void> _tool(WidgetTester t, String label) async {
  await t.dragUntilVisible(
    find.text(label),
    find.byType(ListView).last,
    const Offset(-160, 0),
  );
  await t.tap(find.text(label));
  await t.pump(const Duration(milliseconds: 400));
}

Future<void> _shot(WidgetTester t, String name, {int ms = 700}) async {
  await _settle(t, ms: ms);
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../../docs/images/$name.png'),
  );
}

Widget _app(Widget home) => MaterialApp(
  theme: buildTheme(),
  debugShowCheckedModeBanner: false,
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _icons();
    await _lucide();
    await _font('Poppins', [
      'Poppins-Medium.ttf',
      'Poppins-SemiBold.ttf',
      'Poppins-Bold.ttf',
    ]);
    await _font('Bebas', ['BebasNeue-Regular.ttf']);
    await _font('Anton', ['Anton-Regular.ttf']);
    await _font('Pacifico', ['Pacifico-Regular.ttf']);
    await _font('Lobster', ['Lobster-Regular.ttf']);
    await _font('Caveat', ['Caveat.ttf']);
    await _font('Playfair', ['PlayfairDisplay.ttf']);
  });

  Future<void> boot(WidgetTester t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('snip_shots');
      PathProviderPlatform.instance = _FakePaths(dir.path);
      await ProjectStore.init();
      await TemplateStore.init();
      photos = [
        await _photo(
          dir,
          'a',
          [const Color(0xFFFF9A5A), const Color(0xFF3B1E54)],
          const Color(0xFFFFE9A8),
          const Color(0xFF2A1740),
        ),
        await _photo(
          dir,
          'b',
          [const Color(0xFF4FC3F7), const Color(0xFF0D2B52)],
          const Color(0xFFFFFFFF),
          const Color(0xFF0B3D4A),
        ),
        await _photo(
          dir,
          'c',
          [const Color(0xFFF7797D), const Color(0xFF3A1C71)],
          const Color(0xFFFFD6A5),
          const Color(0xFF1D2B53),
        ),
        await _photo(
          dir,
          'd',
          [const Color(0xFF7CFFCB), const Color(0xFF074F57)],
          const Color(0xFFFFF1C1),
          const Color(0xFF0A3B3B),
        ),
      ];
    });
  }

  Future<void> openEditor(WidgetTester t, {bool pickClip = false}) async {
    await boot(t);
    await t.pumpWidget(_app(EditorScreen(project: _project())));
    await _settle(t);
    // park the playhead on a frame that shows the title
    await t.drag(find.byType(SingleChildScrollView).last, const Offset(-70, 0));
    await _settle(t);
    if (pickClip) {
      await t.tap(find.byKey(const ValueKey('mc1')));
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('home', (t) async {
    await boot(t);
    await t.runAsync(() async {
      for (final (i, n) in [
        'Summer trip',
        'Cafe tour',
        'Product teaser',
        'Weekend vlog',
      ].indexed) {
        final p = _project(name: n)
          ..main = (_project().main..removeRange(i % 2 == 0 ? 3 : 2, 4));
        await ProjectStore.save(p);
      }
    });
    await t.pumpWidget(_app(const HomeScreen()));
    await _shot(t, 'home');
  });

  testWidgets('template sheet', (t) async {
    await boot(t);
    await t.pumpWidget(_app(const HomeScreen()));
    await _settle(t);
    await t.tap(find.text('Beat Flash').first);
    await t.pump(const Duration(milliseconds: 600));
    await _shot(t, 'templates');
  });

  testWidgets('editor', (t) async {
    await openEditor(t);
    await _shot(t, 'editor');
  });

  testWidgets('clip tools', (t) async {
    await openEditor(t, pickClip: true);
    await _shot(t, 'clip-tools');
  });

  testWidgets('filters', (t) async {
    await openEditor(t, pickClip: true);
    await _tool(t, 'Filters');
    await _shot(t, 'filters', ms: 1800);
  });

  testWidgets('keyframes', (t) async {
    await openEditor(t, pickClip: true);
    await _tool(t, 'Keyframes');
    await t.tap(find.text('Zoom in'));
    await _shot(t, 'keyframes');
  });

  testWidgets('text', (t) async {
    await openEditor(t);
    await _tool(t, 'Text');
    await t.tap(find.text('Font'));
    await _shot(t, 'text');
  });

  testWidgets('captions', (t) async {
    await openEditor(t);
    await _tool(t, 'Captions');
    await _shot(t, 'captions');
  });

  testWidgets('audio and ducking', (t) async {
    await openEditor(t);
    await _tool(t, 'Audio');
    await _shot(t, 'audio');
  });

  testWidgets('beats', (t) async {
    await openEditor(t);
    await _tool(t, 'Beats');
    await _shot(t, 'beats');
  });

  testWidgets('export', (t) async {
    await boot(t);
    await t.pumpWidget(_app(ExportScreen(project: _project())));
    await _shot(t, 'export');
  });
}
