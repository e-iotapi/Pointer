@Tags(['journey', 'fuzz'])
library;

// Seeded Month/Week/Day taps, All/Events/Evals filters, a course's exams
// hidden or shown again, and reloads on the Calendar. After every action the
// screen must match a model kept by the test: the view, and in Month the
// Mid Semester / Compre rows of Next up computed straight from the dated
// parts in Hive (upcoming, not hidden, not filtered out). The view and the
// hidden courses must survive a reload.
import 'dart:math';

import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/timetable/calendar_box.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'fuzz.dart';
import 'harness.dart';

enum Kind { view, filter, hide, show, reload }

typedef Act = ({Kind kind, int a});

const _views = ['Month', 'Week', 'Day'];
const _filters = ['All', 'Events', 'Evals'];
const _labels = ['Mid Semester', 'Compre'];

class _Model {
  var view = 'Month';
  var filter = 'All';
  final hidden = <String>{};
}

/// Every dated part as (course, label, date, hideable), read from Hive the
/// way Marks stores it, not through the Calendar's code. A part of an
/// official Mid Semester or Compre is what "Hide exams" hides.
List<(String, String, String, bool)> _parts() => [
  for (final e in allEvaluatives())
    for (final p in e.parts)
      if (p.date case final d? when d.length >= 10)
        (
          e.courseId,
          p.name.isEmpty || e.parts.length == 1 ? e.name : p.name,
          d.substring(0, 10),
          e.sourceId != null && _labels.contains(e.name),
        ),
];

/// Courses whose official Mid Semester / Compre can be hidden.
List<String> _hideable() =>
    {
        for (final (c, _, _, hideable) in _parts())
          if (hideable) c,
      }.toList()
      ..sort();

String _today() => DateTime.now().toIso8601String().substring(0, 10);

/// Whether Month's Next up must list a row named [label].
bool _listed(_Model m, String label) =>
    m.filter != 'Events' &&
    _parts().any(
      (p) =>
          p.$2 == label &&
          p.$3.compareTo(_today()) >= 0 &&
          !(p.$4 && m.hidden.contains(p.$1)),
    );

Act _gen(Random r, int i) => (
  kind: Kind.values[r.nextInt(Kind.values.length)],
  a: r.nextInt(1000),
);

String _show(Act x) => '${x.kind.name}(${x.a})';

Future<Set<String>> _storedHidden(JourneyHarness h) async =>
    (await h.io(() => openCalendarStore(1))).state.examsOff;

Future<void> _apply(JourneyHarness h, _Model m, Act x) async {
  switch (x.kind) {
    case Kind.view:
      final v = _views[x.a % 3];
      await h.tapText(v);
      m.view = v;
    case Kind.filter:
      if (m.view != 'Month') return;
      final f = _filters[x.a % 3];
      await h.tapText(f);
      m.filter = f;
    case Kind.hide || Kind.show:
      final courses = _hideable();
      final c = courses[x.a % courses.length];
      final shown = x.kind == Kind.show;
      await h.io(() async {
        final s = await openCalendarStore(1);
        await s.setExamsShown(c, shown);
      });
      shown ? m.hidden.remove(c) : m.hidden.add(c);
      // The Calendar reads the overrides when it opens: leave and come back.
      await h.go('/home');
      await h.go('/calendar');
      m.filter = 'All';
    case Kind.reload:
      await h.reload();
      m.filter = 'All';
      final stored = await _storedHidden(h);
      h.check('hidden exams survive the reload', () {
        expect(stored, m.hidden);
      });
  }
}

void _invariant(JourneyHarness h, _Model m) {
  h.check('Calendar matches the model (${m.view}, ${m.filter}, '
      'hidden ${m.hidden})', () {
    expect(h.location, '/calendar');
    expect(
      find.text('Week of'),
      m.view == 'Week' ? findsWidgets : findsNothing,
      reason: 'Week header',
    );
    expect(
      find.text('Next up'),
      m.view == 'Month' ? findsOneWidget : findsNothing,
      reason: 'Month list',
    );
    if (m.view != 'Month') return;
    for (final l in _labels) {
      expect(
        find.text(l),
        _listed(m, l) ? findsWidgets : findsNothing,
        reason: '$l in Next up',
      );
    }
  });
  h.check('the view is saved on the device', () {
    final saved = Hive.box(deviceBoxName).toMap().values.whereType<Map>();
    final view = saved.where((s) => s.containsKey('view')).firstOrNull;
    expect(view?['view'] ?? 'month', m.view.toLowerCase());
  });
}

void main() {
  journeyTest('fuzz: Calendar views, filters and hidden exams', (t) async {
    await runFuzz<Act>(
      flow: 'fuzz-calendar',
      seed: fuzzSeed(20261230),
      steps: fuzzSteps(16),
      gen: _gen,
      describe: _show,
      execute: (acts) async {
        final h = await JourneyHarness.boot(
          t,
          flow: 'fuzz-calendar',
          initialRoute: '/calendar',
        );
        final m = _Model();
        h.check('a course has official exams to hide', () {
          expect(_hideable(), isNotEmpty);
        });
        _invariant(h, m);
        for (final (i, x) in acts.indexed) {
          await h.step('#$i ${_show(x)}', () => _apply(h, m, x));
          _invariant(h, m);
        }
        h.check('no Firestore writes', () => expect(h.db.recorded, isEmpty));
      },
    );
  });
}
