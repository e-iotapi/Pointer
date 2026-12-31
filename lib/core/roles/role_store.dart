/// Reads and writes for people, owners, grants, the staff index, the audit log
/// and config (docs/topics/03_roles_and_rules.md). Every shared write goes out in one batch
/// with its audit entry; firestore.rules refuses it otherwise.
library;

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/heads/paths.dart';
import 'package:cgpa_calculator/core/live/live_heads.dart';
import 'package:cgpa_calculator/core/models/programmes.dart' show Campus;
import 'package:cgpa_calculator/core/perf/perf.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/course_claim.dart';
import 'package:cgpa_calculator/core/roles/role_defs.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/timings.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

part 'role_store_audit.dart';
part 'role_store_defs.dart';
part 'role_store_owners.dart';
part 'role_store_succession.dart';

/// Whether contributor writes go to `contributorLog/` (the rules accept both
/// shapes; the owner deploys them first). Set with
/// `--dart-define=POINTER_CONTRIB_LOG=true`; a variable so tests can flip it.
bool contribLogOn = const bool.fromEnvironment('POINTER_CONTRIB_LOG');

/// One line of `audit/`.
class AuditEntry {
  const AuditEntry({
    required this.actorEmail,
    required this.actorName,
    required this.actorRole,
    required this.summary,
    required this.path,
    required this.campus,
    this.course,
    this.before,
    this.after,
    this.at,
  });

  /// Who acted, in what role, and a one-line description of the change.
  final String actorEmail, actorName, actorRole, summary, path, campus;

  /// The course the change concerns, if any.
  final String? course;

  /// The changed document's data before and after the write.
  final Object? before, after;

  /// When the entry was written.
  final DateTime? at;

  /// JSON-safe, for `cacheFirst`: [fromMap] reads it back.
  Map<String, dynamic> toMap() => {
    'actor': {'email': actorEmail, 'name': actorName, 'role': actorRole},
    'summary': summary,
    'path': path,
    'campus': campus,
    'course': course,
    'before': _safe(before),
    'after': _safe(after),
    'at': at?.millisecondsSinceEpoch,
  };

  /// Timestamps as millis, so the value caches as JSON.
  static Object? _safe(Object? v) => switch (v) {
    Timestamp t => t.millisecondsSinceEpoch,
    Map m => {for (final e in m.entries) '${e.key}': _safe(e.value)},
    List l => [for (final x in l) _safe(x)],
    _ => v,
  };

  /// Reads an audit document's data.
  static AuditEntry fromMap(Map<String, dynamic> m) {
    final a = m['actor'] as Map? ?? const {};
    return AuditEntry(
      actorEmail: a['email'] as String? ?? '',
      actorName: a['name'] as String? ?? '',
      actorRole: a['role'] as String? ?? '',
      summary: m['summary'] as String? ?? m['action'] as String? ?? '',
      path: m['path'] as String? ?? '',
      campus: m['campus'] as String? ?? '',
      course: m['course'] as String?,
      before: m['before'],
      after: m['after'],
      at: asDate(m['at']),
    );
  }
}

/// An approval writes two rows, one per document (the rules want one audit
/// entry per path): "Approved X as contributor" on the request and
/// "Appointed X contributor" on the grant. The log shows the first.
List<AuditEntry> oneRowPerApproval(List<AuditEntry> rows) {
  String who(String p) => p.substring(p.lastIndexOf('|') + 1);
  bool twin(AuditEntry a, AuditEntry b) =>
      a.path.startsWith('contributorRequests/') &&
      a.summary.startsWith('Approved ') &&
      a.summary.endsWith(' as contributor') &&
      b.path.startsWith('grants/contributor|') &&
      b.summary.startsWith('Appointed ') &&
      b.summary.endsWith(' contributor') &&
      a.actorEmail == b.actorEmail &&
      a.campus == b.campus &&
      a.at != null &&
      b.at != null &&
      a.at!.millisecondsSinceEpoch == b.at!.millisecondsSinceEpoch &&
      who(a.path) == who(b.path);
  return [
    for (final b in rows)
      if (!rows.any((a) => twin(a, b))) b,
  ];
}

/// [campus]'s marker of [path] as a cache version; null (so the cache's
/// `maxAge` decides) when there is no campus, no head or no marker yet.
Future<String?> markerOf(
  FirebaseFirestore db,
  String? campus,
  String path,
) async =>
    campus == null
        ? null
        : (await headFor(campus, db: db))?.version(path)?.toString();

/// `config/grantTerms`, in days (§4).
typedef GrantTerms = ({int crDays, int presidentDays, int adminDays});

/// The terms used until `config/grantTerms` exists.
const defaultTerms = (crDays: 183, presidentDays: 365, adminDays: 730);

/// The grant length in days for role [r] under terms [t].
int termDays(GrantTerms t, GrantRole r) => switch (r) {
  GrantRole.admin => t.adminDays,
  GrantRole.dept => t.presidentDays,
  GrantRole.course => t.crDays,
  GrantRole.contributor => 36500, // until revoked (ContributorStore)
  GrantRole.custom => 183, // the role's own termDays decides (B9)
};

/// `config/public` (§10.5).
typedef PublicContact =
    ({String name, String method, String target, bool enabled});

/// Reads and writes grants, owners, terms and the audit log as [me].
///
/// Every write goes in a batch with its audit entry.
/// The connection and the acting person (see [RoleStore]).
abstract class RoleStoreBase {
  RoleStoreBase(
    this.db, {
    required String me,
    required this.myName,
    this.actingAs,
  }) : me = me.toLowerCase();

  /// The Firestore instance written to.
  final FirebaseFirestore db;

  /// The acting person's lower-cased address and display name.
  final String me, myName;

  /// The role the audit entry names ("owner", "president"…), and, under Open
  /// as, what the owner was viewing as (§16.3 fix 1).
  /// Who the actor is acting as when an entry is written (Switch role, Open
  /// as).
  final ({String role, String? viewingAs}) Function()? actingAs;
}

class RoleStore extends RoleStoreBase
    with RoleStoreAudit, RoleStoreDefs, RoleStoreSuccession, RoleStoreOwners {
  RoleStore(
    super.db, {
    required super.me,
    required super.myName,
    super.actingAs,
  });

  static String _auditKey(
    String? campus,
    String? actor,
    String? course,
    int n,
  ) => 'audit|${campus ?? '*'}|${actor ?? '*'}|${course ?? '*'}|$n';

  static List<AuditEntry> _decodeAudit(Object? o) => oneRowPerApproval([
    for (final m in o as List) AuditEntry.fromMap((m as Map).cast()),
  ]);

  static GrantTerms _decodeTerms(Object? o) {
    final m = o as Map;
    return (
      crDays: m['crDays'] as int,
      presidentDays: m['presidentDays'] as int,
      adminDays: m['adminDays'] as int,
    );
  }

  static Map<String, int> _termsMap(GrantTerms t) => {
    'crDays': t.crDays,
    'presidentDays': t.presidentDays,
    'adminDays': t.adminDays,
  };

  /// [d] as JSON-safe data, for the device cache.
  static Object? encodeDefs(RoleDefs d) => {
    for (final r in d.byId.values)
      r.id: {
        'name': r.name,
        'caps': [for (final c in r.caps) c.key],
        'termDays': r.termDays,
        'campus': r.campus,
        'dept': r.dept,
        if (r.noticeDepts.isNotEmpty) 'noticeDepts': r.noticeDepts,
        'builtin': r.builtin,
      },
  };

  /// Reads [encodeDefs] back.
  static RoleDefs decodeDefs(Object? o) {
    final m = (o as Map).cast<String, dynamic>();
    Map<String, dynamic> of(String id) =>
        (m[id] as Map).cast<String, dynamic>();
    return RoleDefs.fromDocs(
      {for (final id in builtinRoleKeys) id: of(id)},
      {
        for (final e in m.entries)
          if ((e.value as Map)['builtin'] != true) e.key: of(e.key),
      },
    );
  }

  static Map<String, Object?> _grantSummary(Grant g) => {
    'active': g.active,
    'expiresAt': g.expiresAt.toIso8601String(),
  };

  // ---- Succession (§13.4) ---------------------------------------------------

  /// How long both presidents hold the department.
  static const overlap = Duration(days: 20);

  /// The outgoing expiry: never later than the one already held, so a
  /// handover cannot extend a term. [clockSlack] short, for clock drift.
  static DateTime outgoingExpiry(Grant mine, DateTime now) {
    final end = now.add(overlap - clockSlack);
    return end.isBefore(mine.expiresAt) ? end : mine.expiresAt;
  }

  /// Why [email] cannot succeed [mine], or null when they can.
  static String? successorProblem(Grant mine, String email) {
    final a = email.trim().toLowerCase();
    if (mine.handedTo != null) {
      return 'A handover to ${mine.handedTo} is already running.';
    }
    if (!isStudentAddress(a)) return 'Enter a BITS student address.';
    if (a == mine.email) return 'That is you.';
    if (campusOfAddress(a) != mine.campus) {
      return 'A successor must be on ${campusName(mine.campus)}.';
    }
    return null;
  }

  static String _day(DateTime d) => '${d.day}/${d.month}/${d.year}';

  static List<Grant> _decodeRoster(Object? o) => [
    for (final m in o as List)
      if (Grant.tryFromMap((m as Map).cast()) case final g?) g,
  ];

  static List<Map<String, dynamic>> _decodeOwners(Object? o) => [
    for (final m in o as List) Map<String, dynamic>.from(m as Map),
  ];
}
