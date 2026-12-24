import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../calc/scores.dart';
import '../../calc/syntax.dart';
import '../../domain/domain.dart';

/// What the calculator hands to the record.
typedef SyntaxResult = ({double score, List<Map<String, Object?>> lesions, bool leftDominant, int diffuse});

/// Builds a SYNTAX score lesion by lesion. With a [record] it starts from that patient's lesions; it never writes to
/// the record itself.
class SyntaxModel extends ChangeNotifier {
  SyntaxModel({this.record}) {
    final raw = record?.data['syntax'];
    if (raw is List) _lesions = raw.whereType<Map>().map(Lesion.fromJson).toList();
    _left = record?.data['dominance'] == 'Left';
    _diffuse = (toNum(record?.data['syntax_diffuse']) ?? 0).toInt();
  }

  final CaseRecord? record;
  static const maxDiffuse = 25, maxBeyond = 6, _steps = 40;

  List<Lesion> _lesions = [];
  bool _left = false;
  int _diffuse = 0;
  int? _open;
  bool _choosing = false;
  final _undo = <({List<Map<String, Object?>> lesions, bool left, int diffuse, int? open})>[];

  bool get leftDominant => _left;
  int get diffuse => _diffuse;

  /// A new lesion without a segment is not one yet.
  List<Lesion> get lesions => [for (final l in _lesions) if (l.segs.isNotEmpty) l];
  double get total => syntaxTotal(_lesions, leftDominant: _left, diffuseSegments: _diffuse);

  /// "Intermediate, 23 to 32". Null while there is nothing to score.
  String? get category {
    if (lesions.isEmpty && _diffuse == 0) return null;
    final c = syntaxCategory({'syntax_score': total})!;
    return c.startsWith('Low') ? 'Low, up to 22' : (c.startsWith('High') ? 'High, 33 or more' : 'Intermediate, 23 to 32');
  }

  /// The lesion being worked on.
  Lesion? get open => _open == null ? null : _lesions[_open!];
  int get openNumber => (_open ?? 0) + 1;

  /// On a phone the segments have a page of their own.
  bool get choosing => _choosing;

  double scoreOf(Lesion l) => l.score(_left).total;

  /// Segments that this dominance doesn't have, so they add nothing to the score.
  List<String> notCounted(Lesion l) => [for (final id in l.segs) if ((segmentById[id]?.weight(_left) ?? 0) == 0) segmentById[id]?.name ?? id];

  bool get canUndo => _undo.isNotEmpty;

  /// Something here is not in the record yet.
  bool get changed => canUndo;

  SyntaxResult get result =>
      (score: total, lesions: [for (final l in lesions) l.toJson()], leftDominant: _left, diffuse: _diffuse);

  // ------------------------------------------------------------------ steps

  void _step(VoidCallback change) {
    _undo.add((lesions: [for (final l in _lesions) _copy(l).toJson()], left: _left, diffuse: _diffuse, open: _open));
    if (_undo.length > _steps) _undo.removeAt(0);
    change();
    notifyListeners();
  }

  static Lesion _copy(Lesion l) => Lesion.fromJson(l.toJson());

  void undo() {
    if (_undo.isEmpty) return;
    final s = _undo.removeLast();
    _lesions = s.lesions.map(Lesion.fromJson).toList();
    _left = s.left;
    _diffuse = s.diffuse;
    _open = s.open;
    notifyListeners();
  }

  void setLeftDominant(bool v) => v == _left ? null : _step(() => _left = v);
  void setDiffuse(int v) => _step(() => _diffuse = v.clamp(0, maxDiffuse));

  void newLesion() {
    _dropEmpty();
    _lesions.add(Lesion());
    _open = _lesions.length - 1;
    _choosing = true;
    notifyListeners();
  }

  /// [l] is one of [lesions].
  void openLesion(Lesion l) {
    _dropEmpty();
    _open = _lesions.indexOf(l);
    _choosing = false;
    notifyListeners();
  }

  void choose(bool on) {
    _choosing = on;
    notifyListeners();
  }

  void close() {
    _dropEmpty();
    _open = null;
    _choosing = false;
    notifyListeners();
  }

  void _dropEmpty() => _lesions.removeWhere((l) => l.segs.isEmpty);

  void toggleSegment(String id) => _edit((l) => l.segs.contains(id) ? l.segs.remove(id) : l.segs.add(id));

  /// Any other change to the open lesion.
  void edit(void Function(Lesion l) change) => _edit(change);

  void _edit(void Function(Lesion l) change) {
    if (open == null) return;
    final before = jsonEncode(open!.toJson());
    _step(() => change(open!));
    // Tapping what is already chosen is nothing to take back.
    if (jsonEncode(open!.toJson()) == before) {
      _undo.removeLast();
      notifyListeners();
    }
  }

  void removeOpen() {
    if (open == null) return;
    _step(() {
      _lesions.removeAt(_open!);
      _open = null;
      _choosing = false;
    });
  }

  void clear() => _step(() {
        _lesions = [];
        _diffuse = 0;
        _open = null;
        _choosing = false;
      });
}

/// 14 or 14.5.
String points(double v) => v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);
