part of 'role_store.dart';

/// Owners and the public contact (moved out of `role_store.dart`).
mixin RoleStoreOwners on RoleStoreSuccession {
  // ---- Owners --------------------------------------------------------------

  /// Reads every `owners/` document.
  Future<List<Map<String, dynamic>>> owners() async =>
      cacheFirst<List<Map<String, dynamic>>>(
        key: 'owners',
        maxAge: adminMaxAge,
        version: await markerOf(db, campusOfAddress(me), Paths.owners),
        fetch: () async {
          final r = await db.collection('owners').get();
          return [for (final d in r.docs) d.data()];
        },
        encode: (l) => [for (final m in l) AuditEntry._safe(m)],
        decode: RoleStore._decodeOwners,
      );

  /// The saved [owners], read synchronously; null when none is saved.
  List<Map<String, dynamic>>? peekOwners() =>
      peekCache('owners', RoleStore._decodeOwners);

  /// Adds [email] as an owner, with an audit entry.
  Future<void> addOwner(String email, String name) async {
    final address = email.trim().toLowerCase();
    final b = db.batch();
    final id = logInto(
      b,
      path: 'owners/$address',
      summary: 'Added $address as an owner',
      campus: 'all',
      after: {'active': true},
    );
    b.set(db.collection('owners').doc(address), {
      'email': address,
      'name': name,
      'active': true,
      'addedBy': {'email': me, 'name': myName},
      'addedAt': FieldValue.serverTimestamp(),
      'auditId': id,
    });
    bumpPathOnAllHeads(b, db, Paths.owners);
    await b.commit();
    LiveHeads.poke(Paths.owners);
    LiveHeads.pokeUser(address);
    await forget('owners');
    await forget('audit|');
  }

  /// Never for oneself; the rules refuse that too.
  Future<void> setOwnerActive(String email, bool active) async {
    if (email == me && !active) {
      throw StateError('An owner cannot remove themselves.');
    }
    final b = db.batch();
    final id = logInto(
      b,
      path: 'owners/$email',
      summary: '${active ? 'Restored' : 'Removed'} $email as an owner',
      campus: 'all',
      before: {'active': !active},
      after: {'active': active},
    );
    b.update(db.collection('owners').doc(email), {
      'active': active,
      'auditId': id,
    });
    bumpPathOnAllHeads(b, db, Paths.owners);
    await b.commit();
    LiveHeads.poke(Paths.owners);
    LiveHeads.pokeUser(email);
    await forget('owners');
    await forget('audit|');
  }

  // ---- Public contact ------------------------------------------------------

  /// The public contact. Students get it from their campus head (no read of
  /// its own) or a 7-day cache; [fresh] reads it live, as its editor does.
  /// Budget: ~0 reads/user/day.
  Future<PublicContact?> publicContact({bool fresh = false}) async {
    Map<String, dynamic>? m;
    if (!fresh) {
      final campus = campusOfAddress(me);
      final head = campus == null ? null : await headFor(campus, db: db);
      m = head?.contact?.cast<String, dynamic>();
      m ??= await cacheFirst<Map<String, dynamic>?>(
        key: 'contact|public',
        maxAge: publicContactMaxAge,
        fetch:
            () async =>
                (await Perf.time(
                  'roles.publicContact',
                  () => db.collection('config').doc('public').get(),
                )).data(),
        encode:
            (v) =>
                v == null
                    ? null
                    : {
                      for (final e in v.entries)
                        if (e.key.startsWith('contact')) e.key: e.value,
                    },
        decode: (v) => (v as Map?)?.cast<String, dynamic>(),
      );
    } else {
      m = (await db.collection('config').doc('public').get()).data();
    }
    if (m == null) return null;
    return (
      name: m['contactName'] as String? ?? '',
      method: m['contactMethod'] as String? ?? 'whatsapp',
      target: m['contactTarget'] as String? ?? '',
      enabled: m['contactEnabled'] as bool? ?? false,
    );
  }

  /// Who last changed the public contact, with their role from the audit
  /// entry the save wrote; null when it was never set. Read live (T8.8).
  Future<({String name, String? role, DateTime? at})?>
  publicContactChange() async {
    final m = (await db.collection('config').doc('public').get()).data();
    final by = m?['updatedBy'] as Map?;
    if (m == null || by == null) return null;
    String? role;
    if (m['auditId'] case final String id) {
      final e = (await db.collection('audit').doc(id).get()).data();
      role = (e?['actor'] as Map?)?['role'] as String?;
    }
    return (
      name: by['name'] as String? ?? '',
      role: role,
      at: (m['updatedAt'] as Timestamp?)?.toDate(),
    );
  }

  /// One grant document, read fresh (a handover in progress lives only on
  /// it); null when absent.
  Future<Grant?> grant(String id) async {
    final m = (await db.collection('grants').doc(id).get()).data();
    return m == null ? null : Grant.fromMap(m);
  }

  /// Writes the public contact [c] to `config/public` with an audit entry.
  Future<void> savePublicContact(PublicContact c) async {
    final b = db.batch();
    final id = logInto(
      b,
      path: 'config/public',
      summary:
          c.enabled
              ? 'Set the public contact to ${c.name} (${c.method})'
              : 'Turned the public contact off',
      campus: 'all',
    );
    b.set(db.collection('config').doc('public'), {
      'contactName': c.name,
      'contactMethod': c.method,
      'contactTarget': c.target,
      'contactEnabled': c.enabled,
      'updatedBy': {'email': me, 'name': myName},
      'updatedAt': FieldValue.serverTimestamp(),
      'auditId': id,
    });
    setOnAllHeads(b, db, {
      'contact': {
        'contactName': c.name,
        'contactMethod': c.method,
        'contactTarget': c.target,
        'contactEnabled': c.enabled,
      },
    });
    await b.commit();
    // Every hub re-reads its head; the contact's hash moves (BRK-014).
    for (final c in Campus.values) {
      LiveHeads.noteBump(c.name, 'contact');
    }
    LiveHeads.poke('contact');
    await forget('contact|');
    await forget('head|');
    skipWorkerUntil = DateTime.now().add(const Duration(minutes: 3));
    await forget('audit|');
  }
}
