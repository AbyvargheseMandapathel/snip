import 'dart:convert';

import 'project.dart';

/// A reusable JSON template: a project graph whose main-track clips are empty
/// "slots" (path == '') that carry duration, grade, speed, transition,
/// keyframes etc. Text layers, canvas and (optionally) audio come along.
class Template {
  final String id;
  final String name;
  final String blurb;
  final bool builtin;
  final Project graph;
  Template({
    required this.id,
    required this.name,
    this.blurb = '',
    this.builtin = false,
    required this.graph,
  });

  int get slots => graph.main.length;
  int get durationMs => graph.durationMs;

  Map<String, dynamic> toJson() => {
    'snipTemplate': 1,
    'id': id,
    'name': name,
    'blurb': blurb,
    'project': graph.toJson(),
  };

  factory Template.fromJson(Map<String, dynamic> j, {bool builtin = false}) =>
      Template(
        id: j['id'],
        name: j['name'],
        blurb: j['blurb'] ?? '',
        builtin: builtin,
        graph: Project.fromJson(Map<String, dynamic>.from(j['project'])),
      );

  String encode() => jsonEncode(toJson());

  /// Strip media from a finished project so it can be shared as a template.
  /// Audio is kept as empty slots too so music can be swapped.
  static Template fromProject(Project p, String name) {
    final g = Project.decode(p.encode());
    for (final c in g.main) {
      c.path = '';
      c.name = null;
      c.beats = [];
      c.sourceStartMs = 0;
      c.sourceTotalMs = c.sourceDurMs;
    }
    g.audio.clear();
    return Template(
      id: 'u${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      name: name,
      graph: g,
    );
  }
}
