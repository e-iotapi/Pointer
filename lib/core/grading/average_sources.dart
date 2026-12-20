/// Which class average is in play, and why (docs/topics/02_data_sync_and_hive.md). At each
/// level separately — the course, each component, each part — a number the
/// student typed wins, then the published one, then the sum of the parts.
library;

import 'package:cgpa_calculator/core/grading/marks.dart';
import 'package:cgpa_calculator/core/grading/official_scheme.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/models/offering.dart';

/// "14", "13.90": as the Marks screen writes them.
String _m(double v) =>
    v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(2);

/// Where a displayed class average came from.
enum AverageSource {
  yours('Yours'),
  official('Official'),
  fromParts('From parts');

  const AverageSource(this.label);

  /// The text shown for the source.
  final String label;
}

/// A resolved average, where it came from, and the published figure it
/// stands in front of (for "the official 13.90 is not used").
typedef SourcedAverage =
    ({double value, AverageSource source, double? official});

/// Typed-or-official: [value] is what is stored, [official] what is
/// published, [granule] the override that would hold a typed one.
SourcedAverage? _stored(
  double? value,
  double? official,
  String? granule,
  Map<String, int> detached,
) {
  if (value == null) return null;
  final mine =
      official == null ||
      granule == null ||
      detached.containsKey(granule) ||
      value != official;
  return (
    value: value,
    source: mine ? AverageSource.yours : AverageSource.official,
    official: official,
  );
}

/// The course average worked out from the components of [evals]: each
/// component average over its parts' out-of (all parts for a typed one, those
/// with an average for a derived one), times its weight. `value` is in course
/// units, out of `weight`, the weight of the components that have an average.
/// Null when none does.
({double value, double weight})? derivedCourseAverage(List<Evaluative> evals) {
  var value = 0.0, weight = 0.0, n = 0;
  for (final e in evals) {
    final avg = componentAverage(e);
    if (avg == null) continue;
    final parts =
        avg.derived ? e.parts.where((p) => p.average != null) : e.parts;
    final scale = parts.fold(0.0, (s, p) => s + p.outOf);
    if (scale <= 0) continue;
    value += avg.value / scale * e.weight;
    weight += e.weight;
    n++;
  }
  return n == 0 ? null : (value: value, weight: weight);
}

/// Resolves the course average from the [stored] figure and the published
/// one in [off]; [detached] lists overrides the user has diverged on. With no
/// typed and no published one, [evals] gives a figure worked out from the
/// components ([derivedCourseAverage]). Stored and published figures are in
/// course units: [factor] (`MarksSummary.factor`) puts every figure (and the published one a typed figure stands in front of)
/// on the shown scale.
SourcedAverage? courseAverageOf(
  double? stored,
  Offering? off,
  Map<String, int> detached, [
  List<Evaluative> evals = const [],
  double factor = 1,
]) {
  final a = _stored(stored, off?.courseAverage, courseAverageGranule, detached);
  if (a != null) {
    return (
      value: a.value * factor,
      source: a.source,
      official: a.official == null ? null : a.official! * factor,
    );
  }
  if (off?.courseAverage != null) return null;
  final d = derivedCourseAverage(evals);
  return d == null
      ? null
      : (
        value: d.value * factor,
        source: AverageSource.fromParts,
        official: null,
      );
}

/// Resolves the average of component [e]: typed or official, else derived
/// from its parts.
SourcedAverage? componentAverageOf(
  Evaluative e,
  Offering? off,
  Map<String, int> detached,
) {
  final id = e.sourceId;
  final official = id == null ? null : off?.component(id)?.average;
  final typed = _stored(
    e.average,
    official,
    id == null ? null : componentAverageGranule(id),
    detached,
  );
  if (typed != null) return typed;
  final derived = componentAverage(e);
  if (derived == null) return null;
  return (
    value: derived.value,
    source: AverageSource.fromParts,
    official: official,
  );
}

/// Resolves the average of part [i] of component [e], typed or official.
SourcedAverage? partAverageOf(
  Evaluative e,
  int i,
  Offering? off,
  Map<String, int> detached,
) {
  final id = e.sourceId;
  final parts = id == null ? null : off?.component(id)?.parts;
  final official = parts != null && i < parts.length ? parts[i].average : null;
  return _stored(
    e.parts[i].average,
    official,
    id == null ? null : partAverageGranule(id, i),
    detached,
  );
}

/// The one line under an average: "Published by your CR", "You typed this;
/// the official 13.90 is not used", "Worked out from the 3 part averages".
String sourceLine(SourcedAverage a, {int parts = 0, String noun = 'part'}) =>
    switch (a.source) {
      AverageSource.official => 'Published by your CR',
      AverageSource.yours =>
        a.official == null
            ? 'You typed this'
            : 'You typed this; the official ${_m(a.official!)} is not used',
      AverageSource.fromParts =>
        'Worked out from the ${parts == 0 ? '' : '$parts '}$noun averages',
    };

/// The averages whose typed value differs from [before]'s on an official
/// component: each granule to detach, with a line for the warning.
Map<String, String> averageChanges(Evaluative before, Evaluative after) {
  final id = before.sourceId;
  if (id == null) return const {};
  String show(double? v) => v == null ? 'blank' : _m(v);
  return {
    if (before.average != after.average)
      componentAverageGranule(id):
          'Class average ${show(before.average)} → ${show(after.average)}',
    for (final (i, p) in before.parts.indexed)
      if (i < after.parts.length && p.average != after.parts[i].average)
        partAverageGranule(id, i):
            '${p.name.isEmpty ? 'Class' : p.name} average '
            '${show(p.average)} → ${show(after.parts[i].average)}',
  };
}
