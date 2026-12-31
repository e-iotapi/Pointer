part of 'role_store.dart';

/// People, grant terms, role definitions and grant writes (moved out of `role_store.dart`).
mixin RoleStoreDefs on RoleStoreAudit {
  // ---- People --------------------------------------------------------------

  /// Makes sure `people/{me}` exists, so the person can be appointed
  /// (§16.3 fix 12), and moves `lastSeen` (site analytics). [known]: this
  /// device already recorded them, so only `lastSeen` is written, unread.
  Future<void> recordSignIn({
    required String name,
    required String campus,
    bool known = false,
  }) async {
    final ref = db.collection('people').doc(me);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (known) {
      try {
        await ref.update({'lastSeen': now});
        return;
      } on FirebaseException catch (e) {
        if (e.code != 'not-found') rethrow;
      }
    }
    final d = await ref.get();
    if (d.exists) {
      await ref.update({'lastSeen': now});
      return;
    }
    await ref.set({
      'name': name.isEmpty ? me.split('@').first : name,
      'campus': campus,
      'firstSignIn': now,
      'lastSeen': now,
    });
  }

  /// The name of someone who has signed in, or null: "Can not be found".
  Future<String?> personName(String email) async {
    try {
      final d = await db.collection('people').doc(email.toLowerCase()).get();
      return d.data()?['name'] as String?;
    } on FirebaseException {
      return null;
    }
  }

  // ---- Who I am ------------------------------------------------------------

  // Budget: 2 reads per refresh (P0) — every 6h or on demand (P3.4), not
  // per app open.
  /// Loads the roles [me] holds, dropping expired grants.
  Future<MyRoles> loadMine({DateTime? now}) async {
    var owner = false;
    try {
      final o = await Perf.time(
        'roles.owner',
        () => db.collection('owners').doc(me).get(),
      );
      owner = o.data()?['active'] == true;
    } on FirebaseException {
      owner = false;
    }
    final q = await Perf.time(
      'roles.grants',
      () => db.collection('grants').where('email', isEqualTo: me).get(),
    );
    final at = now ?? DateTime.now();
    final live = [
      for (final d in q.docs)
        if (Grant.tryFromMap(d.data()) case final g? when g.liveAt(at)) g,
    ];
    // Contributor and custom grants are not maintainer roles in [grants]
    // (B7): the first is a student right, the second answers through its role.
    final held = [
      for (final g in live)
        if (g.role != GrantRole.contributor && g.role != GrantRole.custom) g,
    ];
    final custom = live.where((g) => g.role == GrantRole.custom).firstOrNull;
    // The definitions are read when something answers through them, and for
    // an owner, whose screens name every role.
    RoleDefs? defs;
    if (owner || held.isNotEmpty || custom != null) {
      try {
        defs = await roleDefs();
      } on FirebaseException {
        defs = peekRoleDefs();
      }
    }
    return MyRoles(
      email: me,
      owner: owner,
      grants: held,
      contributor: live.any((g) => g.role == GrantRole.contributor),
      defs: defs,
      custom: custom,
    );
  }

  // ---- Grants --------------------------------------------------------------

  /// Reads the grant terms, or [defaultTerms] when unset.
  Future<GrantTerms> terms() async => cacheFirst<GrantTerms>(
    key: 'terms',
    maxAge: adminMaxAge,
    version: await markerOf(db, campusOfAddress(me), Paths.terms),
    fetch: () async {
      final m = (await db.collection('config').doc('grantTerms').get()).data();
      return m == null ? defaultTerms : RoleStore._decodeTerms(m);
    },
    encode: RoleStore._termsMap,
    decode: RoleStore._decodeTerms,
  );

  /// The saved [terms], read synchronously; null when none is saved.
  GrantTerms? peekTerms() => peekCache('terms', RoleStore._decodeTerms);

  /// Writes the grant terms [t] with an audit entry.
  Future<void> saveTerms(GrantTerms t) async {
    final b = db.batch();
    final before = await terms();
    final id = logInto(
      b,
      path: 'config/grantTerms',
      summary:
          'Set grant terms: CR ${t.crDays} days, president '
          '${t.presidentDays}, admin ${t.adminDays}',
      campus: 'all',
      before: RoleStore._termsMap(before),
      after: RoleStore._termsMap(t),
    );
    b.set(db.collection('config').doc('grantTerms'), {
      ...RoleStore._termsMap(t),
      'auditId': id,
    });
    bumpPathOnAllHeads(b, db, Paths.terms);
    await b.commit();
    LiveHeads.poke(Paths.terms);
    await forget('terms');
    await forget('audit|');
  }

  // ---- Role definitions ----------------------------------------------------

  /// Every role definition: `roles/builtin` and the custom roles. One
  /// collection read; [RoleDefs.defaults] fill what is missing.
  Future<RoleDefs> roleDefs() async => cacheFirst<RoleDefs>(
    key: 'roles',
    maxAge: adminMaxAge,
    version: await markerOf(db, 'goa', Paths.roles),
    fetch: () async {
      final q = await db.collection('roles').get();
      final raw = {for (final d in q.docs) d.id: d.data()};
      final builtin = raw.remove('builtin');
      return RoleDefs.fromDocs(builtin, {
        for (final e in raw.entries)
          e.key: {
            for (final k in const [
              'name',
              'caps',
              'termDays',
              'campus',
              'dept',
              'noticeDepts',
            ])
              k: e.value[k],
          },
      });
    },
    encode: RoleStore.encodeDefs,
    decode: RoleStore.decodeDefs,
  );

  /// The saved [roleDefs], read synchronously; null when none is saved.
  RoleDefs? peekRoleDefs() => peekCache('roles', RoleStore.decodeDefs);

  /// A role's moved: every cached copy and the goa marker (the rules count
  /// `roles` on goa's head only).
  Future<void> _rolesMoved() async {
    LiveHeads.poke(Paths.roles);
    await forget('roles');
    await forget('audit|');
  }

  /// The role definitions for the Roles screens, and whether `roles/builtin`
  /// exists yet. Until it does the built-in terms are today's
  /// `config/grantTerms`, so the first save keeps them.
  Future<({RoleDefs defs, bool saved})> rolesForEdit() async {
    final defs = await roleDefs();
    if ((await db.collection('roles').doc('builtin').get()).exists) {
      return (defs: defs, saved: true);
    }
    final t = await terms();
    final days = {
      'admin': t.adminDays,
      'president': t.presidentDays,
      'cr': t.crDays,
    };
    return (
      defs: RoleDefs({
        ...defs.byId,
        for (final e in days.entries)
          e.key: RoleDef(
            id: e.key,
            name: defs[e.key]!.name,
            tag: defs[e.key]!.tag,
            caps: defs[e.key]!.caps,
            termDays: e.value,
            builtin: true,
            fixedReach: defs[e.key]!.fixedReach,
          ),
      }),
      saved: false,
    );
  }

  /// Sets the rows and term of built-in role [id] (owner only). `roles/builtin`
  /// is one document holding all three roles, so the others are written as
  /// they are now.
  Future<void> saveBuiltin(
    String id,
    Set<Capability> caps,
    int termDays,
  ) async {
    final defs = (await rolesForEdit()).defs;
    Map<String, Object?> cell(RoleDef r) => {
      'caps': [for (final c in r.caps) c.key],
      'termDays': r.termDays,
    };
    final before = {for (final k in builtinRoleKeys) k: cell(defs[k]!)};
    final after = {
      ...before,
      id: {
        'caps': [for (final c in caps) c.key],
        'termDays': termDays,
      },
    };
    final b = db.batch();
    final auditId = logInto(
      b,
      path: 'roles/builtin',
      summary: 'Changed the built-in ${defs[id]?.name ?? id} role',
      campus: 'all',
      before: before,
      after: after,
    );
    b.set(db.collection('roles').doc('builtin'), {
      ...after,
      'auditId': auditId,
    });
    bumpPath(b, db, 'goa', Paths.roles);
    // The stable app still reads config/grantTerms: mirror a term change
    // there while both channels run (B12 retires it). Its rules cap CR at
    // 400, president at 800 and admin at 1500 days; a term past those is
    // left out (the rules accept the larger of the two terms anyway).
    final mirror = termDays != (before[id]!['termDays'] as int);
    final was = mirror ? await terms() : null;
    final t =
        was == null
            ? null
            : (
              crDays: id == 'cr' ? termDays : was.crDays,
              presidentDays: id == 'president' ? termDays : was.presidentDays,
              adminDays: id == 'admin' ? termDays : was.adminDays,
            );
    final mirrored =
        t != null &&
        t.crDays <= 400 &&
        t.presidentDays <= 800 &&
        t.adminDays <= 1500;
    if (mirrored) {
      final termsAudit = logInto(
        b,
        path: 'config/grantTerms',
        summary:
            'Set grant terms: CR ${t.crDays} days, president '
            '${t.presidentDays}, admin ${t.adminDays}',
        campus: 'all',
        before: RoleStore._termsMap(was!),
        after: RoleStore._termsMap(t),
      );
      b.set(db.collection('config').doc('grantTerms'), {
        ...RoleStore._termsMap(t),
        'auditId': termsAudit,
      });
      bumpPathOnAllHeads(b, db, Paths.terms);
    }
    await b.commit();
    if (mirrored) {
      LiveHeads.poke(Paths.terms);
      await forget('terms');
    }
    await _rolesMoved();
  }

  /// Creates a custom role, or rewrites [id]; returns its id.
  Future<String> saveCustomRole({
    String? id,
    required String name,
    required Set<Capability> caps,
    required int termDays,
    required String campus,
    required String dept,
    List<String>? noticeDepts,
    bool isOwner = false,
  }) async {
    final ref = db.collection('roles').doc(id);
    final was = id == null ? null : (await ref.get()).data();
    // noticeDepts is the owner's alone (10_roles_config.rules): an owner sets
    // it (empty clears it); anyone else, or a null list, keeps the stored one.
    final kept =
        isOwner && noticeDepts != null
            ? noticeDepts
            : was?['noticeDepts'] as List?;
    final data = {
      'name': name,
      'caps': [for (final c in caps) c.key],
      'termDays': termDays,
      'campus': campus,
      'dept': dept,
      // A non-owner's save keeps a stored empty list verbatim.
      if (kept != null && (kept.isNotEmpty || !isOwner)) 'noticeDepts': kept,
    };
    final b = db.batch();
    final auditId = logInto(
      b,
      path: 'roles/${ref.id}',
      summary: '${was == null ? 'Created' : 'Changed'} the role $name',
      campus: 'all',
      before: was == null ? null : {for (final k in data.keys) k: was[k]},
      after: data,
    );
    b.set(ref, {
      ...data,
      'createdBy': {'email': me, 'name': myName},
      'updatedAt': FieldValue.serverTimestamp(),
      'auditId': auditId,
    });
    bumpPath(b, db, 'goa', Paths.roles);
    await b.commit();
    await _rolesMoved();
    return ref.id;
  }

  /// Deletes custom role [id]; its holders lose its rights at once. The
  /// deleted doc cannot name its audit entry, so the entry takes an id the
  /// rules can derive (`del|<id>|<updated at>`), as for a course claim.
  Future<void> deleteCustomRole(String id) async {
    final ref = db.collection('roles').doc(id);
    final was = (await ref.get()).data();
    if (was == null) return _rolesMoved(); // someone else deleted it
    final b = db.batch();
    logInto(
      b,
      path: 'roles/$id',
      summary: 'Deleted the role ${was['name'] ?? id}',
      campus: 'all',
      before: {'name': was['name'], 'caps': was['caps']},
      auditId: 'del|$id|${CourseClaim.ms(was['updatedAt'])}',
    );
    b.delete(ref);
    bumpPath(b, db, 'goa', Paths.roles);
    await b.commit();
    await _rolesMoved();
  }

  Future<StaffEntry> _staff(String email) async {
    final d = await db.collection('staff').doc(email).get();
    final m = d.data();
    return m == null ? StaffEntry(email: email) : StaffEntry.fromMap(m);
  }

  /// Writes [g] (new, renewed or revoked) with the staff index and the audit
  /// entry, in one batch. [also] adds to that batch: Appoint as CR closes
  /// the course's volunteer offers in it (§16.3 fix 16).
  Future<void> _writeGrant(
    Grant g,
    String summary, {
    Grant? before,
    void Function(WriteBatch b)? also,
  }) async {
    final staff = await _staff(g.email);
    final def =
        g.role == GrantRole.custom ? (await roleDefs())[g.roleId ?? ''] : null;
    final b = db.batch();
    _grantInto(b, g, staff, summary, before: before, def: def);
    _bumpGrants(b, g.campus);
    also?.call(b);
    await b.commit();
    LiveHeads.poke(Paths.grants);
    LiveHeads.pokeUser(g.email);
    await forget('roster|');
    await forget('audit|');
  }

  void _grantInto(
    WriteBatch b,
    Grant g,
    StaffEntry staff,
    String summary, {
    Grant? before,
    RoleDef? def,
  }) {
    final id = logInto(
      b,
      path: 'grants/${g.id}',
      summary: summary,
      campus: g.campus,
      course: g.role == GrantRole.course ? g.scope : null,
      before: before == null ? null : RoleStore._grantSummary(before),
      after: RoleStore._grantSummary(g),
    );
    final ref = db.collection('grants').doc(g.id);
    final data = <String, dynamic>{
      'active': g.active,
      'expiresAt': Timestamp.fromDate(g.expiresAt),
      'auditId': id,
    };
    if (before == null) {
      b.set(ref, {
        ...data,
        'role': g.role.key,
        'email': g.email,
        'name': g.name,
        'campus': g.campus,
        'scope': g.scope,
        if (g.programme != null) 'programme': g.programme,
        if (g.secretary) 'secretary': true,
        if (g.roleId != null) 'roleId': g.roleId,
        'grantedBy': {'email': me, 'name': myName},
        'grantedAt': FieldValue.serverTimestamp(),
      });
    } else {
      b.update(ref, {
        ...data,
        if (g.programme != null) 'programme': g.programme,
        // A custom grant's rules want who and when on every change.
        if (g.role == GrantRole.custom) ...{
          'roleId': g.roleId,
          'name': g.name,
          'grantedBy': {'email': me, 'name': myName},
          'grantedAt': FieldValue.serverTimestamp(),
        },
      });
    }
    // A custom holder's index entry is their role's scope, not their own.
    if (g.role != GrantRole.custom) {
      _staffInto(b, staff, g);
    } else {
      _staffInto(
        b,
        staff,
        Grant(
          role: g.role,
          email: g.email,
          name: g.name,
          campus: g.campus,
          scope: g.scope,
          active: g.active,
          expiresAt: g.expiresAt,
          dept: def?.dept,
          roleId: g.roleId,
        ),
        roleCampus: def?.campus,
      );
    }
  }

  /// A grant on [campus] moved; an every-campus (admin) one moves every head
  /// (the rules count it on goa's).
  void _bumpGrants(WriteBatch b, String campus) =>
      campus == 'all'
          ? bumpPathOnAllHeads(b, db, Paths.grants)
          : bumpPath(b, db, campus, Paths.grants);

  void _staffInto(
    WriteBatch b,
    StaffEntry staff,
    Grant g, {
    String? roleCampus,
  }) {
    final s = staff.after(g, roleCampus: roleCampus);
    b.set(db.collection('staff').doc(g.email), {
      ...s,
      if (s['expiresAt'] case final DateTime e)
        'expiresAt': Timestamp.fromDate(e),
    });
  }

  /// Appoints [email] (who must have signed in) for [role] on [campus] /
  /// [scope]. A custom role goes in `grants/custom|{email}` with its
  /// [roleId] (scope `role`); it replaces any custom role they hold. Returns false when there is nobody by that address.
  Future<bool> appoint({
    required GrantRole role,
    required String email,
    required String campus,
    required String scope,
    required DateTime expiresAt,
    String? programme,
    bool secretary = false,
    String? roleId,
    List<String> closeOffers = const [],
  }) async {
    final address = email.trim().toLowerCase();
    final name = await personName(address);
    if (name == null) return false;
    final existing =
        await db
            .collection('grants')
            .doc(grantId(role, campus, scope, address))
            .get();
    final g = Grant(
      role: role,
      email: address,
      name: name,
      campus: campus,
      scope: scope,
      programme: programme,
      active: true,
      expiresAt: expiresAt,
      secretary: secretary,
      roleId: roleId,
    );
    final what = switch (role) {
      GrantRole.admin => 'admin',
      GrantRole.dept when secretary =>
        'secretary of ${branchCode(scope, programme)}',
      GrantRole.dept => 'president of ${branchCode(scope, programme)}',
      GrantRole.course => 'CR for $scope',
      GrantRole.contributor => 'contributor',
      GrantRole.custom => 'custom role holder',
    };
    final data = existing.data();
    await _writeGrant(
      g,
      '${data == null ? 'Appointed' : 'Renewed'} $name $what',
      before: data == null ? null : Grant.fromMap(data),
      also: (b) {
        for (final o in closeOffers) {
          b.update(db.collection('volunteers').doc(o), {
            'open': false,
            'closedBy': {'email': me, 'name': myName},
          });
        }
        // Ids are `campus|courseId|email`: one bump per campus and department.
        for (final k in {
          for (final o in closeOffers)
            (o.split('|')[0], deptOf(o.split('|')[1])),
        }) {
          bumpPath(b, db, k.$1, Paths.volunteers(k.$2));
        }
      },
    );
    for (final o in closeOffers) {
      LiveHeads.poke(Paths.volunteers(deptOf(o.split('|')[1])));
    }
    return true;
  }

  /// Revoking deactivates; nothing is deleted (§4).
  Future<void> revoke(Grant g) => _writeGrant(
    Grant(
      role: g.role,
      email: g.email,
      name: g.name,
      campus: g.campus,
      scope: g.scope,
      programme: g.programme,
      active: false,
      expiresAt: g.expiresAt,
      roleId: g.roleId,
    ),
    'Revoked ${g.name} as ${g.role.label.toLowerCase()} (${g.scopeLabel})',
    before: g,
  );
}
