import 'dart:async';
import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/heads/paths.dart';
import 'package:cgpa_calculator/core/live/live_heads.dart';
import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cgpa_calculator/core/notices/notice_store.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/store_error.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// Where a contributor request stands.
enum RequestStatus { pending, approved, declined, withdrawn }

/// `contributorRequests/<campus>|<dept>|<email>`.
class ContributorRequest {
  const ContributorRequest({
    required this.email,
    required this.name,
    required this.campus,
    required this.dept,
    required this.status,
    required this.createdAt,
    this.reason,
    this.decidedBy,
  });

  /// The applicant's address and name, their campus and department keys.
  final String email, name, campus, dept;

  /// Where the request stands.
  final RequestStatus status;

  /// When it was made (epoch ms).
  final int createdAt;

  /// The decline reason and who decided, when decided.
  final String? reason, decidedBy;

  /// The document id.
  String get id => '$campus|$dept|$email';

  /// JSON-safe, for the cache.
  Map<String, dynamic> toMap() => {
    'email': email,
    'name': name,
    'campus': campus,
    'dept': dept,
    'status': status.name,
    'createdAt': createdAt,
    'reason': reason,
    'decidedBy': decidedBy,
  };

  /// Reads a request document or [toMap].
  static ContributorRequest fromMap(Map m) => ContributorRequest(
    email: m['email'] as String,
    name: m['name'] as String? ?? '',
    campus: m['campus'] as String,
    dept: m['dept'] as String,
    status: RequestStatus.values.firstWhere(
      (s) => s.name == m['status'],
      orElse: () => RequestStatus.pending,
    ),
    createdAt: asDate(m['createdAt'])?.millisecondsSinceEpoch ?? 0,
    reason: m['reason'] as String?,
    decidedBy: m['decidedBy'] as String?,
  );
}

/// How many contributor-log entries one Activity read fetches at most.
const activityCap = 50;

/// One line of `contributorLog/`: a contributor's submission or an
/// approver's decision about them.
class ContribLogEntry {
  const ContribLogEntry({
    required this.subject,
    required this.subjectName,
    required this.actorName,
    required this.summary,
    required this.at,
  });

  /// The contributor's address and name (the name may be empty).
  final String subject, subjectName;

  /// Who wrote the entry, and what was done.
  final String actorName, summary;

  /// When (epoch ms).
  final int at;

  /// JSON-safe, for the cache.
  Map<String, dynamic> toMap() => {
    'subject': subject,
    'subjectName': subjectName,
    'actorName': actorName,
    'summary': summary,
    'at': at,
  };

  /// Reads a log document or [toMap].
  static ContribLogEntry fromMap(Map m) => ContribLogEntry(
    subject: m['subject'] as String? ?? '',
    subjectName: m['subjectName'] as String? ?? '',
    actorName:
        m['actorName'] as String? ??
        (m['actor'] as Map?)?['name'] as String? ??
        '',
    summary: m['summary'] as String? ?? '',
    at: asDate(m['at'])?.millisecondsSinceEpoch ?? 0,
  );
}

/// What the signed-in student is, as a contributor.
class MyContributor {
  const MyContributor({
    required this.isContributor,
    this.username,
    this.points = 0,
    this.request,
  });

  /// Whether a live contributor grant is held.
  final bool isContributor;

  /// The claimed username, if any, and the points earned.
  final String? username;
  final int points;

  /// The latest request, when it was loaded.
  final ContributorRequest? request;

  /// JSON-safe, for the cache.
  Map<String, dynamic> toMap() => {
    'c': isContributor,
    'u': username,
    'p': points,
  };

  /// Reads [toMap].
  static MyContributor fromMap(Object? o) {
    final m = o as Map;
    return MyContributor(
      isContributor: m['c'] as bool? ?? false,
      username: m['u'] as String?,
      points: (m['p'] as num?)?.toInt() ?? 0,
    );
  }
}

/// A contributor-store refusal ("exists": already pending or approved;
/// "badName": not a valid username).
class ContribError extends StoreError {
  const ContribError(super.code);
}

/// The username is already claimed on this campus.
class UsernameTaken extends StoreError {
  const UsernameTaken() : super('taken');
}

final _username = RegExp(r'^[a-z0-9_]{3,20}$');

/// Whether [s] (trimmed, lower-cased) is a valid username.
bool validUsername(String s) => _username.hasMatch(s.trim().toLowerCase());

/// The no-expiry sentinel stored on a contributor grant ("until revoked").
final contributorUntil = DateTime.utc(2100);

/// Contributor requests, grants and usernames (docs/topics/03_roles_and_rules.md).
class ContributorStore {
  ContributorStore(this.roles);

  /// The store whose identity and audit log the writes use.
  final RoleStore roles;

  FirebaseFirestore get _db => roles.db;

  DocumentReference<Map<String, dynamic>> _request(
    String campus,
    String dept,
    String email,
  ) => _db.collection('contributorRequests').doc('$campus|$dept|$email');

  static Object? _enc(ContributorRequest? r) => r?.toMap();
  static ContributorRequest? _dec(Object? o) =>
      o == null ? null : ContributorRequest.fromMap(o as Map);

  /// My request in [dept], or null.
  Future<ContributorRequest?> myRequest(String campus, String dept) async =>
      cacheFirst<ContributorRequest?>(
        key: 'cr|${roles.me}',
        maxAge: const Duration(minutes: 5),
        version: await markerOf(_db, campus, Paths.contribRequests(dept)),
        fetch: () async {
          final d = await _request(campus, dept, roles.me).get();
          return d.data() == null ? null : ContributorRequest.fromMap(d.data()!);
        },
        encode: _enc,
        decode: _dec,
      );

  /// The saved [myRequest], read synchronously.
  ContributorRequest? peekMyRequest(String email) =>
      peekCache<ContributorRequest?>('cr|$email', _dec);

  /// Applies for [dept] (the student's branch department). Throws
  /// `ContribError('exists')` while a request is pending or approved.
  Future<void> apply(String campus, String dept) async {
    final b = _db.batch();
    await _stageApply(b, campus, dept);
    await b.commit();
    await _changed(dept);
  }

  /// Adds my request for [dept] to [b]. Throws `ContribError('exists')`
  /// while one is pending or approved.
  Future<void> _stageApply(WriteBatch b, String campus, String dept) async {
    final ref = _request(campus, dept, roles.me);
    final old = (await ref.get()).data()?['status'];
    if (old == 'pending' || old == 'approved') throw const ContribError('exists');
    b.set(ref, {
      'name': roles.myName,
      'email': roles.me,
      'campus': campus,
      'dept': dept,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
    bumpPath(b, _db, campus, Paths.contribRequests(dept));
  }

  /// Withdraws my pending request.
  Future<void> withdraw(ContributorRequest r) async {
    final b = _db.batch();
    b.update(_request(r.campus, r.dept, r.email), {'status': 'withdrawn'});
    bumpPath(b, _db, r.campus, Paths.contribRequests(r.dept));
    await b.commit();
    await _changed(r.dept);
  }

  /// The username each of [emails] claimed (empty when none, or when it is
  /// not readable): one read of `contributors/{email}` each; a name is kept a day.
  Future<Map<String, String>> usernames(Iterable<String> emails) async => {
    for (final e in emails.toSet())
      e: await _username1(e),
  };

  /// One [usernames] entry. A refused read gives '' and is not cached.
  Future<String> _username1(String e) async {
    try {
      final u = await cacheFirst<String>(
        key: 'uname|$e',
        maxAge: const Duration(hours: 24),
        fetch: () async {
          final d = await _db.collection('contributors').doc(e).get();
          return d.data()?['username'] as String? ?? '';
        },
        encode: (v) => v,
        decode: (o) => o as String? ?? '',
      );
      // Only a claimed name is kept: an applicant may claim one a minute later.
      if (u.isEmpty) unawaited(forget('uname|$e')); // the disk delete need not hold the load
      return u;
    } on FirebaseException {
      return '';
    }
  }

  /// The saved [usernames], read synchronously (empty where not saved).
  Map<String, String> peekUsernames(Iterable<String> emails) => {
    for (final e in emails.toSet())
      e: peekCache<String>('uname|$e', (o) => o as String? ?? '') ?? '',
  };

  /// Pending requests for [dept] (approvers only).
  Future<List<ContributorRequest>> requests(String campus, String dept) async =>
      cacheFirst<List<ContributorRequest>>(
        key: 'crq|$campus|$dept',
        maxAge: const Duration(minutes: 5),
        version: await markerOf(_db, campus, Paths.contribRequests(dept)),
        fetch: () async {
          final q =
              await _db
                  .collection('contributorRequests')
                  .where('campus', isEqualTo: campus)
                  .where('dept', isEqualTo: dept)
                  .where('status', isEqualTo: 'pending')
                  .get();
          return [for (final d in q.docs) ContributorRequest.fromMap(d.data())]
            ..sort((a, b) => a.createdAt - b.createdAt);
        },
        encode: (l) => [for (final r in l) r.toMap()],
        decode: _decodeAll,
      );

  static List<ContributorRequest> _decodeAll(Object? o) => [
    for (final m in o as List) ContributorRequest.fromMap(m as Map),
  ];

  /// The saved [requests], read synchronously.
  List<ContributorRequest>? peekRequests(String campus, String dept) =>
      peekCache('crq|$campus|$dept', _decodeAll);

  /// The newest [activityCap] contributor-log entries of [dept] on [campus]
  /// (approvers only): one query of at most [activityCap] reads, kept until
  /// a marker the entries ride on moves (a submission moves `pending`, a
  /// decision `contributorRequests` or `grants`) or ten minutes pass.
  Future<List<ContribLogEntry>> activity(String campus, String dept) async {
    final marks = [
      for (final p in [
        Paths.pending(dept),
        Paths.contribRequests(dept),
        Paths.grants,
      ])
        await markerOf(_db, campus, p),
    ];
    final v = marks.contains(null) ? null : marks.join('|');
    return cacheFirst<List<ContribLogEntry>>(
      key: 'clog|$campus|$dept',
      maxAge: const Duration(minutes: 10),
      version: v,
      fetch: () async {
        final q =
            await _db
                .collection('contributorLog')
                .where('campus', isEqualTo: campus)
                .where('dept', isEqualTo: dept)
                .orderBy('at', descending: true)
                .limit(activityCap)
                .get();
        return [for (final d in q.docs) ContribLogEntry.fromMap(d.data())];
      },
      encode: (l) => [for (final e in l) e.toMap()],
      decode: _decodeLog,
    );
  }

  static List<ContribLogEntry> _decodeLog(Object? o) => [
    for (final m in o as List) ContribLogEntry.fromMap(m as Map),
  ];

  /// The saved [activity], read synchronously.
  List<ContribLogEntry>? peekActivity(String campus, String dept) =>
      peekCache('clog|$campus|$dept', _decodeLog);

  Future<void> _changed(String dept) async {
    LiveHeads.poke(Paths.contribRequests(dept));
    await forget('cr|');
    await forget('crq|');
  }

  /// Approves [r]: the request and the grant (campus-wide, until revoked),
  /// with their audit entries, in one batch.
  Future<void> approve(ContributorRequest r) async {
    final name = await roles.personName(r.email) ?? r.name;
    final b = _db.batch();
    final audit = roles.logContrib(
      b,
      path: 'contributorRequests/${r.id}',
      summary: 'Approved $name as contributor',
      campus: r.campus,
      dept: r.dept,
      subject: r.email,
      subjectName: name,
    );
    b.update(_request(r.campus, r.dept, r.email), {
      'status': 'approved',
      'decidedBy': roles.me,
      'decidedAt': FieldValue.serverTimestamp(),
      'auditId': audit,
    });
    final id = grantId(GrantRole.contributor, r.campus, r.campus, r.email);
    final gAudit = roles.logContrib(
      b,
      path: 'grants/$id',
      summary: 'Appointed $name contributor',
      campus: r.campus,
      dept: r.dept,
      subject: r.email,
      subjectName: name,
      after: {'active': true},
    );
    b.set(_db.collection('grants').doc(id), {
      'role': GrantRole.contributor.key,
      'email': r.email,
      'name': name,
      'campus': r.campus,
      'scope': r.campus,
      'dept': r.dept,
      'active': true,
      'expiresAt': Timestamp.fromDate(contributorUntil),
      'grantedBy': {'email': roles.me, 'name': roles.myName},
      'grantedAt': FieldValue.serverTimestamp(),
      'auditId': gAudit,
    });
    bumpPath(b, _db, r.campus, Paths.contribRequests(r.dept));
    bumpPath(b, _db, r.campus, Paths.grants);
    NoticeStore.stageToUser(
      b,
      _db,
      to: r.email,
      auditId: audit,
      ref: 'contributorRequests/${r.id}',
      title: 'Contributor request approved',
      body: 'Your request for ${r.dept} was approved. You can now add links.',
      byEmail: roles.me,
      byName: roles.myName,
      buttons: const [
        NoticeButton(label: 'Add a link', route: '/more/contribute/add'),
      ],
    );
    await b.commit();
    LiveHeads.poke(Paths.grants);
    LiveHeads.pokeInbox(r.email);
    await _changed(r.dept);
    await forget('roster|');
  }

  /// Trims [reason] and caps it at 200 characters, or returns `null` if blank.
  static String? _cleanReason(String? reason) {
    final t = reason?.trim() ?? '';
    if (t.isEmpty) return null;
    return t.length > 200 ? t.substring(0, 200) : t;
  }

  /// Declines [r], with an optional [reason] (200 characters at most).
  Future<void> decline(ContributorRequest r, {String? reason}) async {
    final cleanReason = _cleanReason(reason);
    final b = _db.batch();
    final audit = roles.logContrib(
      b,
      path: 'contributorRequests/${r.id}',
      summary: 'Declined ${r.name} as contributor',
      campus: r.campus,
      dept: r.dept,
      subject: r.email,
      subjectName: r.name,
    );
    b.update(_request(r.campus, r.dept, r.email), {
      'status': 'declined',
      'decidedBy': roles.me,
      'decidedAt': FieldValue.serverTimestamp(),
      'auditId': audit,
      if (cleanReason != null) 'reason': cleanReason,
    });
    bumpPath(b, _db, r.campus, Paths.contribRequests(r.dept));
    NoticeStore.stageToUser(
      b,
      _db,
      to: r.email,
      auditId: audit,
      ref: 'contributorRequests/${r.id}',
      title: 'Contributor request declined',
      body:
          cleanReason ??
          'Your contributor request for ${r.dept} was declined. '
              'You can apply again anytime.',
      byEmail: roles.me,
      byName: roles.myName,
      buttons: const [
        NoticeButton(label: 'View status', route: '/more/contribute'),
      ],
    );
    await _stageRelease(b, r);
    await b.commit();
    LiveHeads.pokeInbox(r.email);
    await _changed(r.dept);
  }

  /// Gives a declined applicant's username back (#7), in the decline's
  /// batch: only when it was claimed with this request and they never held
  /// the grant. Best effort: a refused read declines without it.
  Future<void> _stageRelease(WriteBatch b, ContributorRequest r) async {
    try {
      final mine = _db.collection('contributors').doc(r.email);
      final c = (await mine.get()).data();
      final u = c?['username'] as String?;
      if (u == null || c?['d'] != r.dept) return;
      final g = grantId(GrantRole.contributor, r.campus, r.campus, r.email);
      if ((await _db.collection('grants').doc(g).get()).exists) return;
      b.update(mine, {'username': FieldValue.delete()});
      b.delete(_db.collection('usernames').doc('${r.campus}|$u'));
    } on FirebaseException {
      return;
    }
  }

  /// Revokes contributor grant [g], with an optional [reason] (200 characters
  /// at most). (No staff entry: it would make the contributor `privileged()`
  /// in the rules.)
  Future<void> revoke(Grant g, {String? reason}) async {
    final cleanReason = _cleanReason(reason);
    final b = _db.batch();
    final audit = roles.logContrib(
      b,
      path: 'grants/${g.id}',
      summary: 'Revoked ${g.name} as contributor',
      campus: g.campus,
      dept: g.dept ?? '',
      subject: g.email,
      subjectName: g.name,
      before: {'active': true},
      after: {'active': false},
    );
    b.update(_db.collection('grants').doc(g.id), {
      'active': false,
      'auditId': audit,
    });
    bumpPath(b, _db, g.campus, Paths.grants);
    // The approved request moves to withdrawn, so the person can apply again.
    final dept = g.dept ?? '';
    final ref = dept.isEmpty ? null : _request(g.campus, dept, g.email);
    final approved = ref != null && (await ref.get()).data()?['status'] == 'approved';
    if (approved) {
      b.update(ref, {
        'status': 'withdrawn',
        if (cleanReason != null) 'reason': cleanReason,
      });
      bumpPath(b, _db, g.campus, Paths.contribRequests(dept));
      NoticeStore.stageToUser(
        b,
        _db,
        to: g.email,
        auditId: audit,
        ref: 'contributorRequests/${ref.id}',
        title: 'Contributor access removed',
        body:
            cleanReason ??
            'Your contributor access for $dept was removed. '
                'You can apply again anytime.',
        byEmail: roles.me,
        byName: roles.myName,
        buttons: const [
          NoticeButton(label: 'View status', route: '/more/contribute'),
        ],
      );
    }
    await b.commit();
    LiveHeads.poke(Paths.grants);
    if (approved) LiveHeads.pokeInbox(g.email);
    await forget('roster|');
    await forget('me-ct|');
    if (approved) await _changed(dept);
  }

  /// Whether I hold a grant, my username and points.
  Future<MyContributor> me(String campus) => cacheFirst<MyContributor>(
    key: 'me-ct|${roles.me}',
    maxAge: const Duration(minutes: 10),
    fetch: () async {
      final g =
          (await _db
                  .collection('grants')
                  .doc(grantId(GrantRole.contributor, campus, campus, roles.me))
                  .get())
              .data();
      final c = (await _db.collection('contributors').doc(roles.me).get()).data();
      return MyContributor(
        isContributor: g != null && Grant.fromMap(g).liveAt(DateTime.now()),
        username: c?['username'] as String?,
        points: (c?['points'] as num?)?.toInt() ?? 0,
      );
    },
    encode: (m) => m.toMap(),
    decode: MyContributor.fromMap,
  );

  /// The saved [me], read synchronously.
  MyContributor? peekMe(String email) =>
      peekCache('me-ct|$email', MyContributor.fromMap);

  /// Claims [name] on [campus]. Throws `ContribError('badName')` or
  /// [UsernameTaken]. Only a contributor (active or revoked) or an applicant
  /// may hold one, so a first claim goes with the request for [applyTo], in
  /// one batch; a decline gives the name back.
  Future<void> claimUsername(
    String campus,
    String name, {
    String? applyTo,
  }) async {
    final n = name.trim().toLowerCase();
    if (!validUsername(n)) throw const ContribError('badName');
    final taken = _db.collection('usernames').doc('$campus|$n');
    try {
      if ((await taken.get()).exists) throw const UsernameTaken();
    } on FirebaseException catch (e) {
      // A claimed name is unreadable to anyone but its owner and the staff;
      // a free one is readable to any BITS account. So a refusal here means
      // taken only for a BITS sign-in.
      if (e.code == 'permission-denied') {
        throw isBitsAddress(roles.me)
            ? const UsernameTaken()
            : const ContribError('notBits');
      }
      rethrow;
    }
    final mine = _db.collection('contributors').doc(roles.me);
    final had = (await mine.get()).data();
    final has = had != null;
    final b = _db.batch();
    if (applyTo != null) await _stageApply(b, campus, applyTo);
    b.set(taken, {
      'email': roles.me,
      'claimedAt': FieldValue.serverTimestamp(),
    });
    final d = {if (applyTo != null) 'd': applyTo};
    if (has) {
      b.update(mine, {'username': n, ...d});
    } else {
      b.set(mine, {'username': n, 'campus': campus, 'points': 0, ...d});
    }
    try {
      await b.commit();
    } on FirebaseException catch (e) {
      // The name was free a moment ago: a refusal now is a race for it, or
      // this account may not claim one (not BITS, another campus, a name
      // already set). Say which, not always "taken".
      if (e.code == 'permission-denied') {
        if (!isBitsAddress(roles.me)) throw const ContribError('notBits');
        if (campusOfAddress(roles.me) != campus) {
          throw const ContribError('campus');
        }
        if (has) throw const ContribError('hasName');
        throw const UsernameTaken();
      }
      rethrow;
    }
    await forget('me-ct|');
    if (applyTo != null) await _changed(applyTo);
    // Staff earn points before they have a name: put them on the board now
    // rather than at their next link. A refusal leaves that to the next link.
    final points = (had?['points'] as num?)?.toInt() ?? 0;
    if (points > 0) {
      final lb = _db.batch();
      lb.set(_db.collection('leaderboard').doc(campus), {
        'p': {n: points},
        'k': n,
      }, SetOptions(merge: true));
      bumpPath(lb, _db, campus, Paths.leaderboard);
      try {
        await lb.commit();
      } on FirebaseException catch (_) {}
    }
  }
}
