part of 'config_pages.dart';

/// Board `AuditLog`: who did what, with names and emails, filterable by
/// person and by course. Presidents see their own campus (§4).
class AuditLogPage extends StatefulWidget {
  const AuditLogPage({super.key, this.campus, this.course});
  final String? campus, course;

  @override
  State<AuditLogPage> createState() => _AuditLogPageState();
}

class _AuditLogPageState extends State<AuditLogPage> {
  late String? _course = widget.course;
  String? _actor; // an email; null is anyone
  List<({String email, String name})> _actors = const [];
  final _courseField = TextEditingController();
  final _debounce = Debouncer();

  /// Courses matching the field by code or name, from the catalogue (the
  /// published id-to-name mapping), so "operating" finds CS F372.
  List<CourseHit> _hits = const [];

  @override
  void dispose() {
    _courseField.dispose();
    _debounce.dispose();
    super.dispose();
  }

  void _typed(String t) => _debounce(
    () => setState(
      () =>
          _hits = searchCourses(
            t,
            held: const [],
            discipline: AppSettings.instance.discipline,
            limit: 6,
          ),
    ),
  );

  Future<List<AuditEntry>> _load(String? campus) async {
    final entries = await roleStore!.audit(
      campus: campus,
      course: _course,
      actor: _actor,
    );
    _noteActors(entries);
    return entries;
  }

  List<AuditEntry>? _peek(String? campus) {
    final entries = roleStore!.peekAudit(
      campus: campus,
      course: _course,
      actor: _actor,
    );
    if (entries != null) _noteActors(entries);
    return entries;
  }

  void _noteActors(List<AuditEntry> entries) {
    // The people to filter by: whoever appears while nobody is picked.
    if (_actor == null) {
      final seen = <String, String>{};
      for (final e in entries) {
        seen.putIfAbsent(e.actorEmail, () => e.actorName);
      }
      _actors = [
        for (final MapEntry(:key, :value) in seen.entries)
          (email: key, name: value),
      ];
    }
  }

  Future<void> _pickActor() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder:
          (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      CardRow(
                        title: 'Anyone',
                        onTap: () => Navigator.of(context).pop(''),
                      ),
                      for (final a in _actors) ...[
                        const CardDivider(),
                        CardRow(
                          title: a.name,
                          subtitle: shortEmail(a.email),
                          onTap: () => Navigator.of(context).pop(a.email),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
    );
    if (picked == null || !mounted) return;
    setState(() => _actor = picked.isEmpty ? null : picked);
  }

  /// Filters by [id], or else by what was typed: the best catalogue match,
  /// or the text as a code (a course no longer in the catalogue).
  void _setCourse([String? id]) {
    final typed = _courseField.text.trim();
    if (id == null && typed.isEmpty) return;
    final hits = searchCourses(
      typed,
      held: const [],
      discipline: AppSettings.instance.discipline,
      limit: 1,
    );
    setState(() {
      _course = id ?? (hits.isEmpty ? typed.toUpperCase() : hits.first.id);
      _courseField.clear();
      _hits = const [];
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final r = myRoles.value;
    // Wide reach reads everything; narrower reach reads its own campus.
    final reach = r.reach(Capability.readAuditAndRoster);
    final campus =
        reach.any((x) => x.campus == 'all')
            ? widget.campus
            : widget.campus ?? reach.firstOrNull?.campus;
    final actorName = _actors.where((a) => a.email == _actor).firstOrNull?.name;
    return PageFrame(
      header: const AdminAuditLogView(
        state: AdminAuditLogData(),
        actions: AdminAuditLogActions(),
      ),
      children: [
        if (campus != null) ...[
          ScopePills(campus: campus),
          const SizedBox(height: Space.sm),
        ],
        SelectRow(
          text: _actor == null ? 'Anyone' : actorName ?? _actor!,
          onTap: _pickActor,
        ),
        const SizedBox(height: Space.sm),
        if (_course case final c?)
          Align(
            alignment: Alignment.centerLeft,
            // Set: an ink chip that clears on tap.
            child: Semantics(
              button: true,
              label: 'Clear the $c filter',
              excludeSemantics: true,
              child: Material(
                color: p.inverse,
                shape: const StadiumBorder(),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => setState(() => _course = null),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 36),
                    padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          courseTitle(c).isEmpty ? c : '$c · ${courseTitle(c)}',
                          style: TypeScale.body.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.onInverse,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(Icons.close_rounded, size: 15, color: p.onInverse),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: AppTextField(
                  controller: _courseField,
                  label: 'Course',
                  hint: 'Code or name',
                  onChanged: _typed,
                ),
              ),
              const SizedBox(width: Space.sm),
              PillButton(label: 'Filter', onPressed: _setCourse),
            ],
          ),
          if (_hits.isNotEmpty) ...[
            const SizedBox(height: Space.sm),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, h) in _hits.indexed) ...[
                    if (i > 0) const CardDivider(),
                    CardRow(
                      title: h.id,
                      subtitle: h.title,
                      onTap: () => _setCourse(h.id),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
        const SizedBox(height: Space.sm),
        Loaded<List<AuditEntry>>(
          cacheKey: 'config-audit|$campus|$_course|$_actor',
          key: ValueKey('$campus|$_course|$_actor'),
          load: () => _load(campus),
          peek: () => _peek(campus),
          builder: (context, entries, _) {
            if (entries.isEmpty) return const Note('Nothing logged here yet.');
            // Grouped by day, newest first, as the board draws it.
            final days = <String, List<AuditEntry>>{};
            for (final e in entries) {
              days.putIfAbsent(_day(e.at), () => []).add(e);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final MapEntry(key: day, value: list) in days.entries) ...[
                  SectionLabel(day),
                  RowGroup(children: [for (final e in list) AuditTile(e)]),
                ],
              ],
            );
          },
        ),
        const Note(
          'Every change to shared data lands here in the same write, with the '
          'name and email of whoever made it. Nothing can be edited or '
          'deleted.',
        ),
      ],
    );
  }
}

/// "Today", "Yesterday", else "3 Oct".
String _day(DateTime? at) {
  if (at == null) return 'Just now';
  final now = DateTime.now();
  final d = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(d).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return shortDay(at, year: at.year != now.year);
}

/// One audit-log entry as a row: who did what, and when.
class AuditTile extends StatelessWidget {
  const AuditTile(this.e, {super.key});
  final AuditEntry e;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final role = switch (e.actorRole) {
      'owner' => 'OWNER',
      'admin' => 'ADMIN',
      'president' || 'dept' => 'PRESIDENT',
      'course' || 'cr' => 'CR',
      final r => r.toUpperCase(),
    };
    // Only plain values draw as chips; a whole record stays in the log.
    bool plain(Object? v) => v is String || v is num;
    final change = plain(e.before) && plain(e.after);
    return Padding(
      padding: const EdgeInsets.fromLTRB(15, 11, 15, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TierTag(role, strong: role != 'PRESIDENT'),
              const SizedBox(width: 8),
              Expanded(child: NameEmail(e.actorName, shortEmail(e.actorEmail))),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            e.summary,
            style: TypeScale.body.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: p.text,
            ),
          ),
          if (change) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _ValueChip('${e.before}', was: true),
                Icon(Icons.arrow_forward_rounded, size: 14, color: p.textMuted),
                _ValueChip('${e.after}'),
              ],
            ),
          ],
          const SizedBox(height: 4),
          Text(
            ago(e.at),
            style: TypeScale.caption.copyWith(
              fontSize: 10.5,
              color: p.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// A value before (struck, red-brown) or after (mint) a change.
class _ValueChip extends StatelessWidget {
  const _ValueChip(this.text, {this.was = false});
  final String text;
  final bool was;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: was ? p.behind.withValues(alpha: 0.12) : p.hero,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TypeScale.caption.copyWith(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: was ? p.behind : p.onHero,
          decoration: was ? TextDecoration.lineThrough : null,
          decorationColor: p.behind,
        ),
      ),
    );
  }
}
