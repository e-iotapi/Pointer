part of 'role_store.dart';

/// The audit log (moved out of `role_store.dart`).
mixin RoleStoreAudit on RoleStoreBase {
  // ---- Audit ---------------------------------------------------------------

  /// Adds the audit entry for [path] to [b]; returns its id for the shared
  /// document's `auditId`. Every shared write goes through here (§4).
  String logInto(
    WriteBatch b, {
    required String path,
    required String summary,
    required String campus,
    String? course,
    Object? before,
    Object? after,
    String? uploadId,
    String? auditId,
  }) {
    final ref = db.collection('audit').doc(auditId);
    final acting = actingAs?.call();
    b.set(ref, {
      'actor': {'email': me, 'name': myName, 'role': acting?.role ?? 'owner'},
      if (acting?.viewingAs case final v?) 'viewingAs': v,
      'action': summary,
      'summary': summary,
      'path': path,
      'campus': campus,
      if (course != null) 'course': course,
      'before': before,
      'after': after,
      if (uploadId != null) 'uploadId': uploadId,
      'at': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  /// Like [logInto], for a contributor's submission or an approver's decision
  /// about one: it goes to `contributorLog/` while [contribLogOn], so these
  /// writes stay out of the main audit log. [dept] and [subject] (the
  /// contributor's address) tie the entry to who reads it.
  String logContrib(
    WriteBatch b, {
    required String path,
    required String summary,
    required String campus,
    required String dept,
    required String subject,
    String? subjectName,
    String? course,
    Object? before,
    Object? after,
  }) {
    if (!contribLogOn) {
      return logInto(
        b,
        path: path,
        summary: summary,
        campus: campus,
        course: course,
        before: before,
        after: after,
      );
    }
    final ref = db.collection('contributorLog').doc();
    final acting = actingAs?.call();
    b.set(ref, {
      'actor': {'email': me, 'name': myName, 'role': acting?.role ?? 'owner'},
      if (acting?.viewingAs case final v?) 'viewingAs': v,
      'action': summary,
      'summary': summary,
      'path': path,
      'campus': campus,
      'dept': dept,
      'subject': subject,
      if (subjectName != null && subjectName.isNotEmpty)
        'subjectName': subjectName,
      'at': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  /// Reads the newest [limit] audit entries, optionally for one [campus],
  /// [actor] or [course].
  ///
  /// Costs up to [limit] reads.
  Future<List<AuditEntry>> audit({
    String? campus,
    String? actor,
    String? course,
    int limit = 50,
  }) => cacheFirst<List<AuditEntry>>(
    key: RoleStore._auditKey(campus, actor, course, limit),
    maxAge: adminMaxAge,
    fetch: () async {
      Query<Map<String, dynamic>> q = db.collection('audit');
      if (campus != null) q = q.where('campus', whereIn: [campus, 'all']);
      if (actor != null) q = q.where('actor.email', isEqualTo: actor);
      if (course != null) q = q.where('course', isEqualTo: course);
      final r = await q.orderBy('at', descending: true).limit(limit).get();
      return oneRowPerApproval([
        for (final d in r.docs) AuditEntry.fromMap(d.data()),
      ]);
    },
    encode: (l) => [for (final e in l) e.toMap()],
    decode: RoleStore._decodeAudit,
  );

  /// The saved [audit], read synchronously; null when none is saved.
  List<AuditEntry>? peekAudit({
    String? campus,
    String? actor,
    String? course,
    int limit = 50,
  }) => peekCache(
    RoleStore._auditKey(campus, actor, course, limit),
    RoleStore._decodeAudit,
  );
}
