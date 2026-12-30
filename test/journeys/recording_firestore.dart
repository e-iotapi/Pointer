// A fake Firestore that records every write the app makes (set, update,
// delete, add and batch commits, nested subcollections included), for the
// journeys' write assertions and Layer 4's rules replay
// (tools/flows/replay_rules.mjs). With RECORD_WRITES=1 or RECORD_WRITES_OUT
// set, each write is also appended as one JSON line to
// RECORD_WRITES_OUT ?? build/qa/recorded_writes.jsonl.
//
// Writes are seen through the references `collection`, `doc` and `batch`
// hand out. lib/ never writes through `snapshot.reference` or `parent`
// (checked 2026-12-30), so this sees every app write but Sync's
// transaction, which a journey never starts.
// shortcut: runTransaction is not recorded; wrap it if a flow ever writes in one.
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
// ignore: depend_on_referenced_packages
import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart'
    show FieldValuePlatform;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
// ignore: implementation_imports
import 'package:fake_cloud_firestore/src/mock_field_value_platform.dart';

class RecordingFirestore extends FakeFirebaseFirestore {
  RecordingFirestore({
    this.flow = 'unnamed',
    this.actor = 'unknown',
    this.actorEmail = '',
  });

  String flow, actor, actorEmail;

  /// False while a test seeds: only the app's own writes are recorded.
  bool recording = true;

  /// Every recorded write, oldest first, in the JSONL shape.
  final List<Map<String, Object?>> recorded = [];

  static String? get outPath {
    final env = Platform.environment;
    final out = env['RECORD_WRITES_OUT'];
    if (out != null && out.isNotEmpty) return out;
    return env['RECORD_WRITES'] == '1'
        ? 'build/qa/recorded_writes.jsonl'
        : null;
  }

  void clear() => recorded.clear();

  /// `{total, set: n, update: n, ...}` and the paths written, for reports.
  Map<String, Object?> summary() {
    final ops = <String, int>{};
    final paths = <String>{};
    for (final r in recorded) {
      ops[r['op'] as String] = (ops[r['op'] as String] ?? 0) + 1;
      if (r['path'] case final String p) paths.add(p);
      for (final w in (r['writes'] as List?) ?? const []) {
        paths.add((w as Map)['path'] as String);
      }
    }
    return {'total': recorded.length, ...ops, 'paths': paths.toList()..sort()};
  }

  /// Writes of [op] whose path matches [path] (a String prefix, or a RegExp
  /// matched anywhere in the path), batch members included.
  List<Map<String, Object?>> writesTo(Pattern path, {String? op}) => [
    for (final r in recorded)
      for (final w
          in r['op'] == 'batch'
              ? (r['writes'] as List).cast<Map<String, Object?>>()
              : [r])
        if ((op == null || w['op'] == op) &&
            _matches(path, w['path'] as String))
          w,
  ];

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Col(this, super.collection(path));

  @override
  DocumentReference<Map<String, dynamic>> doc(String path) =>
      _Doc(this, super.doc(path));

  @override
  WriteBatch batch() => _Batch(this, super.batch());

  Map<String, Object?> _write(
    String op,
    String path,
    Object? data,
    SetOptions? options,
  ) => {
    'op': op,
    'path': path,
    'data': data == null ? null : encodeValue(data),
    'merge': options?.merge ?? false,
    if (options?.mergeFields case final f?)
      'mergeFields': [for (final x in f) _key(x)],
  };

  /// Runs [action]; records [entry] only once it succeeded.
  Future<void> _run(
    Map<String, Object?> entry,
    Future<void> Function() action,
  ) async {
    await action();
    _record(entry);
  }

  void _record(Map<String, Object?> w) {
    if (!recording) return;
    final line = <String, Object?>{
      'flow': flow,
      'actor': actor,
      'actorEmail': actorEmail,
      'op': w['op'],
      'path': w['path'],
      'data': w['data'],
      'merge': w['merge'] ?? false,
      if (w['mergeFields'] != null) 'mergeFields': w['mergeFields'],
      'writes': w['writes'],
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    };
    recorded.add(line);
    final out = outPath;
    if (out == null) return;
    final f = File(out);
    f.parent.createSync(recursive: true);
    f.writeAsStringSync('${jsonEncode(line)}\n', mode: FileMode.append);
  }
}

/// A String is a prefix; a RegExp may match anywhere (anchor it with `^`).
bool _matches(Pattern p, String path) =>
    p is RegExp ? p.hasMatch(path) : path.startsWith(p);

String _key(Object k) => k is FieldPath ? k.components.join('.') : '$k';

/// A Firestore value as JSON: Timestamp `{"$ts": ms}`, server time
/// `{"$op": "serverTimestamp"}`, increment `{"$inc": n}`, delete
/// `{"$del": true}`, array union/remove `{"$op": …, "items": […]}`.
/// Never throws: anything unknown becomes `{"$repr": "…"}`.
Object? encodeValue(Object? v) {
  if (v == null || v is bool || v is String) return v;
  if (v is num) return v.isFinite ? v : {r'$repr': '$v'};
  if (v is Timestamp) return {r'$ts': v.millisecondsSinceEpoch};
  if (v is DateTime) return {r'$ts': v.millisecondsSinceEpoch};
  if (v is FieldValue) return _fieldValue(v);
  if (v is DocumentReference) return {r'$ref': v.path};
  if (v is GeoPoint) {
    return {
      r'$geo': [v.latitude, v.longitude],
    };
  }
  if (v is Map) {
    return {
      for (final e in v.entries) _key(e.key as Object): encodeValue(e.value),
    };
  }
  if (v is Iterable) return [for (final x in v) encodeValue(x)];
  return {r'$repr': '$v'};
}

Object? _fieldValue(FieldValue v) {
  try {
    final d = FieldValuePlatform.getDelegate(v);
    final fake = d is MockFieldValuePlatform ? d.value : null;
    return switch (fake) {
      FieldValueServerTimestamp() => {r'$op': 'serverTimestamp'},
      FieldValueDelete() => {r'$del': true},
      FieldValueIncrement(:final value) => {r'$inc': value},
      FieldValueArrayUnion(:final elements) => {
        r'$op': 'arrayUnion',
        'items': encodeValue(elements),
      },
      FieldValueArrayRemove(:final elements) => {
        r'$op': 'arrayRemove',
        'items': encodeValue(elements),
      },
      _ => {r'$repr': '$v'},
    };
  } on Object catch (e) {
    return {r'$repr': '$v', 'error': '$e'};
  }
}

// ignore: subtype_of_sealed_class
class _Doc implements DocumentReference<Map<String, dynamic>> {
  _Doc(this._db, this._raw);
  final RecordingFirestore _db;
  final DocumentReference<Map<String, dynamic>> _raw;

  @override
  FirebaseFirestore get firestore => _db;
  @override
  String get id => _raw.id;
  @override
  String get path => _raw.path;
  @override
  CollectionReference<Map<String, dynamic>> get parent =>
      _Col(_db, _raw.parent);
  @override
  CollectionReference<Map<String, dynamic>> collection(String p) =>
      _Col(_db, _raw.collection(p));

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) =>
      _db._run(
        _db._write('set', path, data, options),
        () => _raw.set(data, options),
      );
  @override
  Future<void> update(Map<Object, Object?> data) =>
      _db._run(_db._write('update', path, data, null), () => _raw.update(data));
  @override
  Future<void> delete() =>
      _db._run(_db._write('delete', path, null, null), _raw.delete);

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) =>
      _raw.get(options);
  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => _raw.snapshots(
    includeMetadataChanges: includeMetadataChanges,
    source: source,
  );
  // shortcut: writes through a converted reference are not recorded; lib/ has no withConverter.
  @override
  DocumentReference<R> withConverter<R>({
    required FromFirestore<R> fromFirestore,
    required ToFirestore<R> toFirestore,
  }) => _raw.withConverter(
    fromFirestore: fromFirestore,
    toFirestore: toFirestore,
  );

  @override
  bool operator ==(Object other) =>
      other is _Doc ? other._raw == _raw : _raw == other;
  @override
  int get hashCode => _raw.hashCode;
}

// ignore: subtype_of_sealed_class
class _Col implements CollectionReference<Map<String, dynamic>> {
  _Col(this._db, this._raw);
  final RecordingFirestore _db;
  final CollectionReference<Map<String, dynamic>> _raw;
  Query<Map<String, dynamic>> get _q => _raw;

  @override
  FirebaseFirestore get firestore => _db;
  @override
  String get id => _raw.id;
  @override
  String get path => _raw.path;
  @override
  DocumentReference<Map<String, dynamic>>? get parent => switch (_raw.parent) {
    final p? => _Doc(_db, p),
    null => null,
  };
  @override
  Map<String, dynamic> get parameters => _raw.parameters;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _Doc(_db, _raw.doc(path));
  @override
  Future<DocumentReference<Map<String, dynamic>>> add(
    Map<String, dynamic> data,
  ) async {
    final ref = _raw.doc();
    await _db._run(
      _db._write('set', ref.path, data, null),
      () => ref.set(data),
    );
    return _Doc(_db, ref);
  }

  @override
  CollectionReference<R> withConverter<R extends Object?>({
    required FromFirestore<R> fromFirestore,
    required ToFirestore<R> toFirestore,
  }) => _raw.withConverter(
    fromFirestore: fromFirestore,
    toFirestore: toFirestore,
  );

  // Reads go straight to the fake.
  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) =>
      _q.get(options);
  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => _q.snapshots(
    includeMetadataChanges: includeMetadataChanges,
    source: source,
  );
  @override
  Query<Map<String, dynamic>> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) => _q.where(
    field,
    isEqualTo: isEqualTo,
    isNotEqualTo: isNotEqualTo,
    isLessThan: isLessThan,
    isLessThanOrEqualTo: isLessThanOrEqualTo,
    isGreaterThan: isGreaterThan,
    isGreaterThanOrEqualTo: isGreaterThanOrEqualTo,
    arrayContains: arrayContains,
    arrayContainsAny: arrayContainsAny,
    whereIn: whereIn,
    whereNotIn: whereNotIn,
    isNull: isNull,
  );
  @override
  Query<Map<String, dynamic>> orderBy(
    Object field, {
    bool descending = false,
  }) => _q.orderBy(field, descending: descending);
  @override
  Query<Map<String, dynamic>> limit(int limit) => _q.limit(limit);
  @override
  Query<Map<String, dynamic>> limitToLast(int limit) => _q.limitToLast(limit);
  @override
  Query<Map<String, dynamic>> startAt(Iterable<Object?> values) =>
      _q.startAt(values);
  @override
  Query<Map<String, dynamic>> startAfter(Iterable<Object?> values) =>
      _q.startAfter(values);
  @override
  Query<Map<String, dynamic>> endAt(Iterable<Object?> values) =>
      _q.endAt(values);
  @override
  Query<Map<String, dynamic>> endBefore(Iterable<Object?> values) =>
      _q.endBefore(values);
  @override
  Query<Map<String, dynamic>> startAtDocument(DocumentSnapshot d) =>
      _q.startAtDocument(d);
  @override
  Query<Map<String, dynamic>> startAfterDocument(DocumentSnapshot d) =>
      _q.startAfterDocument(d);
  @override
  Query<Map<String, dynamic>> endAtDocument(DocumentSnapshot d) =>
      _q.endAtDocument(d);
  @override
  Query<Map<String, dynamic>> endBeforeDocument(DocumentSnapshot d) =>
      _q.endBeforeDocument(d);
  @override
  AggregateQuery count() => _q.count();
  @override
  AggregateQuery aggregate(
    AggregateField a1, [
    AggregateField? a2,
    AggregateField? a3,
    AggregateField? a4,
    AggregateField? a5,
    AggregateField? a6,
    AggregateField? a7,
    AggregateField? a8,
    AggregateField? a9,
    AggregateField? a10,
    AggregateField? a11,
    AggregateField? a12,
    AggregateField? a13,
    AggregateField? a14,
    AggregateField? a15,
    AggregateField? a16,
    AggregateField? a17,
    AggregateField? a18,
    AggregateField? a19,
    AggregateField? a20,
    AggregateField? a21,
    AggregateField? a22,
    AggregateField? a23,
    AggregateField? a24,
    AggregateField? a25,
    AggregateField? a26,
    AggregateField? a27,
    AggregateField? a28,
    AggregateField? a29,
    AggregateField? a30,
  ]) => _q.aggregate(
    a1,
    a2,
    a3,
    a4,
    a5,
    a6,
    a7,
    a8,
    a9,
    a10,
    a11,
    a12,
    a13,
    a14,
    a15,
    a16,
    a17,
    a18,
    a19,
    a20,
    a21,
    a22,
    a23,
    a24,
    a25,
    a26,
    a27,
    a28,
    a29,
    a30,
  );

  @override
  bool operator ==(Object other) =>
      other is _Col ? other._raw == _raw : _raw == other;
  @override
  int get hashCode => _raw.hashCode;
}

/// Records the whole batch as one `batch` line once it commits.
class _Batch implements WriteBatch {
  _Batch(this._db, this._raw);
  final RecordingFirestore _db;
  final WriteBatch _raw;
  final _writes = <Map<String, Object?>>[];

  DocumentReference<T> _unwrap<T>(DocumentReference<T> d) {
    final Object o = d;
    return o is _Doc ? o._raw as DocumentReference<T> : d;
  }

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    _writes.add(_db._write('set', document.path, data, options));
    _raw.set(_unwrap(document), data, options);
  }

  @override
  void update<T>(DocumentReference<T> document, T data) {
    _writes.add(_db._write('update', document.path, data, null));
    _raw.update(_unwrap(document), data);
  }

  @override
  void delete(DocumentReference document) {
    _writes.add(_db._write('delete', document.path, null, null));
    _raw.delete(_unwrap(document));
  }

  @override
  Future<void> commit() async {
    await _raw.commit();
    final writes = [..._writes];
    _writes.clear();
    _db._record({'op': 'batch', 'path': null, 'data': null, 'writes': writes});
  }
}
