import 'dart:io';

import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

final _t = DateTime.utc(2026, 12, 1, 10);

AuditEntry _e(
  String summary,
  String path, {
  String actor = 'a@goa.example',
  String campus = 'goa',
  DateTime? at,
}) => AuditEntry(
  actorEmail: actor,
  actorName: 'A',
  actorRole: 'president',
  summary: summary,
  path: path,
  campus: campus,
  at: at ?? _t,
);

AuditEntry _approved([String who = 'r@x.example']) =>
    _e('Approved Ria as contributor', 'contributorRequests/goa|CS|$who');
AuditEntry _appointed([String who = 'r@x.example']) =>
    _e('Appointed Ria contributor', 'grants/contributor|goa|goa|$who');
AuditEntry _other(String s) => _e(s, 'grants/x');

void main() {
  test("an approval's two rows show as one, the Approved row", () {
    final r = oneRowPerApproval([_approved(), _appointed()]);
    expect(r.map((e) => e.summary), ['Approved Ria as contributor']);
  });

  test('either order, other rows kept in place', () {
    final rows = [_other('o1'), _appointed(), _approved(), _other('o2')];
    expect(oneRowPerApproval(rows).map((e) => e.summary), [
      'o1',
      'Approved Ria as contributor',
      'o2',
    ]);
  });

  test('a different actor, time, campus or address is not merged', () {
    final others = [
      _e(
        'Appointed Ria contributor',
        'grants/contributor|goa|goa|r@x.example',
        actor: 'b@goa.example',
      ),
      _e(
        'Appointed Ria contributor',
        'grants/contributor|goa|goa|r@x.example',
        at: _t.add(const Duration(seconds: 1)),
      ),
      _e(
        'Appointed Ria contributor',
        'grants/contributor|goa|goa|r@x.example',
        campus: 'pilani',
      ),
      _appointed('s@x.example'),
    ];
    for (final b in others) {
      expect(oneRowPerApproval([_approved(), b]), hasLength(2));
    }
  });

  test('an Appointed row with no Approved row stays', () {
    expect(oneRowPerApproval([_appointed()]), hasLength(1));
  });

  test("a custom grant's Appointed row is never dropped", () {
    final custom = _e(
      'Appointed Ria as a role',
      'grants/custom|goa|role|r@x.example',
    );
    expect(oneRowPerApproval([_approved(), custom]), hasLength(2));
  });

  group('RoleStore.audit', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('audit_one_row');
      Hive.init(dir.path);
      await openSharedCache();
    });
    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('RoleStore.audit shows one row for a real approval', () async {
      final db = FakeFirebaseFirestore();
      final at = Timestamp.fromDate(_t);
      for (final e in [_approved(), _appointed()]) {
        await db.collection('audit').add({
          'actor': {'email': e.actorEmail, 'name': 'A', 'role': 'president'},
          'summary': e.summary,
          'path': e.path,
          'campus': 'goa',
          'at': at,
        });
      }
      final rows = await RoleStore(
        db,
        me: 'a@goa.example',
        myName: 'A',
      ).audit(campus: 'goa');
      expect(rows, hasLength(1));
    });
  });
}
