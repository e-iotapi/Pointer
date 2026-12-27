import 'package:cgpa_calculator/core/admin/pending_counts.dart';
import 'package:flutter_test/flutter_test.dart';

/// A source whose saved and loaded counts are set per test; counts loads.
class _Src {
  _Src({this.saved, this.loaded, this.fails = false});
  int? saved;
  int? loaded;
  bool fails;
  int loads = 0;
  final campuses = <String>[];

  PendingSource get source => (
    peek: (c) => saved,
    load: (c) async {
      loads++;
      campuses.add(c);
      if (fails) throw StateError('offline');
      return loaded!;
    },
  );
}

void main() {
  test('total adds the known counts and skips nulls', () {
    expect(const ControlsPendingCounts().total, 0);
    expect(const ControlsPendingCounts().isEmpty, isTrue);
    const all = ControlsPendingCounts(
      missingStructures: 3,
      pendingVolunteers: 2,
      pendingContributors: 1,
      pendingLinks: 4,
    );
    expect(all.total, 10);
    const some = ControlsPendingCounts(pendingVolunteers: 2, pendingLinks: 5);
    expect(some.total, 7);
    expect(some.isEmpty, isFalse);
  });

  test('peek reads saved counts only and never loads', () {
    final v = _Src(saved: 2), l = _Src();
    final s = PendingCountsService(
      pendingVolunteers: v.source,
      pendingLinks: l.source,
    );
    final c = s.peek('goa')!;
    expect(c.pendingVolunteers, 2);
    expect(c.pendingLinks, isNull);
    expect(c.missingStructures, isNull);
    expect(c.total, 2);
    expect(v.loads + l.loads, 0);
  });

  test('peek is null when nothing is saved', () {
    expect(
      PendingCountsService(pendingLinks: _Src().source).peek('goa'),
      isNull,
    );
    expect(const PendingCountsService().peek('goa'), isNull);
  });

  test('load reads every source for the campus', () async {
    final m = _Src(loaded: 1), v = _Src(loaded: 2);
    final c = _Src(loaded: 3), l = _Src(loaded: 4);
    final got = await PendingCountsService(
      missingStructures: m.source,
      pendingVolunteers: v.source,
      pendingContributors: c.source,
      pendingLinks: l.source,
    ).load('hyderabad');
    expect(got.missingStructures, 1);
    expect(got.pendingVolunteers, 2);
    expect(got.pendingContributors, 3);
    expect(got.pendingLinks, 4);
    expect(got.total, 10);
    for (final s in [m, v, c, l]) {
      expect(s.campuses, ['hyderabad']);
    }
  });

  test('a failed load falls back to its saved count, else null', () async {
    final v = _Src(saved: 5, fails: true), l = _Src(fails: true);
    final c = _Src(loaded: 1);
    final got = await PendingCountsService(
      pendingVolunteers: v.source,
      pendingContributors: c.source,
      pendingLinks: l.source,
    ).load('goa');
    expect(got.pendingVolunteers, 5);
    expect(got.pendingLinks, isNull);
    expect(got.pendingContributors, 1);
    expect(got.missingStructures, isNull);
    expect(got.total, 6);
  });
}
