import 'package:cgpa_calculator/core/timetable/timetable_admin_store.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_timetable.dart';

void main() {
  test('semesters lists only meta docs of that campus, newest first', () async {
    final db = FakeFirebaseFirestore();
    await seedTimetableDocs(db);
    await db.collection('timetable').doc('pilani|2026-1').set({
      'sem': '2026-1',
      'campus': 'pilani',
      'chunks': 1,
    });
    final s = await TimetableAdminStore(db).semesters('goa');
    expect([for (final x in s) x.sem], ['2026-1', '2025-2']);
    expect(s.first.marker, 5);
    expect(
      s.first.publishedAt,
      DateTime.utc(2026, 7, 20).millisecondsSinceEpoch,
    );
  });

  test(
    'live returns the pointer; a campus with nothing gives null and an empty list',
    () async {
      final db = FakeFirebaseFirestore();
      await seedTimetableDocs(db);
      final st = TimetableAdminStore(db);
      expect((await st.live('goa'))?.sem, '2026-1');
      expect(await st.live('pilani'), isNull);
      expect(await st.semesters('pilani'), isEmpty);
      expect(await st.read('pilani', '2026-1'), isNull);
    },
  );

  test('read returns the meta and every chunk; parsed merges them', () async {
    final db = FakeFirebaseFirestore();
    await seedTimetableDocs(db);
    final st = TimetableAdminStore(db);
    final r = await st.read('goa', '2025-2');
    expect(r!.meta['chunks'], 1);
    expect(r.chunks.single['courses'], contains('AAA F111'));
    final t = await st.parsed('goa', '2025-2');
    expect(t!.sem, '2025-2');
    expect(t.courses.keys, containsAll(['AAA F111', 'CCC F311']));
  });

  test('semLabel', () {
    expect(semLabel('2026-1'), '2026-27 Sem 1');
    expect(semLabel('2099-2'), '2099-00 Sem 2');
    expect(semLabel('odd'), 'odd');
  });
}
