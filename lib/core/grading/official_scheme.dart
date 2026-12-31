/// The one place a course's published scheme meets the student's own
/// (docs/topics/02_data_sync_and_hive.md): `override ?? published ?? custom ?? empty`, per
/// granule. Pure; core/storage/offerings.dart writes the result.
///
/// Published values are copied into the student's evaluatives so every
/// screen reads one list, and copied again whenever the offering changes —
/// except where the student has made a value theirs (a detached granule).
library;

import 'dart:convert';

import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/storage/marks.dart' show isSeed;

/// Granules (§5). Each can be made the student's on its own.
String componentGranule(String id) => 'components.$id';

/// The granule of the course average.
const courseAverageGranule = 'average.course';

/// The student's own "Shown out of", kept against the official scale
/// (`Offering.outOf`) the way [courseAverageGranule] keeps their average.
const outOfGranule = 'outof.course';
/// The granule of component [id]'s average.
String componentAverageGranule(String id) => 'average.component.$id';

/// The granule of the average of part [i] of component [id].
String partAverageGranule(String id, int i) => 'average.part.$id.$i';

/// Every granule that belongs to component [id].
bool ofComponent(String granule, String id) =>
    granule == componentGranule(id) ||
    granule == componentAverageGranule(id) ||
    granule.startsWith('average.part.$id.');

bool _hasMarks(Evaluative e) => e.parts.any((p) => p.marks != null);

/// "Mid Semester", "Midsem" and "mid-sem exam" are one name (also the exam
/// facts in exam_facts.dart).
String nameKey(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]'), '')
    .replaceAll('semester', 'sem')
    .replaceAll('comprehensive', 'compre')
    .replaceAll(RegExp(r'(examination|exam)$'), '');

/// `mid` or `compre` when [name] is exactly the midsem or the compre, else
/// null: the key of the exam-date marker (exam_facts.dart).
String? examKeyOf(String name) => switch (nameKey(name)) {
  'midsem' || 'midterm' => 'mid',
  'compre' => 'compre',
  _ => null,
};

/// What applying an offering changes. Keys are marksBox keys.
class SchemeUpdate {
  SchemeUpdate({
    required this.save,
    required this.add,
    required this.delete,
    required this.config,
    required this.detach,
    this.forget = const {},
  });

  /// Existing evaluatives, changed.
  final Map<String, Evaluative> save;

  /// Published components the student did not have yet.
  final List<Evaluative> add;
  /// Keys of evaluatives no longer in the published scheme.
  final List<String> delete;

  /// The course config after the offering; null when unchanged.
  final CourseConfig? config;

  /// Granules made the student's on first sight, because their own values
  /// already differed from the published ones. `basedOn` 0, so the
  /// difference is shown until they choose.
  final Map<String, int> detach;

  /// Granules dropped before [detach] is added: the averages a student set on
  /// parts that are gone, or that [detach] adds back at the part's new place.
  final Set<String> forget;

  /// Whether applying the offering changes nothing.
  bool get isEmpty =>
      save.isEmpty &&
      add.isEmpty &&
      delete.isEmpty &&
      config == null &&
      detach.isEmpty &&
      forget.isEmpty;
}

String _json(Object o) =>
    jsonEncode(o is Evaluative ? o.toJson() : (o as CourseConfig).toJson());

/// Applies [off] to [courseId]'s evaluatives [mine] and [config], leaving
/// alone every granule in [detached]. [seen] is false the first time this
/// course meets a published offering. [applied] is the exam-date marker
/// (exam_facts.dart): a part dated with it was filled from the timetable, so
/// it does not make an own Midsem or Compre differ from the published one.
SchemeUpdate applyOffering({
  required String courseId,
  required List<(String, Evaluative)> mine,
  required CourseConfig? config,
  required Offering off,
  required Map<String, int> detached,
  required bool seen,
  Map<String, String> applied = const {},
}) {
  final save = <String, Evaluative>{};
  final add = <Evaluative>[];
  final delete = <String>[];
  final detach = <String, int>{};
  final forget = <String>{};
  bool isDetached(String g) =>
      detach.containsKey(g) || detached.containsKey(g) && !forget.contains(g);

  final published = {for (final c in off.components) c.id};
  final claimed = <String>{};

  if (off.hasScheme) {
    for (final (k, e) in mine) {
      if (isSeed(e)) delete.add(k);
    }
  }

  for (final c in off.components) {
    var match = mine.where((m) => m.$2.sourceId == c.id).firstOrNull;
    var adopted = false;
    if (match == null) {
      // The student's own component under the same name: link it once.
      match =
          mine
              .where(
                (m) =>
                    m.$2.sourceId == null &&
                    !delete.contains(m.$1) &&
                    !claimed.contains(m.$1) &&
                    nameKey(m.$2.name) == nameKey(c.name),
              )
              .firstOrNull;
      adopted = match != null;
    }
    // A published component that came back under a new id (an upload that
    // spells its name another way) is still the one the student has marks in.
    match ??=
        mine
            .where(
              (m) =>
                  m.$2.sourceId != null &&
                  !published.contains(m.$2.sourceId) &&
                  !claimed.contains(m.$1) &&
                  !detached.keys.any((g) => ofComponent(g, m.$2.sourceId!)) &&
                  nameKey(m.$2.name) == nameKey(c.name),
            )
            .firstOrNull;
    if (match == null) {
      // Removed by the student after making it theirs: stays removed.
      if (!isDetached(componentGranule(c.id))) {
        add.add(_fromPublished(courseId, c));
      }
      continue;
    }
    final (key, e) = match;
    claimed.add(key);
    final before = _json(e);
    final next = Evaluative.fromJson(e.toJson());
    next.sourceId = c.id;
    if (adopted) {
      if (!_sameStructure(e, c, applied[examKeyOf(e.name)])) detach[componentGranule(c.id)] = 0;
      if (e.average != null && c.average != null && e.average != c.average) {
        detach[componentAverageGranule(c.id)] = 0;
      }
    }
    if (!isDetached(componentGranule(c.id))) {
      final from = _partsFrom(e, c);
      _copyStructure(next, c, from);
      // An average they set on a part goes where the part went, or away.
      for (final (j, _) in e.parts.indexed) {
        final g = partAverageGranule(c.id, j);
        final to = from.indexOf(j);
        if (to == j || !detached.containsKey(g)) continue;
        forget.add(g);
        if (to >= 0) detach[partAverageGranule(c.id, to)] = detached[g]!;
      }
    }
    if (c.average != null && !isDetached(componentAverageGranule(c.id))) {
      next.average = c.average;
    }
    for (final (i, p) in c.parts.indexed) {
      if (i >= next.parts.length || p.average == null) continue;
      if (!isDetached(partAverageGranule(c.id, i))) {
        next.parts[i].average = p.average;
      }
    }
    if (_json(next) != before) save[key] = next;
  }

  // A component that left the official scheme goes, marks and all (owner,
  // 2026-12-31: a class representative removes it on purpose, and a notice
  // says so), unless the student made it theirs. An offering without a scheme
  // replaces nothing, so marks stay then.
  for (final (k, e) in mine) {
    final id = e.sourceId;
    if (id == null || published.contains(id) || claimed.contains(k)) continue;
    if (!off.hasScheme && _hasMarks(e)) continue;
    if (!detached.keys.any((g) => ofComponent(g, id))) delete.add(k);
  }

  final was = config ?? CourseConfig(courseId: courseId);
  final cfg = CourseConfig.fromJson(was.toJson());
  if (off.hasScheme) {
    cfg
      ..weighted = off.weighted
      ..courseTotal = off.weighted ? 100 : off.totalMarks;
  }
  final avg = off.courseAverage;
  if (avg != null) {
    if (!seen && was.classAverage != null && was.classAverage != avg) {
      detach[courseAverageGranule] = 0;
    } else if (!isDetached(courseAverageGranule)) {
      cfg.classAverage = avg;
    }
  }
  final scale = off.outOf;
  if (scale != null && off.hasScheme) {
    if (!seen &&
        config != null &&
        was.displayOutOf != 100 &&
        was.displayOutOf != scale) {
      detach[outOfGranule] = 0;
    } else if (!isDetached(outOfGranule)) {
      cfg.displayOutOf = scale;
    }
  }
  final changed =
      config == null ? off.hasScheme || avg != null || scale != null : false;
  return SchemeUpdate(
    save: save,
    add: add,
    delete: delete,
    config: changed || _json(cfg) != _json(was) ? cfg : null,
    detach: detach,
    forget: forget,
  );
}

/// For each part of [c], the index of the part of [e] it carries on, or -1 for
/// a new one. Parts are the same by name ([nameKey]; the first "Lab" is the
/// first "Lab"). One that was renamed is found by its place: the part there
/// when the count is the same and nothing else claims it, or every part when
/// no name matches at all.
List<int> _partsFrom(Evaluative e, OfferedComponent c) {
  final free = {for (final (j, p) in e.parts.indexed) j: nameKey(p.name)};
  final from = <int>[];
  for (final p in c.parts) {
    final key = nameKey(p.name);
    final j = free.keys.where((j) => free[j] == key).firstOrNull ?? -1;
    free.remove(j);
    from.add(j);
  }
  final noneMatch = from.every((j) => j < 0);
  if (noneMatch || c.parts.length == e.parts.length) {
    for (final (i, j) in from.indexed) {
      if (j < 0 && free.remove(i) != null) from[i] = i;
    }
  }
  return from;
}

Evaluative _fromPublished(String courseId, OfferedComponent c) => Evaluative(
  courseId: courseId,
  name: c.name,
  weight: c.weight,
  countBest: c.countBest,
  average: c.average,
  sourceId: c.id,
  parts: [
    for (final p in c.parts)
      EvalPart(name: p.name, outOf: p.outOf, date: p.date, average: p.average),
  ],
);

bool _sameStructure(Evaluative e, OfferedComponent c, String? filled) =>
    e.weight == c.weight &&
    e.countBest == c.countBest &&
    e.parts.length == c.parts.length &&
    [
      for (final (i, p) in c.parts.indexed)
        e.parts[i].outOf == p.outOf &&
            (e.parts[i].date == null ||
                e.parts[i].date == p.date ||
                e.parts[i].date == filled),
    ].every((same) => same);

/// Name, weight, rule and each part's name, out of and date from [c]. Marks and
/// averages stay with their part ([from], see [_partsFrom]); a part that was
/// removed takes its marks along.
void _copyStructure(Evaluative e, OfferedComponent c, List<int> from) {
  e
    ..name = c.name
    ..weight = c.weight
    ..countBest = c.countBest;
  final old = e.parts;
  e.parts = [
    for (final (i, p) in c.parts.indexed)
      EvalPart(
        name: p.name,
        marks: from[i] < 0 ? null : old[from[i]].marks,
        outOf: p.outOf,
        date: p.date,
        average: from[i] < 0 ? null : old[from[i]].average,
      ),
  ];
}

/// The granules of a course that detached from an older official version
/// than [off]: the "official changed" notice (§16.3 fix 9).
List<String> staleGranules(Map<String, int> detached, Offering off) => [
  for (final e in detached.entries)
    if (e.value < off.updatedAt) e.key,
];

/// What an edit of a published component touches, in words, or null when it
/// touches nothing published. [before] is the stored component, [after] the
/// edit.
String? structuralChange(Evaluative before, Evaluative after, bool weighted) {
  String n(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  final unit = weighted ? '%' : ' marks';
  if (before.weight != after.weight) {
    return 'Weight ${n(before.weight)}$unit → ${n(after.weight)}$unit';
  }
  if (before.name != after.name) return 'Name ${before.name} → ${after.name}';
  if (before.countBest != after.countBest) return 'Which parts count';
  if (before.parts.length != after.parts.length) return 'Its parts';
  for (final (i, p) in before.parts.indexed) {
    final q = after.parts[i];
    if (p.outOf != q.outOf) return 'Out of ${n(p.outOf)} → ${n(q.outOf)}';
    if (p.date != q.date) return 'The date';
    if (p.name != q.name) return 'Its parts';
  }
  return null;
}
