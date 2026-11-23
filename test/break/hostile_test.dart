// Break test 4: damaged, missing, old-format and extreme data must not crash the app or lose the
// person's data. Every test names the finding it hunts (BRK-n in bugs/bug_tracker.md).
//   flutter test test/break/hostile_test.dart            (known findings skipped)
//   flutter test test/break/hostile_test.dart --dart-define=BREAK_STRICT=true   (all of them)
import 'dart:convert';
import 'dart:io';

import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/storage/course_link.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const strict = bool.fromEnvironment('BREAK_STRICT');
Object? known(String id) => strict ? false : 'known finding $id (run with BREAK_STRICT=true)';

Course course(String id, {String sem = '1 - 1', int g = 8, double credits = 3, String title = 'T'}) => Course(
  title: title, sem: sem, id: id, grade1: g, grade2: g, discipline: 'A7', credits: credits, elective: 'CDC',
);

void main() {
  late Directory dir;
  late FakeFirebaseFirestore db;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hive_break');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    registerMarksAdapters();
    await Sync.openBoxes();
    Sync.db = db = FakeFirebaseFirestore();
  });
  tearDown(() async {
    await Sync.stop();
    Sync.db = null;
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Box<Course> courses() => Hive.box<Course>('coursesBox');

  /// Signs in, saves [n] courses, pushes, then replaces the server copy by [mutate]'s result at rev+1.
  Future<void> serverReplaces(int n, String Function(Map<String, dynamic> data) mutate) async {
    await Sync.init('u1');
    for (var i = 0; i < n; i++) {
      await courses().put('c$i', course('CS F${100 + i}'));
    }
    await Sync.push();
    final d = (await db.doc('users/u1').get()).data()!;
    await db.doc('users/u1').set({
      ...d,
      'rev': (d['rev'] as int) + 1,
      'data': mutate(jsonDecode(d['data'] as String) as Map<String, dynamic>),
    });
  }

  String withRows(Map<String, dynamic> data, List<dynamic> rows) => jsonEncode({...data, 'coursesBox': rows});

  group('a damaged server copy must not erase the local one', () {
    for (final (label, rows) in <(String, List<dynamic>)>[
      ('a row missing its discipline', [['c0', {'id': 'CS F100', 'grade1': 8, 'grade2': 8, 'sem': '1 - 1'}]]),
      ('a row that is not a map', [['c0', 'garbage']]),
      ('a row with a null id', [['c0', {'id': null, 'grade1': 8, 'grade2': 8, 'discipline': 'A7', 'sem': '1 - 1'}]]),
      ('a row with a text grade', [['c0', {'id': 'CS F100', 'grade1': 'A', 'grade2': 8, 'discipline': 'A7', 'sem': '1 - 1'}]]),
      ('a "more" key that is not a number', [['c0', {'id': 'CS F100', 'grade1': 8, 'grade2': 8, 'discipline': 'A7', 'sem': '1 - 1', 'more': {'x': 1}}]]),
      ('one good row then one bad', [
        ['c0', {'id': 'CS F100', 'grade1': 8, 'grade2': 8, 'discipline': 'A7', 'sem': '1 - 1'}],
        ['c1', {'id': 'CS F101'}],
      ]),
    ]) {
      test('pull: $label', () async {
        await serverReplaces(3, (d) => withRows(d, rows));
        await Sync.pull(full: true);
        expect(courses().length, 3, reason: 'Sync.apply clears coursesBox before decoding the rows (BRK-004)');
      }, skip: known('BRK-004'));
    }

    test('after a failed apply the next push must not wipe the server copy', () async {
      await serverReplaces(3, (d) => withRows(d, [['c0', 'garbage']]));
      await Sync.pull(full: true);
      await Sync.push();
      final data = jsonDecode((await db.doc('users/u1').get()).data()!['data'] as String) as Map;
      expect((data['coursesBox'] as List), isNotEmpty, reason: 'the empty local boxes were pushed over the server copy (BRK-004)');
    }, skip: known('BRK-004'));

    for (final (label, doc) in <(String, Map<String, dynamic>)>[
      ('data is null', {'rev': 9, 'uid': 'u1', 'data': null}),
      ('data is not JSON', {'rev': 9, 'uid': 'u1', 'data': '{{{'}),
      ('data is a JSON list', {'rev': 9, 'uid': 'u1', 'data': '[1,2]'}),
      ('data has no known box', {'rev': 9, 'uid': 'u1', 'data': '{}'}),
      ('rev is text', {'rev': 'nine', 'uid': 'u1', 'data': '{}'}),
      ('rev is missing', {'uid': 'u1', 'data': '{}'}),
    ]) {
      test('pull: $label keeps the local data', () async {
        await Sync.init('u1');
        await courses().put('c0', course('CS F100'));
        await Sync.push();
        await db.doc('users/u1').set(doc);
        await Sync.pull(full: true);
        expect(courses().length, 1);
      });
    }
  });

  group('extreme data', () {
    test('5000 courses round-trip through a push and a pull', () async {
      await Sync.init('u1');
      for (var i = 0; i < 5000; i++) {
        await courses().put('k$i', course('CS F${i % 900}', sem: '${1 + i % 4} - ${1 + i % 2}'));
      }
      await Sync.push();
      final raw = (await db.doc('users/u1').get()).data()!['data'] as String;
      // Firestore documents are capped at 1 MiB: a power user must not be silently unsynced.
      expect(utf8.encode(raw).length, lessThan(1000000), reason: '5000 courses exceed the 1 MiB document cap (BRK-005)');
    }, skip: known('BRK-005'));

    test('Unicode, emoji, dotted and huge titles survive a round trip', () async {
      await Sync.init('u1');
      final titles = ['प्रोग्रामिंग 🎓', 'a.b.c@x.y', '\u0000nul', 'x' * 100000, 'Ünï cödé ‮rtl', ''];
      for (var i = 0; i < titles.length; i++) {
        await courses().put('t$i', course('ZZ F$i', title: titles[i]));
      }
      await Sync.push();
      final snap = Sync.snapshot();
      await courses().clear();
      await Sync.apply(snap);
      expect([for (var i = 0; i < titles.length; i++) courses().get('t$i')?.title], titles);
    });
  });

  group('the one GPA function with odd input', () {
    for (final g in [-99, -4, 0, 1, 11, 10000, 1 << 40]) {
      test('grade code $g', () {
        final t = tally([course('A', g: g)], Profile.actual);
        expect(t.gpa.isNaN || t.gpa.isInfinite, isFalse);
        expect(t.fixed, isNotEmpty);
      });
    }
    for (final cr in [0.0, -3.0, double.nan, double.infinity, 1e300]) {
      test('credits $cr', () {
        final t = tally([course('A', credits: cr), course('B')], Profile.actual);
        expect(t.gpa.isNaN || t.gpa.isInfinite, isFalse, reason: 'a damaged credit value poisons the CGPA (BRK-006)');
      }, skip: cr == 0.0 || cr == 1e300 ? false : known('BRK-006'));
    }
    for (final d in ['', 'A', 'A7', 'B3A7', 'B3A7XX', 'ü', '🎓🎓🎓🎓']) {
      test('discipline "$d"', () {
        expect(() => inDiscipline(course('A'), d), returnsNormally,
            reason: 'discipline.substring(2, 4) throws on a short string (BRK-007)');
      }, skip: d.length >= 4 ? false : known('BRK-007'));
    }
  });

  group('old formats still read', () {
    for (final (label, m) in <(String, Map<String, dynamic>)>[
      ('linked, no title', {'id': 'CS F211', 'linked': true, 'grade1': 8, 'grade2': 8, 'discipline': 'A7', 'sem': '1 - 1'}),
      ('no elective', {'id': 'XX F1', 'title': 'x', 'credits': 3, 'grade1': 8, 'grade2': 8, 'discipline': 'A7', 'sem': '1 - 1'}),
      ('credits as int', {'id': 'XX F1', 'title': 'x', 'credits': 3, 'grade1': 8.0, 'grade2': 8, 'discipline': 'A7', 'sem': '1 - 1'}),
      ('more null', {'id': 'XX F1', 'title': 'x', 'credits': 3, 'grade1': 8, 'grade2': 8, 'discipline': 'A7', 'sem': '1 - 1', 'more': null}),
      ('id with odd case and spaces', {'id': ' cs f211 ', 'grade1': 8, 'grade2': 8, 'discipline': 'A7', 'sem': '1 - 1'}),
    ]) {
      test(label, () => expect(() => decodeCourse(m), returnsNormally));
    }
  });

  group('role documents', () {
    RoleStore store(String me) => RoleStore(db, me: me, myName: 'N', actingAs: () => (role: 'student', viewingAs: null));
    const me = 'f20230001@goa.bits-pilani.ac.in';
    Map<String, Object?> grant(Map<String, Object?> over) => {
      'role': 'dept', 'email': me, 'name': 'N', 'campus': 'goa', 'scope': 'ELEC', 'active': true,
      'expiresAt': Timestamp.fromDate(DateTime.now().add(const Duration(days: 30))), ...over,
    };

    for (final (label, over) in <(String, Map<String, Object?>)>[
      ('an unknown role', {'role': 'treasurer'}),
      ('no campus', {'campus': null}),
      ('no scope', {'scope': null}),
      ('expiresAt as text', {'expiresAt': 'tomorrow'}),
      ('expiresAt missing', {'expiresAt': null}),
      ('active as text', {'active': 'yes'}),
      ('a role of a future app', {'role': 'moderator-v2'}),
    ]) {
      test('a grant with $label does not lock the person out of their other grants', () async {
        await db.collection('grants').doc('bad|1').set(grant(over));
        await db.collection('grants').doc('course|goa|CS F211|$me').set(grant({'role': 'course', 'scope': 'CS F211'}));
        final m = await store(me).loadMine();
        expect(m.courses.length, 1, reason: 'one unreadable grant document must be skipped, not fail the load (BRK-008)');
      }, skip: known('BRK-008'));
    }

    test('an owner document with active as text is not an owner', () async {
      await db.collection('owners').doc(me).set({'active': 'true'});
      expect((await store(me).loadMine()).owner, isFalse);
    });

    test('a person whose name is Unicode or empty loads', () async {
      await db.collection('people').doc(me).set({'name': '🎓 Ünï', 'campus': 'goa'});
      expect(await store(me).personName(me), '🎓 Ünï');
    });
  });
}
