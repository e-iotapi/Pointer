// The users/{uid} snapshot codec (lib/core/sync/sync_codec.dart) and the
// box lifecycle around it in Sync (lib/sync.dart).
import 'dart:convert';
import 'dart:io';

import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/sync/sync_codec.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory dir;
  final boxes = Sync.syncedBoxes;
  Box boxOf(String n) =>
      n == 'coursesBox' || n == 'offshootBox'
          ? Hive.box<Course>(n)
          : Hive.box(n);

  Course course(String id, String sem) => Course(
    title: 'Course $id',
    sem: sem,
    id: id,
    grade1: 9,
    grade2: 8,
    discipline: 'X',
    credits: 3,
    elective: 'none',
  );

  Future<void> seed() async {
    await Hive.box('settingsBox').putAll({'batch': 24, 'name': 'A'});
    await Hive.box<Course>(
      'coursesBox',
    ).put('ZZZ F101', course('ZZZ F101', '1-1'));
    await Hive.box<Course>(
      'offshootBox',
    ).put('ZZZ F102', course('ZZZ F102', '1-2'));
    await Hive.box('marksBox').putAll({
      'e1': Evaluative(
        courseId: 'ZZZ F101',
        name: 'Midsem',
        weight: 30,
        parts: [EvalPart(name: '', marks: 21, outOf: 30)],
      ),
      'c1': CourseConfig(courseId: 'ZZZ F101', courseTotal: 200),
    });
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hive_sync_codec');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    registerMarksAdapters();
    await Sync.openBoxes();
  });

  tearDown(() async {
    Sync.hasConflictBackup.value = false;
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('openBoxes opens the meta box and all four synced boxes', () async {
    for (final n in ['syncMeta', ...boxes]) {
      expect(Hive.isBoxOpen(n), isTrue, reason: n);
    }
    expect(Hive.box<Course>('coursesBox'), isA<Box<Course>>());
    expect(Hive.box<Course>('offshootBox'), isA<Box<Course>>());
    // _meta points at syncMeta: clearLocal empties it.
    await Hive.box('syncMeta').put('uid', 'u1');
    await Sync.clearLocal();
    expect(Hive.box('syncMeta').isEmpty, isTrue);
  });

  test('format 2 round trip over every synced box', () async {
    await seed();
    final json = encodeSyncSnapshot(boxes, boxOf);
    expect(json, Sync.snapshot());
    final m = jsonDecode(json) as Map;
    expect(m['format'], 2);
    expect(m.keys, ['format', ...boxes]);
    expect((m['marksBox'] as List).length, 2);

    final decoded = decodeSyncSnapshot(json, boxes);
    expect(decoded.keys, boxes);
    expect(decoded['settingsBox'], {'batch': 24, 'name': 'A'});
    expect(decoded['marksBox']!['e1'], isA<Evaluative>());
    expect(decoded['marksBox']!['c1'], isA<CourseConfig>());
    expect((decoded['coursesBox']!['ZZZ F101'] as Course).sem, '1-1');

    await Sync.clearLocal();
    expect(Sync.snapshot(), isNot(json));
    await Sync.apply(json);
    expect(Sync.snapshot(), json);
  });

  test('encodeSyncValue passes plain values through', () {
    expect(encodeSyncValue(24), 24);
    expect(encodeSyncValue('x'), 'x');
    expect(encodeSyncValue(null), isNull);
    expect(encodeSyncValue(CourseConfig(courseId: 'A'))['t'], 'config');
  });

  test('BRK-004: a bad row throws before any box is cleared', () async {
    await seed();
    final before = Sync.snapshot();
    final bad = jsonEncode({
      'format': 2,
      'settingsBox': [
        ['batch', 99],
      ],
      'coursesBox': [
        ['bad', 'not a map'],
      ],
    });
    expect(() => decodeSyncSnapshot(bad, boxes), throwsA(anything));
    await expectLater(Sync.apply(bad), throwsA(anything));
    expect(Sync.snapshot(), before);
    expect(Hive.box('settingsBox').get('batch'), 24);
  });

  test('a snapshot missing a box leaves that box untouched', () async {
    await seed();
    await Sync.apply(
      jsonEncode({
        'settingsBox': [
          ['batch', 25],
        ],
      }),
    );
    expect(Hive.box('settingsBox').toMap(), {'batch': 25});
    expect(Hive.box('marksBox').length, 2);
    expect(Hive.box<Course>('coursesBox').length, 1);
  });

  test('validateSyncSnapshot counts rows and refuses stray files', () {
    expect(
      validateSyncSnapshot(
        jsonEncode({
          'settingsBox': [
            ['a', 1],
            ['b', 2],
          ],
          'marksBox': [],
          'other': [1],
        }),
        boxes,
      ),
      {'settingsBox': 2, 'marksBox': 0},
    );
    Matcher fails(String msg) => throwsA(
      isA<FormatException>().having((e) => e.message, 'message', msg),
    );
    expect(
      () => validateSyncSnapshot('[1, 2]', boxes),
      fails('File is not a JSON object'),
    );
    const none = 'No settingsBox, coursesBox or offshootBox found in this file';
    expect(() => validateSyncSnapshot('{}', boxes), fails(none));
    expect(
      () => validateSyncSnapshot('{"settingsBox": {}, "x": []}', boxes),
      fails(none),
    );
    expect(() => Sync.validate('{}'), fails(none));
  });

  test('clearLocal empties the four synced boxes and syncMeta', () async {
    await seed();
    await Hive.box('syncMeta').putAll({'uid': 'u1', 'rev': 3, 'backup': '{}'});
    Sync.hasConflictBackup.value = true;
    await Sync.clearLocal();
    for (final n in ['syncMeta', ...boxes]) {
      expect(boxOf(n).isEmpty, isTrue, reason: n);
    }
    expect(Sync.hasConflictBackup.value, isFalse);
  });

  group('SYNC-01', () {
    test('a backup that does not apply is kept, flag stays up', () async {
      await seed();
      await Hive.box('syncMeta').put('backup', '{"x": 1}');
      Sync.hasConflictBackup.value = true;
      expect(await Sync.restoreConflictBackup(), isFalse);
      expect(Hive.box('syncMeta').get('backup'), '{"x": 1}');
      expect(Sync.hasConflictBackup.value, isTrue);
      expect(Hive.box('settingsBox').get('batch'), 24);
    });

    test('no backup: restore is false and lowers the flag', () async {
      Sync.hasConflictBackup.value = true;
      expect(await Sync.restoreConflictBackup(), isFalse);
      expect(Sync.hasConflictBackup.value, isFalse);
    });

    test('dismiss drops the backup and lowers the flag', () async {
      await Hive.box('syncMeta').put('backup', '{}');
      Sync.hasConflictBackup.value = true;
      await Sync.dismissConflictBackup();
      expect(Hive.box('syncMeta').containsKey('backup'), isFalse);
      expect(Sync.hasConflictBackup.value, isFalse);
    });
  });
}
