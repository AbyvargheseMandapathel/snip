import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/project.dart';

/// Local draft storage. Writes are atomic (tmp file + rename) so a crash in the
/// middle of a save can never corrupt the last consistent project state.
class ProjectStore {
  static late Directory _root;
  static late Directory mediaDir;

  static Future<void> init() async {
    final docs = await getApplicationDocumentsDirectory();
    _root = Directory('${docs.path}/projects')..createSync(recursive: true);
    mediaDir = Directory('${docs.path}/media')..createSync(recursive: true);
  }

  static File _file(String id) => File('${_root.path}/$id.json');

  static Future<void> save(Project p) async {
    p.updatedAt = DateTime.now().millisecondsSinceEpoch;
    final tmp = File('${_root.path}/${p.id}.tmp');
    await tmp.writeAsString(p.encode(), flush: true);
    await tmp.rename(_file(p.id).path);
  }

  static Future<List<Project>> list() async {
    final out = <Project>[];
    for (final e in _root.listSync()) {
      if (e is File && e.path.endsWith('.json')) {
        try {
          out.add(Project.decode(await e.readAsString()));
        } catch (_) {
          // Skip unreadable draft rather than crashing the home screen.
        }
      }
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  static Future<void> delete(String id) async {
    final f = _file(id);
    if (f.existsSync()) f.deleteSync();
  }

  /// Copies a picked file into app storage so project media references can
  /// never dangle after the picker's cache is cleared.
  static Future<String> importFile(String src, String id) async {
    final ext = src.contains('.') ? src.substring(src.lastIndexOf('.')) : '';
    final dst = File('${mediaDir.path}/$id$ext');
    if (!dst.existsSync()) await File(src).copy(dst.path);
    return dst.path;
  }
}
