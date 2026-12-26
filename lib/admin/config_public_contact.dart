part of 'config_pages.dart';

/// The owners' page for the public contact shown on empty pages to students.
class PublicContactPage extends StatefulWidget {
  const PublicContactPage({super.key});

  @override
  State<PublicContactPage> createState() => _PublicContactPageState();
}

class _PublicContactPageState extends State<PublicContactPage> {
  final _name = TextEditingController(), _target = TextEditingController();
  bool _enabled = true, _loaded = false, _busy = false;
  String _method = 'whatsapp';

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    super.dispose();
  }

  /// The contact, and who last changed it with their role, from the audit
  /// entry the save wrote.
  Future<(PublicContact?, ({String name, String? role, DateTime? at})?)>
  _load() async {
    final store = roleStore!;
    final (c, changed) =
        await (
          store.publicContact(fresh: true),
          store.publicContactChange(),
        ).wait;
    return (c, changed);
  }

  String get _lastKey => 'last|public-contact|${roleStore!.me}';

  /// What the form was last filled with from a saved copy; the fresh load
  /// refills it only while it is still untouched.
  PublicContact? _seed;

  PublicContact get _form => (
    name: _name.text.trim(),
    method: _method,
    target: _target.text.trim(),
    enabled: _enabled,
  );

  void _fill(PublicContact c) {
    _name.text = c.name;
    _target.text = c.target;
    _enabled = c.enabled;
    _method = c.method;
  }

  @override
  Widget build(BuildContext context) =>
      Loaded<(PublicContact?, ({String name, String? role, DateTime? at})?)>(
        load: remembered(
          _lastKey,
          _load,
          (v) => {
            'c':
                v.$1 == null
                    ? null
                    : {
                      'name': v.$1!.name,
                      'method': v.$1!.method,
                      'target': v.$1!.target,
                      'enabled': v.$1!.enabled,
                    },
            'by':
                v.$2 == null
                    ? null
                    : {
                      'name': v.$2!.name,
                      'role': v.$2!.role,
                      'at': v.$2!.at?.millisecondsSinceEpoch,
                    },
          },
        ),
        peek:
            () => peekCache(_lastKey, (o) {
              final m = o as Map;
              final c = m['c'] as Map?;
              final by = m['by'] as Map?;
              return (
                c == null
                    ? null
                    : (
                      name: c['name'] as String,
                      method: c['method'] as String,
                      target: c['target'] as String,
                      enabled: c['enabled'] as bool,
                    ),
                by == null
                    ? null
                    : (
                      name: by['name'] as String,
                      role: by['role'] as String?,
                      at:
                          by['at'] == null
                              ? null
                              : DateTime.fromMillisecondsSinceEpoch(
                                by['at'] as int,
                              ),
                    ),
              );
            }),
        // Last values: Save waits for the fresh ones.
        gated: (context, loaded, _, saved) {
          final (c, changed) = loaded;
          if (saved && !_loaded) {
            if (c != null) _fill(c);
            _seed = _form;
          } else if (!saved && _seed != null) {
            if (_form == _seed && c != null) _fill(c);
            _seed = null;
          } else if (!saved && !_loaded && c != null) {
            _fill(c);
          }
          _loaded = true;
          final p = AppPalette.of(context);
          final name = _name.text.trim();
          return PageFrame(
            header: const AdminPublicContactView(
              state: AdminPublicContactData(),
              actions: AdminPublicContactActions(),
            ),
            // The contact is read live, so a save shows at once (a Departure
            // from "after the next publish", agreed with the user).
            bottom: BottomAction(
              caption: 'Students see it at once.',
              child: PrimaryButton(
                label: _busy ? 'Saving…' : 'Save',
                onPressed:
                    saved || _busy
                        ? null
                        : () async {
                          setState(() => _busy = true);
                          try {
                            await roleStore!.savePublicContact((
                              name: _name.text.trim(),
                              method: _method,
                              target: _target.text.trim(),
                              enabled: _enabled,
                            ));
                            if (context.mounted) _say(context, 'Saved.');
                          } on Object catch (e) {
                            if (context.mounted) _say(context, problem(e));
                          } finally {
                            if (mounted) setState(() => _busy = false);
                          }
                        },
              ),
            ),
            children: [
              AppCard(
                // One node: the switch is announced with its title.
                child: MergeSemantics(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Show on empty pages',
                              style: TypeScale.body.copyWith(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: p.text,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Off hides the whole block, everywhere.',
                              style: TypeScale.caption.copyWith(
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.sm),
                      Switch(
                        value: _enabled,
                        onChanged: (v) => setState(() => _enabled = v),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.sm),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppTextField(
                      controller: _name,
                      label: 'Name on the button',
                      labelAbove: true,
                      onChanged: (_) => setState(() {}),
                    ),
                    const SectionLabel('How'),
                    ChoicePills<String>(
                      values: const ['whatsapp', 'phone', 'email'],
                      selected: _method,
                      equal: true,
                      label:
                          (m) => switch (m) {
                            'whatsapp' => 'WhatsApp',
                            'phone' => 'Phone',
                            _ => 'Email',
                          },
                      onSelected: (m) => setState(() => _method = m),
                    ),
                    const SizedBox(height: Space.md),
                    AppTextField(
                      controller: _target,
                      label: _method == 'email' ? 'Address' : 'Number',
                      labelAbove: true,
                    ),
                    const Note(
                      'Never drawn on the page. It sits behind the button.',
                    ),
                  ],
                ),
              ),
              if (changed != null)
                Note(
                  'Last changed by ${changed.name}'
                  '${changed.role == null ? '' : ' (${changed.role})'}'
                  '${changed.at == null ? '' : ', ${ago(changed.at)}'}. '
                  'Every change is logged.',
                ),
              const SectionLabel('Students see'),
              DashedOutline(
                color: p.outline,
                radius: 20,
                width: 1.5,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Are you the department president?',
                        style: TypeScale.body.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(height: Space.sm),
                      // A picture of the button, not a button.
                      ExcludeSemantics(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          decoration: ShapeDecoration(
                            color: p.inverse,
                            shape: const StadiumBorder(),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 15,
                                color: p.onInverse,
                              ),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  'Message ${name.isEmpty ? '…' : name}',
                                  style: TypeScale.body.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.onInverse,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Note('Only on a department with no resources yet.'),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );
}
