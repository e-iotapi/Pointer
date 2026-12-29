import 'dart:async';
import 'dart:io';

import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/storage/offerings.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _id = 'CS F372', _term = '2026-27-1';

Offering _off() => const Offering(
  courseId: _id,
  campus: 'goa',
  term: _term,
  components: [
    OfferedComponent(
      id: 'mid',
      name: 'Mid Semester',
      weight: 30,
      parts: [OfferedPart(name: '', outOf: 30)],
    ),
  ],
  updatedAt: 1000,
);

class _Source implements OfferingSource {
  _Source(this.read);
  Offering? Function() read;
  var reads = 0;

  @override
  Future<Offering?> get(String courseId, String campus, String term) async {
    reads++;
    return read();
  }
}

void main() {
  late Directory dir;
  final events = <String>[];
  final subs = <StreamSubscription>[];
  final t0 = DateTime(2026, 9, 27, 10);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('offerings_read');
    Hive.init(dir.path);
    registerMarksAdapters();
    for (final n in Sync.syncedBoxes) {
      final b = n == 'coursesBox' ? null : await Hive.openBox(n);
      if (b != null) subs.add(b.watch().listen((_) => events.add(n)));
    }
    await openOfferings();
    events.clear();
  });

  tearDown(() async {
    for (final s in subs) {
      await s.cancel();
    }
    subs.clear();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<Offering?> read(_Source s, {int? version, int hours = 0}) =>
      readCachedOffering(
        s,
        _id,
        'goa',
        _term,
        version: version,
        now: t0.add(Duration(hours: hours)),
      );

  /// Nothing synced was written (so no Sync.push), and no marks applied.
  void untouched() {
    expect(Sync.syncedBoxes, isNot(contains(offeringsBoxName)));
    expect(events, isEmpty);
    expect(Hive.box(marksBoxName), isEmpty);
    expect(evaluativesFor(_id), isEmpty);
  }

  test('a cached copy at the same version costs 0 reads', () async {
    final s = _Source(_off);
    expect((await read(s, version: 1))!.components, hasLength(1));
    expect(s.reads, 1);
    expect((await read(s, version: 1, hours: 20))!.components, hasLength(1));
    expect(s.reads, 1);
    untouched();
  });

  test('a version bump reads again once', () async {
    final s = _Source(_off);
    await read(s, version: 1);
    await read(s, version: 2, hours: 1);
    expect(s.reads, 2);
    await read(s, version: 2, hours: 2);
    expect(s.reads, 2);
    untouched();
  });

  test('a missing offering is cached too', () async {
    final s = _Source(() => null);
    expect(await read(s, version: 1), isNull);
    expect(await read(s, version: 1, hours: 1), isNull);
    expect(s.reads, 1);
    untouched();
  });

  test('offline, the cached copy', () async {
    final s = _Source(_off);
    await read(s, version: 1);
    s.read = () => throw const SocketException('offline');
    expect((await read(s, version: 2, hours: 1))!.components, hasLength(1));
    expect(s.reads, 2);
    untouched();
  });

  test('the next refresh applies a read copy without reading', () async {
    final s = _Source(_off);
    await read(s, version: 1);
    untouched();
    await refreshOffering(s, _id, 'goa', _term, version: 1, now: t0);
    expect(s.reads, 1);
    expect(evaluativesFor(_id).single.$2.name, 'Mid Semester');
    final applied = evaluativesFor(_id).length;
    await refreshOffering(s, _id, 'goa', _term, version: 1, now: t0);
    expect(s.reads, 1);
    expect(evaluativesFor(_id), hasLength(applied));
  });
}
