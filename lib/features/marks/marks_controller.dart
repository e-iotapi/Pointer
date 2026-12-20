import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/core/grading/marks.dart';
import 'package:cgpa_calculator/core/grading/official_scheme.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/storage/offerings.dart';
import 'package:cgpa_calculator/core/storage/overrides.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/shared/format.dart';
import 'package:flutter/foundation.dart';

/// What the student made theirs on one course, and what changed since.
class MarksDivergence {
  const MarksDivergence(this.yours, this.changed);

  /// Name to the test that picks that name's granules.
  final Map<String, bool Function(String)> yours;
  final List<String> changed;
}

/// One course's marks page state and decisions: what diverged from the
/// official scheme, the tags, the course average rule, and the writes the
/// buttons make. The page keeps layout, dialogs and navigation.
class MarksController extends ChangeNotifier {
  MarksController(this.course);

  final Course course;
  String get id => course.id;

  /// Refreshes the course's offering, then rebuilds.
  Future<void> init() async {
    await refreshOfferingFor(course);
    notifyListeners();
  }

  /// What the student made theirs, by name, and what changed since.
  MarksDivergence divergence(
    Offering? off,
    List<(String, Evaluative)> evals,
    Map<String, int> detached,
  ) {
    final yours = <String, bool Function(String)>{};
    final changed = <String>[];
    if (off != null) {
      final stale = staleGranules(detached, off).toSet();
      for (final (_, e) in evals) {
        final cid = e.sourceId;
        if (cid == null) continue;
        final gs = detached.keys.where((g) => ofComponent(g, cid));
        if (gs.isEmpty) continue;
        yours[e.name] = (g) => ofComponent(g, cid);
        if (gs.any(stale.contains)) changed.add(e.name);
      }
      if (detached.containsKey(outOfGranule)) {
        yours['scale'] = (g) => g == outOfGranule;
        if (stale.contains(outOfGranule)) changed.add('scale');
      }
      if (detached.containsKey(courseAverageGranule)) {
        yours['course average'] = (g) => g == courseAverageGranule;
        if (stale.contains(courseAverageGranule)) {
          changed.add('course average');
        }
      }
    }
    return MarksDivergence(yours, changed);
  }

  /// "NOT OFFICIAL", "YOURS" or none, for one evaluative.
  String? tag(Offering? off, Map<String, int> detached, Evaluative e) {
    final cid = e.sourceId;
    if (off == null || cid == null) return null;
    if (off.component(cid) == null) return 'NOT OFFICIAL';
    return detached.keys.any((g) => ofComponent(g, cid)) ? 'YOURS' : null;
  }

  /// "The official Mid Semester is now 35%. Yours stays at 30% until you
  /// choose."
  String changedBody(
    Offering off,
    List<(String, Evaluative)> evals,
    List<String> changed,
  ) {
    final lines = <String>[];
    for (final name in changed) {
      final e = evals.map((x) => x.$2).where((x) => x.name == name).firstOrNull;
      final o = e?.sourceId == null ? null : off.component(e!.sourceId!);
      if (e != null && o != null && o.weight != e.weight) {
        final unit = off.weighted ? '%' : ' marks';
        lines.add(
          'The official $name is now ${marks2(o.weight)}$unit. Yours stays '
          'at ${marks2(e.weight)}$unit until you choose.',
        );
      } else {
        lines.add(
          'The official $name changed. Yours stays as it is until you '
          'choose.',
        );
      }
    }
    return lines.join(' ');
  }

  /// The official version of [e] when it is still the student's to follow.
  Offering? officialFor(
    Offering? off,
    Map<String, int> detached,
    Evaluative e,
  ) =>
      off != null &&
              off.component(e.sourceId ?? '') != null &&
              !detached.containsKey(componentGranule(e.sourceId!))
          ? off
          : null;

  /// Asks (through [ask]) before [granule] of [off] becomes the student's;
  /// true when it may change (it is not official, already theirs, or they
  /// said so).
  Future<bool> mayChange(
    Offering? off,
    String granule,
    String name,
    String change,
    Future<bool> Function(String name, String change) ask,
  ) async {
    if (off == null || detachedFor(id).containsKey(granule)) return true;
    final mine = await ask(name, change);
    if (mine) await detach(id, {granule: off.updatedAt});
    return mine;
  }

  Future<void> useOfficial(Offering off, bool Function(String) which) async {
    await reattach(id, which);
    await applyOfficial(id, off);
    notifyListeners();
  }

  Future<void> keepMineAll(Offering off) async {
    await keepMine(id, off.updatedAt);
    notifyListeners();
  }

  Future<void> duplicate(Evaluative e) async {
    await saveEvaluative(duplicateEvaluative(e));
    notifyListeners();
  }

  /// The student's own course average. Cleared, the official one comes
  /// back (§8).
  Future<void> setCourseAverage(
    Offering? off,
    double? v,
    Future<bool> Function(String name, String change) ask,
  ) async {
    final official = off?.courseAverage;
    final config = configFor(id) ?? CourseConfig(courseId: id);
    if (v == null && official != null) {
      await reattach(id, (g) => g == courseAverageGranule);
      config.classAverage = official;
    } else {
      if (official != null &&
          v != official &&
          !await mayChange(
            off,
            courseAverageGranule,
            'the course average',
            'Course average ${marks2(official)} → '
                '${v == null ? 'blank' : marks2(v)}',
            ask,
          )) {
        return;
      }
      config.classAverage = v;
    }
    await saveConfig(config);
    notifyListeners();
  }

  /// The versus bar's two positions, each 0 to 1, or null with nothing graded.
  static (double you, double avg)? versus(
    double you,
    double classAverage,
    double outOf,
  ) {
    if (outOf <= 0) return null;
    return (
      (you / outOf).clamp(0.0, 1.0),
      (classAverage / outOf).clamp(0.0, 1.0),
    );
  }
}
