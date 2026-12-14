import 'dart:convert';

import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/timetable/timetable_publisher.dart';
import 'package:cgpa_calculator/core/timetable/timetable_tool.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _chunk(int n, [String t = 'x']) => {
  'n': n,
  'courses': {
    'AAA F11$n': {'t': t, 'sec': []},
  },
};
final _doc = {
  'hours': {'1': 'a'},
  'examSlots': {'FN': 'b'},
  'events': [],
  'courses': {},
};

void main() {
  late FakeFirebaseFirestore db;
  late TimetablePublisher pub;
  setUp(() {
    db = FakeFirebaseFirestore();
    pub = TimetablePublisher(RoleStore(db, me: 'a@b.c', myName: 'A'));
  });
  Future<Map<String, dynamic>?> get(String p) async =>
      (await db.doc(p).get()).data();

  test(
    'a new semester writes meta, every chunk, pointer, head +1, one audit',
    () async {
      final m = await pub.publish(
        campus: 'goa',
        sem: '2026-1',
        doc: _doc,
        chunks: [_chunk(0), _chunk(1)],
      );
      expect(m, 1);
      final meta = (await get('timetable/goa|2026-1'))!;
      expect(meta.keys.toSet(), {
        'v',
        'sem',
        'campus',
        'hours',
        'examSlots',
        'events',
        'chunks',
        'publishedAt',
        'marker',
        'auditId',
      });
      expect(meta['chunks'], 2);
      expect(meta['marker'], 1);
      expect(await get('timetable/goa|current'), {
        'sem': '2026-1',
        'marker': 1,
      });
      expect(await get('timetable/goa|2026-1|0'), _chunk(0));
      expect(await get('timetable/goa|2026-1|1'), _chunk(1));
      expect((await get('heads/goa'))!['v']['timetable'], 1);
      final audit = await db.collection('audit').get();
      expect(audit.docs.single.id, meta['auditId']);
      expect(audit.docs.single['path'], 'timetable/goa|2026-1');
    },
  );

  test(
    'marker is head+1 each time; an unchanged chunk is not rewritten',
    () async {
      await db.doc('heads/goa').set({
        'v': {'timetable': 4, 'reviews': 9},
      });
      final live = [_chunk(0), _chunk(1)];
      await pub.publish(campus: 'goa', sem: '2026-1', doc: _doc, chunks: live);
      await db.doc('timetable/goa|2026-1|0').set({
        'n': 0,
        'courses': {},
      }); // sentinel
      final m = await pub.publish(
        campus: 'goa',
        sem: '2026-1',
        doc: _doc,
        chunks: [_chunk(0), _chunk(1, 'y')],
        live: live,
      );
      expect(m, 6);
      expect(
        (await get('timetable/goa|2026-1|0'))!['courses'],
        isEmpty,
      ); // untouched
      expect(
        (await get('timetable/goa|2026-1|1'))!['courses']['AAA F111']['t'],
        'y',
      );
      expect((await get('heads/goa'))!['v'], {'timetable': 6, 'reviews': 9});
      expect((await get('timetable/goa|2026-1'))!['marker'], 6);
    },
  );

  test(
    'an edit writes only the changed chunk, meta, pointer, head +1 and an edit audit',
    () async {
      final live = [_chunk(0), _chunk(1)];
      await pub.publish(campus: 'goa', sem: '2026-1', doc: _doc, chunks: live);
      await db.doc('timetable/goa|2026-1|0').set({'n': 0, 'courses': {}});
      final m = await pub.publish(
        campus: 'goa',
        sem: '2026-1',
        doc: _doc,
        chunks: [_chunk(0), _chunk(1, 'y')],
        live: live,
        editedSections: 3,
      );
      expect(m, 2);
      expect((await get('timetable/goa|2026-1|0'))!['courses'], isEmpty);
      expect(
        (await get('timetable/goa|2026-1|1'))!['courses']['AAA F111']['t'],
        'y',
      );
      expect(await get('timetable/goa|current'), {
        'sem': '2026-1',
        'marker': 2,
      });
      expect((await get('heads/goa'))!['v']['timetable'], 2);
      final a =
          (await get(
            'audit/${(await get('timetable/goa|2026-1'))!['auditId']}',
          ))!;
      expect(a['summary'], 'edit timetable');
      expect(a['after'], {'sem': '2026-1', 'sections': 3, 'chunks': 1});
    },
  );

  test('chunk count is limited to the rules', () async {
    expect(
      pub.publish(campus: 'goa', sem: 's', doc: _doc, chunks: []),
      throwsArgumentError,
    );
    expect(
      pub.publish(
        campus: 'goa',
        sem: 's',
        doc: _doc,
        chunks: [for (var i = 0; i <= ttMaxChunks; i++) _chunk(i)],
      ),
      throwsArgumentError,
    );
  });

  test(
    'TimetableTool: ok:false throws, report maps, unreadable rows are fix items',
    () async {
      final good = jsonEncode({
        'ok': true,
        'pdf': {'campus': 'goa', 'sem': '2026-1'},
        'doc': _doc,
        'chunks': [_chunk(0)],
        'stats': {'courses': 1, 'sections': 2, 'events': 0},
        'unparsed': [
          {'page': 3, 'line': 4, 'why': 'bad'},
        ],
        'conflicts': [],
        'report': {
          'checks': [
            {
              'level': 'fix',
              'id': 'unparsed',
              'title': 't',
              'detail': ['d'],
            },
          ],
          'diff': {'added': 1, 'removed': 0, 'changed': 0},
          'fix': [
            {'page': 3, 'line': 4, 'text': 'raw', 'why': 'bad'},
          ],
          'canPublish': true,
        },
      });
      final t = TimetableTool(
        call:
            (fn, a) async =>
                fn == 'semOf'
                    ? '"2026-1"'
                    : (a[0] == 'bad' ? '{"ok":false,"error":"nope"}' : good),
      );
      final r = await t.extract('[]', campus: 'goa', sem: '2026-1');
      expect(r.canPublish, isTrue);
      expect(r.checks.single.level, 'fix');
      expect(r.unparsed.single.text, 'raw');
      expect(r.unparsed.single.page, 3);
      expect(r.diff['added'], 1);
      expect(await t.semOf('[]'), '2026-1');
      expect(
        t.extract('bad', campus: 'goa', sem: 'x'),
        throwsA(isA<TtReadError>()),
      );
    },
  );
}
