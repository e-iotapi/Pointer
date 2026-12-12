part of 'role_store.dart';

/// Handing a grant over, and the roster (moved out of `role_store.dart`).
mixin RoleStoreSuccession on RoleStoreDefs {
  /// Hands [mine] (a presidency) to [email]: their grant starts now, mine
  /// ends at [RoleStore.outgoingExpiry]. Both grants, both staff entries and both
  /// audit entries in one batch. False when nobody by that address has
  /// signed in.
  ///
  /// [secretary] names the next secretary too: their grant ends with the new
  /// president's, and the outgoing secretary's with mine.
  Future<bool> handOver(
    Grant mine,
    String email, {
    String? secretary,
    DateTime? now,
  }) async {
    final address = email.trim().toLowerCase();
    final problem = RoleStore.successorProblem(mine, address);
    if (problem != null) throw StateError(problem);
    final sec = secretary?.trim().toLowerCase();
    if (sec != null) {
      if (RoleStore.successorProblem(mine, sec) case final p?) {
        throw StateError(p);
      }
      if (sec == address) {
        throw StateError('The next secretary cannot be the next president.');
      }
    }
    final name = await personName(address);
    if (name == null) return false;
    final secName = sec == null ? null : await personName(sec);
    if (sec != null && secName == null) return false;
    final at = now ?? DateTime.now();
    final t = await terms();
    final next = Grant(
      role: GrantRole.dept,
      email: address,
      name: name,
      campus: mine.campus,
      scope: mine.scope,
      programme: mine.programme,
      active: true,
      expiresAt: at.add(Duration(days: t.presidentDays)),
    );
    final ends = RoleStore.outgoingExpiry(mine, at);
    final shortened = Grant(
      role: mine.role,
      email: mine.email,
      name: mine.name,
      campus: mine.campus,
      scope: mine.scope,
      programme: mine.programme,
      active: true,
      expiresAt: ends,
    );
    final theirs = await _staff(address);
    final ours = await _staff(mine.email);
    final b = db.batch();
    _grantInto(b, next, theirs, 'Handed ${mine.scope} to $name');
    final id = logInto(
      b,
      path: 'grants/${mine.id}',
      summary:
          'Handing over ${mine.scope} to $name; access ends ${RoleStore._day(ends)}',
      campus: mine.campus,
      before: RoleStore._grantSummary(mine),
      after: RoleStore._grantSummary(shortened),
    );
    b.update(db.collection('grants').doc(mine.id), {
      'expiresAt': Timestamp.fromDate(ends),
      'handedTo': address,
      'expiresBefore': Timestamp.fromDate(mine.expiresAt),
      'auditId': id,
    });
    _staffInto(b, ours, shortened);
    _bumpGrants(b, mine.campus);
    await _relist(b, shortened);
    if (sec != null) {
      for (final old in await _secretaries(mine)) {
        if (!old.expiresAt.isAfter(ends)) continue;
        _grantInto(
          b,
          old.copyWith(expiresAt: ends),
          await _staff(old.email),
          'Secretary term of ${old.name} ends with the handover',
          before: old,
        );
      }
      _grantInto(
        b,
        Grant(
          role: GrantRole.dept,
          email: sec,
          name: secName!,
          campus: mine.campus,
          scope: mine.scope,
          programme: mine.programme,
          active: true,
          expiresAt: next.expiresAt,
          secretary: true,
        ),
        await _staff(sec),
        'Appointed $secName secretary of ${mine.scopeLabel}',
      );
    }
    await b.commit();
    for (final p in [Paths.grants, Paths.staff, Paths.reps]) {
      LiveHeads.poke(p);
    }
    LiveHeads.pokeUser(address);
    await forget('roster|');
    await forget('audit|');
    return true;
  }

  /// Live secretaries of [mine]'s department.
  Future<List<Grant>> _secretaries(Grant mine) async {
    final q =
        await db
            .collection('grants')
            .where('role', isEqualTo: 'dept')
            .where('campus', isEqualTo: mine.campus)
            .where('scope', isEqualTo: mine.scope)
            .where('secretary', isEqualTo: true)
            .where('active', isEqualTo: true)
            .get();
    return [
      for (final d in q.docs)
        if (Grant.tryFromMap(d.data()) case final g?) g,
    ];
  }

  /// Cancels a running handover: the successor's grant is revoked and mine
  /// gets its old expiry back.
  Future<void> cancelHandover(Grant mine) async {
    final to = mine.handedTo!;
    final before = mine.expiresBefore!;
    final d =
        await db
            .collection('grants')
            .doc(grantId(GrantRole.dept, mine.campus, mine.scope, to))
            .get();
    final next = Grant.fromMap(d.data()!);
    final revoked = Grant(
      role: next.role,
      email: next.email,
      name: next.name,
      campus: next.campus,
      scope: next.scope,
      programme: next.programme,
      active: false,
      expiresAt: next.expiresAt,
    );
    final restored = Grant(
      role: mine.role,
      email: mine.email,
      name: mine.name,
      campus: mine.campus,
      scope: mine.scope,
      programme: mine.programme,
      active: true,
      expiresAt: before,
    );
    final theirs = await _staff(to);
    final ours = await _staff(mine.email);
    final b = db.batch();
    _grantInto(
      b,
      revoked,
      theirs,
      'Cancelled the handover of ${mine.scope} to ${next.name}',
      before: next,
    );
    final id = logInto(
      b,
      path: 'grants/${mine.id}',
      summary: 'Kept ${mine.scope}; the handover was cancelled',
      campus: mine.campus,
      before: RoleStore._grantSummary(mine),
      after: RoleStore._grantSummary(restored),
    );
    b.update(db.collection('grants').doc(mine.id), {
      'expiresAt': Timestamp.fromDate(before),
      'handedTo': FieldValue.delete(),
      'expiresBefore': FieldValue.delete(),
      'auditId': id,
    });
    _staffInto(b, ours, restored);
    _bumpGrants(b, mine.campus);
    await _relist(b, restored);
    // ponytail: told apart by expiry — the new secretary ends with the new
    // president, the outgoing one with my shortened term.
    for (final g in await _secretaries(mine)) {
      if (g.expiresAt == next.expiresAt) {
        _grantInto(
          b,
          g.copyWith(active: false),
          await _staff(g.email),
          'Cancelled ${g.name} as secretary with the handover',
          before: g,
        );
      } else if (g.expiresAt == mine.expiresAt) {
        _grantInto(
          b,
          g.copyWith(expiresAt: before),
          await _staff(g.email),
          'Restored ${g.name}\'s secretary term',
          before: g,
        );
      }
    }
    await b.commit();
    for (final p in [Paths.grants, Paths.staff, Paths.reps]) {
      LiveHeads.poke(p);
    }
    LiveHeads.pokeUser(next.email);
    await forget('roster|');
    await forget('audit|');
  }

  /// Keeps the directory's copy of [g]'s expiry in step, so Representatives
  /// shows the handover (§13.5).
  Future<void> _relist(WriteBatch b, Grant g) async {
    final ref = db.collection('directory').doc(g.email);
    final m = (await ref.get()).data();
    if (m == null) return;
    final next = {
      ...m,
      'roles': [
        for (final r in m['roles'] as List? ?? const [])
          if (r is Map && r['role'] == g.role.key && r['scope'] == g.scope)
            {...r, 'until': Timestamp.fromDate(g.expiresAt)}
          else
            r,
      ],
      'updatedAt': FieldValue.serverTimestamp(),
    };
    final campus = m['campus'] as String? ?? g.campus;
    b.set(ref, next);
    bumpPath(b, db, campus, Paths.staff);
    await putRepCopy(b, campus, g.email, next);
  }

  /// Puts [entry] as [email]'s whole listing in `repIndex/{campus}`. Not
  /// `set(merge)`, which keeps fields the entry dropped (the rules want an
  /// exact copy), nor `mergeFields`, which FlutterFire web splits at the
  /// dots in an email.
  Future<void> putRepCopy(
    WriteBatch b,
    String campus,
    String email,
    Map<String, dynamic> entry,
  ) async {
    final ref = db.collection('repIndex').doc(campus);
    var exists = true;
    try {
      exists = (await ref.get()).exists;
    } on FirebaseException {
      // Unreadable (another campus): it exists if anyone is listed there.
    }
    bumpPath(b, db, campus, Paths.reps);
    if (exists) {
      b.update(ref, {
        'k': email,
        FieldPath(['p', email]): entry,
      });
    } else {
      b.set(ref, {
        'k': email,
        'p': {email: entry},
      });
    }
  }

  /// Every grant the reader may see: all of them for owners and admins,
  /// [campus] plus the every-campus ones for a president.
  Future<List<Grant>> roster({String? campus}) async => cacheFirst<List<Grant>>(
    key: 'roster|${campus ?? '*'}',
    maxAge: adminMaxAge,
    // ponytail: the all-campus list (owners, admins) has no single marker.
    version: await markerOf(db, campus, Paths.grants),
    fetch: () async {
      Query<Map<String, dynamic>> q = db.collection('grants');
      if (campus != null) q = q.where('campus', whereIn: [campus, 'all']);
      final r = await q.get();
      return [
        for (final d in r.docs)
          if (Grant.tryFromMap(d.data()) case final g?) g,
      ];
    },
    encode: (l) => [for (final g in l) g.toMap()],
    decode: RoleStore._decodeRoster,
  );

  /// The saved [roster], read synchronously; null when none is saved.
  List<Grant>? peekRoster({String? campus}) =>
      peekCache('roster|${campus ?? '*'}', RoleStore._decodeRoster);
}
