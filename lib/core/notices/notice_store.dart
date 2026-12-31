/// Store for campus broadcast notices (`notices/{campus}`, served via Worker
/// `GET /shared/notices/<campus>`) and personal inbox notices
/// (`inbox/{email}/items/{auditId}`, read only when the DO SQLite inbox
/// counter moves or explicitly forced).
library;

import 'dart:convert';
import 'dart:math';

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/heads/heads_client.dart';
import 'package:cgpa_calculator/core/heads/paths.dart';
import 'package:cgpa_calculator/core/live/live_heads.dart';
import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cgpa_calculator/core/notices/notice_feed.dart';
import 'package:cgpa_calculator/core/notices/notice_http.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:cgpa_calculator/core/timings.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive_ce/hive.dart';

/// Reads and writes broadcast and personal inbox notices.
class NoticeStore {
  NoticeStore(
    this._db, {
    required this.me,
    required this.myName,
    this.roles,
    Future<String?> Function()? idToken,
    Box? cache,
    Box? device,
    this.workerUrl = headsUrl,
    NoticeHttpGet? httpGet,
    Future<Head?> Function(String campus)? headLoader,
    DateTime Function()? now,
  }) : _idToken = idToken,
       _cache = cache,
       _device = device,
       _httpGet = httpGet,
       _headLoader = headLoader,
       _now = now ?? DateTime.now;

  /// Builds a [NoticeStore] reusing [roles]'s identity, Firestore, and audit log.
  factory NoticeStore.fromRoles(
    RoleStore roles, {
    Future<String?> Function()? idToken,
    Box? cache,
    Box? device,
    String workerUrl = headsUrl,
    NoticeHttpGet? httpGet,
    Future<Head?> Function(String campus)? headLoader,
    DateTime Function()? now,
  }) => NoticeStore(
    roles.db,
    me: roles.me,
    myName: roles.myName,
    roles: roles,
    idToken: idToken,
    cache: cache,
    device: device,
    workerUrl: workerUrl,
    httpGet: httpGet,
    headLoader: headLoader,
    now: now,
  );

  final FirebaseFirestore _db;
  final String me;
  final String myName;
  final RoleStore? roles;
  final Future<String?> Function()? _idToken;
  final Box? _cache;
  final Box? _device;
  final String workerUrl;
  final NoticeHttpGet? _httpGet;
  final Future<Head?> Function(String campus)? _headLoader;
  final DateTime Function() _now;

  Box? get _cacheBox => _cache ?? sharedCacheBox;
  Box? get _deviceBox =>
      _device ?? (Hive.isBoxOpen(deviceBoxName) ? Hive.box(deviceBoxName) : null);

  static String _broadcastKey(String campus) => 'notices|$campus';
  static String _inboxKey(String email) => 'inbox|$email';

  /// Generates a random 12-char lowercase alphanumeric key matching
  /// `^[a-z0-9]{8,24}$` in `17_notices.rules`.
  static String newNoticeKey([Random? rng]) {
    final r = rng ?? Random.secure();
    return List.generate(12, (_) => r.nextInt(36).toRadixString(36)).join();
  }

  /// Reads cached broadcast notices for [campus] synchronously.
  List<NoticeItem> peekBroadcast(String campus) =>
      _readBroadcastCache(campus)?.items ?? const [];

  /// Reads broadcast notices for [campus].
  ///
  /// Uses the Worker `GET /shared/notices/<campus>` endpoint keyed by
  /// `heads/<campus>.v.notices` (0 Firestore reads). Falls back cleanly to
  /// local `sharedCache` if the Worker fails on a warm cache, or to Firestore
  /// `notices/<campus>` when the Worker URL is unset or there is no local cache.
  Future<List<NoticeItem>> broadcast(String campus) async {
    final head = await (_headLoader?.call(campus) ?? headFor(campus, db: _db));
    final ver = head?.version(Paths.notices)?.toString();
    final cached = _readBroadcastCache(campus);
    final nowMs = _now().millisecondsSinceEpoch;
    if (cached != null) {
      final age = nowMs - cached.atMs;
      final fresh =
          ver != null
              ? cached.ver == ver &&
                  age < fullReadEvery.inMilliseconds &&
                  (versionsLive || age < headMaxAge.inMilliseconds)
              : age < headMaxAge.inMilliseconds;
      if (fresh) return cached.items;
    }

    // Try the Worker read shield first (0 Firestore reads).
    if (workerUrl.isNotEmpty && _idToken != null) {
      final res =
          _httpGet != null
              ? await workerNotices(
                campus,
                idToken: _idToken,
                url: workerUrl,
                etag: cached?.etag,
                fetch: _httpGet,
              )
              : await workerNotices(
                campus,
                idToken: _idToken,
                url: workerUrl,
                etag: cached?.etag,
              );
      if (res.status == 304 && cached != null) {
        await _writeBroadcastCache(
          campus,
          cached.items,
          // The marker of the copy that is still current, never the head's:
          // the Worker may be a little behind it (unsaid: as it was).
          ver: res.marker ?? cached.ver,
          etag: res.etag ?? cached.etag,
          atMs: nowMs,
        );
        return cached.items;
      }
      if (res.status == 200 && res.data != null) {
        final items = _parseBroadcastDoc(campus, res.data!);
        await _writeBroadcastCache(
          campus,
          items,
          ver: res.marker,
          etag: res.etag,
          atMs: nowMs,
        );
        return items;
      }
      // Worker failed transiently: prefer warm local cache over hitting Firestore.
      if (cached != null) return cached.items;
    }

    // Fallback: Worker unset or cold cache with Worker unavailable.
    try {
      final snap = await _db.collection('notices').doc(campus).get();
      final items = _parseBroadcastDoc(campus, snap.data() ?? const {});
      await _writeBroadcastCache(campus, items, ver: ver, atMs: nowMs);
      return items;
    } on Object {
      return cached?.items ?? const [];
    }
  }

  /// Reads cached personal inbox notices synchronously.
  List<NoticeItem> peekInbox() => _readInboxCache(me);

  /// Reads personal inbox notices for [me].
  ///
  /// Reads Firestore `inbox/{email}/items` ONLY when the DO SQLite `inbox`
  /// counter moved (or [force] is `true`, e.g. on Contribute/Pending or from
  /// `LiveHeads.onInbox`). Non-applicants pay 0 Firestore reads/day.
  Future<List<NoticeItem>> inbox({
    bool force = false,
    bool rethrowOnError = false,
  }) async {
    final dev = _deviceBox;
    final liveRaw = dev?.get(inboxLiveKey(me));
    final seenRaw = dev?.get(inboxCounterKey(me));
    final live = liveRaw is int ? liveRaw : null;
    final seen = seenRaw is int ? seenRaw : null;
    if (!force && (live == null || live == 0 || seen == live)) {
      return _readInboxCache(me);
    }
    try {
      final q =
          await _db
              .collection('inbox')
              .doc(me)
              .collection('items')
              .get();
      final items = [
        for (final d in q.docs)
          if (NoticeItem.fromMap(d.id, d.data(), fromInbox: true) case final n?)
            n,
      ]..sort(_newestFirst);
      await _writeInboxCache(me, items);
      final nowMs = _now().millisecondsSinceEpoch;
      await NoticeFeed.setInboxAt(nowMs, dev);
      if (live != null) {
        await dev?.put(inboxCounterKey(me), live);
      }
      return items;
    } on Object {
      if (rethrowOnError) rethrow;
      return _readInboxCache(me);
    }
  }

  /// Posts one broadcast notice to `notices/{campus}` in a single atomic batch
  /// with its `audit/{auditId}` entry and `bumpPath(..., Paths.notices)`.
  Future<String> post(
    String campus, {
    required String title,
    required String body,
    required String dept,
    NoticeKind kind = NoticeKind.news,
    NoticePriority prio = NoticePriority.normal,
    List<NoticeButton> buttons = const [],
    int days = 30,
    String? key,
  }) async {
    final cleanTitle = title.trim();
    final cleanBody = body.trim();
    if (cleanTitle.isEmpty || cleanTitle.length > noticeTitleMax) {
      throw ArgumentError.value(title, 'title', 'must be 1..$noticeTitleMax chars');
    }
    if (cleanBody.length > noticeBodyMax) {
      throw ArgumentError.value(body, 'body', 'must be <= $noticeBodyMax chars');
    }
    if (kind == NoticeKind.request) {
      throw ArgumentError.value(kind, 'kind', 'broadcast notices cannot be request');
    }
    if (dept != 'all' && !noticeDeptRe.hasMatch(dept)) {
      throw ArgumentError.value(dept, 'dept', 'invalid department key');
    }
    if (days < 1 || days > noticeMaxDays) {
      throw ArgumentError.value(days, 'days', 'must be 1..$noticeMaxDays');
    }
    final k = key ?? newNoticeKey();
    if (!noticeKeyRe.hasMatch(k)) {
      throw ArgumentError.value(k, 'key', 'must match ${noticeKeyRe.pattern}');
    }
    final safeBtns = _validateButtons(buttons);
    final ref = _db.collection('notices').doc(campus);
    final snap = await ref.get();
    final items = Map<String, Object?>.from(
      (snap.data()?['items'] as Map?)?.cast<String, Object?>() ?? const {},
    );
    if (items.containsKey(k)) {
      throw StateError('notice key $k already exists');
    }
    if (items.length >= noticeMaxItems) {
      throw StateError('notices/$campus already has $noticeMaxItems items');
    }
    final until = Timestamp.fromDate(
      _now().toUtc().add(Duration(days: days)),
    );
    items[k] = <String, Object?>{
      'title': cleanTitle,
      'body': cleanBody,
      'dept': dept,
      'kind': kind.name,
      if (prio != NoticePriority.normal) 'prio': prio.name,
      if (safeBtns.isNotEmpty) 'btn': [for (final x in safeBtns) x.toMap()],
      'by': {'email': me, 'name': myName},
      'at': FieldValue.serverTimestamp(),
      'until': until,
    };

    final b = _db.batch();
    final auditId = _logAudit(
      b,
      path: 'notices/$campus',
      summary: 'Posted notice: $cleanTitle',
      campus: campus,
      after: {'k': k, 'dept': dept},
    );
    b.set(ref, {'items': items, 'k': k, 'auditId': auditId});
    bumpPath(b, _db, campus, Paths.notices);
    await b.commit();
    LiveHeads.poke(Paths.notices);
    await _cacheBox?.delete(_broadcastKey(campus));
    return k;
  }

  /// Removes broadcast notice [key] from `notices/{campus}` in a single atomic
  /// batch with its `audit/{auditId}` entry and `bumpPath(..., Paths.notices)`.
  Future<void> remove(String campus, String key) async {
    final ref = _db.collection('notices').doc(campus);
    final snap = await ref.get();
    final items = Map<String, Object?>.from(
      (snap.data()?['items'] as Map?)?.cast<String, Object?>() ?? const {},
    );
    if (!items.containsKey(key)) return;
    items.remove(key);

    final b = _db.batch();
    final auditId = _logAudit(
      b,
      path: 'notices/$campus',
      summary: 'Removed notice $key',
      campus: campus,
      before: {'k': key},
    );
    b.set(ref, {'items': items, 'k': key, 'auditId': auditId});
    bumpPath(b, _db, campus, Paths.notices);
    await b.commit();
    LiveHeads.poke(Paths.notices);
    await _cacheBox?.delete(_broadcastKey(campus));
  }

  /// Stages a `kind: 'request'` document at `inbox/{to}/items/{auditId}` inside
  /// an existing decision batch [b], matching `17_notices.rules` (`inboxOk`,
  /// `decidedFor`, `revokeEntryMine`).
  ///
  /// Call `LiveHeads.pokeInbox(to)` after [b.commit()] succeeds.
  static void stageToUser(
    WriteBatch b,
    FirebaseFirestore db, {
    required String to,
    required String auditId,
    required String ref,
    required String title,
    required String body,
    required String byEmail,
    required String byName,
    NoticePriority prio = NoticePriority.normal,
    List<NoticeButton> buttons = const [],
    int days = 30,
    DateTime? now,
  }) {
    if (!noticeInboxIdRe.hasMatch(auditId)) {
      throw ArgumentError.value(auditId, 'auditId', 'invalid inbox item id');
    }
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty || cleanTitle.length > noticeTitleMax) {
      throw ArgumentError.value(title, 'title', 'must be 1..$noticeTitleMax chars');
    }
    final trimmedBody = body.trim();
    final cleanBody =
        trimmedBody.length > noticeBodyMax
            ? trimmedBody.substring(0, noticeBodyMax)
            : trimmedBody;
    final clampedDays = days.clamp(1, noticeMaxDays);
    final safeBtns = _validateButtons(buttons);
    final until = Timestamp.fromDate(
      (now ?? DateTime.now()).toUtc().add(Duration(days: clampedDays)),
    );
    b.set(
      db.collection('inbox').doc(to).collection('items').doc(auditId),
      <String, Object?>{
        'title': cleanTitle,
        'body': cleanBody,
        'kind': NoticeKind.request.name,
        'ref': ref,
        if (prio != NoticePriority.normal) 'prio': prio.name,
        if (safeBtns.isNotEmpty) 'btn': [for (final x in safeBtns) x.toMap()],
        'by': {'email': byEmail, 'name': byName},
        'at': FieldValue.serverTimestamp(),
        'until': until,
      },
    );
  }

  String _logAudit(
    WriteBatch b, {
    required String path,
    required String summary,
    required String campus,
    Object? before,
    Object? after,
  }) {
    final r = roles;
    if (r != null) {
      return r.logInto(
        b,
        path: path,
        summary: summary,
        campus: campus,
        before: before,
        after: after,
      );
    }
    final ref = _db.collection('audit').doc();
    b.set(ref, {
      'actor': {'email': me, 'name': myName, 'role': 'staff'},
      'action': summary,
      'summary': summary,
      'path': path,
      'campus': campus,
      'before': before,
      'after': after,
      'at': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  static List<NoticeButton> _validateButtons(List<NoticeButton> buttons) {
    final out = <NoticeButton>[];
    for (final btn in buttons) {
      final safe = safeNoticeButton(btn);
      if (safe != null) out.add(safe);
      if (out.length >= noticeMaxButtons) break;
    }
    return out;
  }

  static List<NoticeItem> _parseBroadcastDoc(
    String campus,
    Map<String, dynamic> doc,
  ) {
    final rawItems = doc['items'];
    if (rawItems is! Map) return const [];
    return [
      for (final e in rawItems.entries)
        if (NoticeItem.fromMap(
              '${e.key}',
              e.value,
              fromInbox: false,
              campus: campus,
            )
            case final n?)
          n,
    ]..sort(_newestFirst);
  }

  static int _newestFirst(NoticeItem a, NoticeItem b) {
    final aMs = a.at?.millisecondsSinceEpoch ?? -1;
    final bMs = b.at?.millisecondsSinceEpoch ?? -1;
    if (aMs != bMs) return bMs.compareTo(aMs);
    return a.id.compareTo(b.id);
  }

  _BroadcastCache? _readBroadcastCache(String campus) {
    final raw = _cacheBox?.get(_broadcastKey(campus));
    if (raw is! String) return null;
    try {
      final m = jsonDecode(raw) as Map;
      final itemsRaw = m['items'] as List? ?? const [];
      final items = <NoticeItem>[];
      for (final e in itemsRaw) {
        if (e is Map && e['id'] is String) {
          final n = NoticeItem.fromMap(
            e['id'] as String,
            e['data'],
            fromInbox: false,
            campus: campus,
          );
          if (n != null) items.add(n);
        }
      }
      return (
        items: items,
        ver: m['ver'] as String?,
        etag: m['etag'] as String?,
        atMs: (m['at'] as num?)?.toInt() ?? 0,
      );
    } on Object {
      return null;
    }
  }

  Future<void> _writeBroadcastCache(
    String campus,
    List<NoticeItem> items, {
    String? ver,
    String? etag,
    required int atMs,
  }) async {
    await _cacheBox?.put(
      _broadcastKey(campus),
      jsonEncode({
        'ver': ver,
        'etag': etag,
        'at': atMs,
        'items': [
          for (final n in items) {'id': n.id, 'data': n.toMap()},
        ],
      }),
    );
  }

  List<NoticeItem> _readInboxCache(String email) {
    final raw = _cacheBox?.get(_inboxKey(email));
    if (raw is! String) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return [
        for (final e in list)
          if (e is Map && e['id'] is String)
            if (NoticeItem.fromMap(e['id'] as String, e['data'], fromInbox: true)
                case final n?)
              n,
      ];
    } on Object {
      return const [];
    }
  }

  Future<void> _writeInboxCache(String email, List<NoticeItem> items) async {
    await _cacheBox?.put(
      _inboxKey(email),
      jsonEncode([
        for (final n in items) {'id': n.id, 'data': n.toMap()},
      ]),
    );
  }
}

typedef _BroadcastCache =
    ({List<NoticeItem> items, String? ver, String? etag, int atMs});
