part of 'config_pages.dart';

/// Board `Owners`: add an owner by any verified Google address, or remove
/// one. Nobody removes themselves, so there is always one left (§4).
class OwnersPage extends StatefulWidget {
  const OwnersPage({super.key});

  @override
  State<OwnersPage> createState() => _OwnersPageState();
}

class _OwnersPageState extends State<OwnersPage> {
  final _email = TextEditingController();
  final _name = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Loaded<List<Map<String, dynamic>>>(
    cacheKey: 'config-owners',
    load: () => roleStore!.owners(),
    peek: () => roleStore!.peekOwners(),
    builder: (context, owners, reload) {
      final p = AppPalette.of(context);
      final me = myRoles.value.email;
      final active = owners.where((o) => o['active'] == true).length;
      Future<void> run(Future<void> Function() f, String done) async {
        try {
          await f();
          if (context.mounted) _say(context, done);
          reload();
        } on Object catch (e) {
          if (context.mounted) _say(context, problem(e));
        }
      }

      String note(Map<String, dynamic> o) {
        final by = o['addedBy'];
        final first = by is! Map || by['email'] == o['email'];
        final at = o['addedAt'];
        final when = at is Timestamp ? ', ${shortDay(at.toDate())}' : '';
        final how =
            first
                ? 'first owner, set in the Firebase console'
                : 'added by ${by['name']}$when';
        if (o['email'] == me) return 'You · $how';
        return how[0].toUpperCase() + how.substring(1);
      }

      Widget block(Map<String, dynamic> o) {
        final on = o['active'] == true;
        final mine = o['email'] == me;
        return Padding(
          padding: const EdgeInsets.fromLTRB(15, 12, 8, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    on
                        ? const TierTag('OWNER')
                        : const TierTag('INACTIVE', strong: true),
                    const SizedBox(height: 6),
                    NameEmail('${o['name'] ?? ''}', '${o['email']}'),
                    const SizedBox(height: 2),
                    Text(
                      note(o),
                      style: TypeScale.caption.copyWith(
                        fontSize: 10.5,
                        color: p.textMuted,
                      ),
                    ),
                    if (mine) ...[
                      const SizedBox(height: 8),
                      Container(
                        constraints: const BoxConstraints(minHeight: 30),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceSunken,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: Text(
                            'You can\'t remove yourself',
                            style: TypeScale.caption.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: p.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!mine)
                _SmallPill(
                  label: on ? 'Remove' : 'Restore',
                  color: on ? p.behind : p.text,
                  onTap:
                      () => run(
                        () => roleStore!.setOwnerActive(
                          o['email'] as String,
                          !on,
                        ),
                        on ? 'Removed. Kept for the audit log.' : 'Restored.',
                      ),
                ),
            ],
          ),
        );
      }

      final inactive = [
        for (final o in owners)
          if (o['active'] != true) o,
      ];
      return PageFrame(
        header: PageHeader(eyebrow: '$active ACTIVE', title: 'Owners'),
        bottom: BottomAction(
          child: PrimaryButton(
            label: 'Add owner',
            onPressed: () {
              final e = _email.text.trim();
              if (e.isEmpty || _name.text.trim().isEmpty) {
                return _say(context, 'An email and a name, please.');
              }
              if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
                return _say(context, 'That does not look like an email.');
              }
              if (owners.any(
                (o) => '${o['email']}'.toLowerCase() == e.toLowerCase(),
              )) {
                return _say(context, 'Already an owner.');
              }
              run(() async {
                await roleStore!.addOwner(e, _name.text.trim());
                _email.clear();
                _name.clear();
              }, 'Added.');
            },
          ),
        ),
        children: [
          const Note(
            'Owners hold every power, on every campus, with no expiry. Any '
            'verified Google account can be one — it does not need a BITS '
            'address.',
          ),
          const SizedBox(height: Space.sm),
          RowGroup(
            children: [
              for (final o in owners)
                if (o['active'] == true) block(o),
            ],
          ),
          if (inactive.isNotEmpty) ...[
            const SectionLabel('Inactive'),
            RowGroup(children: [for (final o in inactive) block(o)]),
          ],
          const SectionLabel('Add an owner'),
          AppCard(
            child: Column(
              children: [
                AppTextField(
                  controller: _email,
                  label: 'Email',
                  hint: 'name@gmail.com',
                  labelAbove: true,
                ),
                const SizedBox(height: Space.sm),
                AppTextField(
                  controller: _name,
                  label: 'Name',
                  labelAbove: true,
                ),
              ],
            ),
          ),
          const Note(
            'They sign in with this account. Removing an owner marks them '
            'inactive and is logged; nobody can remove themselves, so there is '
            'always one left. Every owner lost at once? The Firebase console is '
            'the only way back in.',
          ),
        ],
      );
    },
  );
}

/// A 32 tall outlined pill with a 44 px hit area (Owners' Remove, N16).
class _SmallPill extends StatelessWidget {
  const _SmallPill({
    required this.label,
    required this.color,
    required this.onTap,
  });
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              constraints: const BoxConstraints(minHeight: 32),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: ShapeDecoration(
                shape: StadiumBorder(side: BorderSide(color: p.outline)),
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  style: TypeScale.body.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
