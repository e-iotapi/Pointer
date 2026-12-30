import 'package:cgpa_calculator/admin/grant_form.dart';
import 'package:cgpa_calculator/core/search/hints.dart';
import 'package:cgpa_calculator/admin/maintain_basics.dart';
import 'package:cgpa_calculator/admin/widgets.dart';
import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/shared/widgets/tier_tag.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/shared/widgets/select_row.dart';
import 'package:cgpa_calculator/shared/widgets/text_link.dart';
import 'package:cgpa_calculator/shared/widgets/icon_tile.dart';
import 'package:cgpa_calculator/admin/dept_list.dart';
import 'package:cgpa_calculator/admin/duplicates.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/professors/professor.dart';
import 'package:cgpa_calculator/core/professors/professor_store.dart';
import 'package:cgpa_calculator/core/roles/maintain_store.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/debounce.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:cgpa_calculator/shared/widgets/sliver_row_group.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

part 'professors_merge.dart';

ProfessorStore get _store => ProfessorStore(roleStore!.db, roles: roleStore);

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));

/// The Rename dialog.
Future<String?> _nameDialog(
  BuildContext context, {
  required String title,
  String initial = '',
}) async {
  final c = TextEditingController(text: initial);
  final name = await showDialog<String>(
    context: context,
    builder:
        (context) => StatefulBuilder(
          builder: (context, setState) {
            final pal = AppPalette.of(context);
            return AppDialog(
              title: title,
              content: TextField(
                controller: c,
                autofocus: true,
                style: appFieldStyle(pal),
                cursorColor: pal.text,
                decoration: appFieldDecoration(pal, hint: 'Dr. R. Menon'),
                onChanged: (_) => setState(() {}),
              ),
              actions: [
                DialogAction('Cancel', onTap: () => Navigator.pop(context)),
                DialogAction(
                  'Save',
                  onTap:
                      c.text.trim().length < 2
                          ? null
                          : () => Navigator.pop(context, c.text.trim()),
                  ink: true,
                ),
              ],
            );
          },
        ),
  );
  c.dispose();
  return name;
}

typedef _Data =
    ({
      List<Professor> profs,
      Map<String, List<String>> teaching,
      Map<String, String> last,
    });

Future<_Data> _loadDept(String campus, String dept) async {
  final (profs, offerings) =
      await (
        _store.department(campus, dept),
        MaintainStore(
          roleStore!,
        ).offerings(deptCourses(dept).map((c) => c.id), campus, maintainedTerm),
      ).wait;
  final teaching = <String, List<String>>{};
  for (final o in offerings.values) {
    for (final id in o.professors) {
      (teaching[id] ??= []).add(o.courseId);
    }
  }
  final entries = await Future.wait([
    for (final x in profs)
      if (!teaching.containsKey(x.id))
        _store.taught(x, campus).then((m) {
          final terms = [for (final l in m.values) ...l]..sort();
          return terms.isNotEmpty ? MapEntry(x.id, terms.last) : null;
        }, onError: (Object _) => null),
  ]);
  final last = {
    for (final e in entries)
      if (e != null) e.key: e.value,
  };
  return (profs: profs, teaching: teaching, last: last);
}

/// [_loadDept] from the saved copies; null if any part is not saved.
_Data? _peekDept(String campus, String dept) {
  final profs = _store.peekDepartment(campus, dept);
  final offerings = MaintainStore(
    roleStore!,
  ).peekOfferings(deptCourses(dept).map((c) => c.id), campus, maintainedTerm);
  if (profs == null || offerings == null) return null;
  final teaching = <String, List<String>>{};
  for (final o in offerings.values) {
    for (final id in o.professors) {
      (teaching[id] ??= []).add(o.courseId);
    }
  }
  final last = <String, String>{};
  for (final x in profs) {
    if (teaching.containsKey(x.id)) continue;
    final taught = _store.peekTaught(x, campus);
    if (taught == null) return null;
    final terms = [for (final l in taught.values) ...l]..sort();
    if (terms.isNotEmpty) last[x.id] = terms.last;
  }
  return (profs: profs, teaching: teaching, last: last);
}

/// Opens `ProfessorMerge` for the department; the list reloads after.
Future<void> _openMerge(BuildContext context, String campus, String dept) =>
    openRoute(
      context,
      Routes.deptProfessorsMerge(campus, dept),
      () => ProfessorMerge(campus: campus, dept: dept),
    );

/// Board `DeptProfessors`: one entry per person, reused every term. Add
/// opens `ProfessorAdd`, which does the searching for duplicates; removed
/// professors are listed last and keep their reviews.
class DeptProfessors extends StatefulWidget {
  const DeptProfessors({super.key, required this.campus, required this.dept});
  final String campus, dept;

  static String cacheKey(String campus, String dept) =>
      'professors|$campus|$dept';

  /// Loads the screen's data in the background (TM-16).
  static Future<void> prefetch(String campus, String dept) =>
      prefetchLoaded(cacheKey(campus, dept), () => _loadDept(campus, dept));

  @override
  State<DeptProfessors> createState() => _DeptProfessorsState();
}

class _DeptProfessorsState extends State<DeptProfessors> {
  final _search = TextEditingController();

  /// The list follows the search after a pause in typing (docs/topics/05_ui_and_routing.md).
  final _typed = Debouncer();
  int _loads = 0;

  @override
  void dispose() {
    _typed.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final loc = Routes.deptProfessorsAdd(widget.campus, widget.dept);
    final q = _search.text.trim();
    final at = q.isEmpty ? loc : '$loc?name=${Uri.encodeQueryComponent(q)}';
    // The page answers with a name when a possible duplicate was tapped: show
    // that professor here instead of adding.
    final open =
        GoRouter.maybeOf(context) != null
            ? await context.push<String>(at)
            : await Navigator.of(context).push<String>(
              MaterialPageRoute(
                builder:
                    (_) => ProfessorAdd(
                      campus: widget.campus,
                      dept: widget.dept,
                      initial: q,
                    ),
              ),
            );
    if (!mounted) return;
    setState(() {
      _loads++;
      if (open != null) _search.text = open;
    });
  }

  Future<void> _delete(Professor x) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete ${x.name}?',
      body:
          'Reviews stay under the name. They are no longer offered in '
          'searches or when picking who teaches a course.',
      action: 'Delete',
      cancel: 'Keep',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      await _store.remove(x);
      if (mounted) setState(() => _loads++);
    } catch (e) {
      if (mounted) _say(context, problem(e));
    }
  }

  Future<void> _rename(Professor x) async {
    final name = await _nameDialog(context, title: 'Rename', initial: x.name);
    if (name == null || name == x.name) return;
    try {
      await _store.rename(x, name);
      if (mounted) setState(() => _loads++);
    } catch (e) {
      if (mounted) _say(context, problem(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final caption = TypeScale.caption.copyWith(
      height: 1.45,
      color: p.textMuted,
    );
    return Loaded<_Data>(
      cacheKey: DeptProfessors.cacheKey(widget.campus, widget.dept),
      key: ValueKey(_loads),
      load: () => _loadDept(widget.campus, widget.dept),
      peek: () => _peekDept(widget.campus, widget.dept),
      gated: (context, data, _, saved) {
        final q = _search.text.trim();
        final live = data.profs.where((x) => !x.removed);
        final phrases = q.isEmpty ? [q] : queryPhrases(q);
        bool hit(Professor x) => phrases.any(x.matches);
        final shown = live.where(hit).toList();
        final gone = [
          for (final x in data.profs)
            if (x.removed && hit(x)) x,
        ];
        return PageFrame(
          header: PageHeader(
            eyebrow:
                '${campusName(widget.campus).toUpperCase()} · ${widget.dept} · '
                '${termLabel(maintainedTerm).toUpperCase()}',
            title: 'Professors',
          ),
          bottom: BottomAction(
            caption:
                q.length < 3
                    ? 'Search first: the name may already be here.'
                    : null,
            child: PrimaryButton(
              label: 'Add a professor',
              icon: Icons.add_rounded,
              onPressed: _add,
            ),
          ),
          children: [
            Text(
              'One entry per person, reused every term. Reviews are filed '
              'against the professor who taught that semester, so this list '
              'is what makes filtering work.',
              style: caption,
            ),
            const SizedBox(height: Space.md),
            SearchBox(
              controller: _search,
              hint: 'Search ${live.length} professors',
              onChanged:
                  (_) => _typed(() {
                    if (mounted) setState(() {});
                  }),
            ),
            const SizedBox(height: Space.sm),
            if (shown.isNotEmpty)
              SliverRowGroup(
                count: shown.length,
                inset: 13,
                row: (context, i) {
                  final x = shown[i];
                  return CardRow(
                    leading: const IconTile(Icons.school_outlined),
                    title: x.name,
                    titleLines: 2,
                    subtitle: switch ((data.teaching[x.id], data.last[x.id])) {
                      (final c?, _) => '${c.join(', ')} · teaching now',
                      (null, final t?) => 'Last taught ${termLabel(t)}',
                      _ => 'Not taught here yet',
                    },
                    minHeight: 58,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircleIconButton(
                          icon: Icons.merge_type_rounded,
                          tooltip: 'Merge ${x.name}',
                          size: Sizes.minTouch,
                          onPressed:
                              saved
                                  ? null
                                  : () async {
                                    await _openMerge(
                                      context,
                                      widget.campus,
                                      widget.dept,
                                    );
                                    if (mounted) setState(() => _loads++);
                                  },
                        ),
                        CircleIconButton(
                          icon: Icons.delete_outline_rounded,
                          tooltip: 'Delete ${x.name}',
                          size: Sizes.minTouch,
                          onPressed: saved ? null : () => _delete(x),
                        ),
                        Icon(Icons.chevron_right_rounded, color: p.textMuted),
                      ],
                    ),
                    onTap: saved ? null : () => _rename(x),
                  );
                },
              ),
            if (shown.isEmpty && gone.isEmpty)
              Note(
                q.isEmpty
                    ? 'Nobody listed yet.'
                    : 'Nobody matches “$q”. Check other spellings before '
                        'adding.',
              ),
            if (gone.isNotEmpty) ...[
              const SectionLabel('Removed'),
              SliverRowGroup(
                count: gone.length,
                inset: 13,
                row:
                    (context, i) => CardRow(
                      leading: const IconTile(Icons.school_outlined),
                      title: gone[i].name,
                      titleLines: 2,
                      subtitle: 'Removed · reviews stay under the name',
                      minHeight: 58,
                    ),
              ),
            ],
            const SizedBox(height: Space.sm),
            const Notice(
              icon: Icons.warning_amber_rounded,
              text: TextSpan(
                text:
                    'Never type a name twice. “Dr. R. Menon” and “Ramesh '
                    'Menon” become two people and the review filter silently '
                    'splits in half. Search before adding: it matches partial '
                    'names for exactly this reason.',
              ),
            ),
            const SizedBox(height: Space.sm),
            AppCard(
              color: p.hero,
              onTap: () async {
                await _openMerge(context, widget.campus, widget.dept);
                if (mounted) setState(() => _loads++);
              },
              child: Row(
                children: [
                  Icon(Icons.merge_type_rounded, color: p.onHero),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Merge two entries',
                          style: TypeScale.body.copyWith(
                            fontWeight: FontWeight.w700,
                            color: p.onHero,
                          ),
                        ),
                        Text(
                          'Already added twice? Join them into one',
                          style: TypeScale.caption.copyWith(color: p.onHero),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: p.onHero),
                ],
              ),
            ),
            const SizedBox(height: Space.sm),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'WHO CAN CHANGE THIS',
                    style: TypeScale.label.copyWith(
                      color: p.textMuted,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'You add, rename and merge professors for this '
                    'department, as can owners and admins. CRs pick from '
                    'this list for their own course each term, but cannot '
                    'create or rename one. Students only read it.',
                    style: caption,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Board `ProfessorAdd`: a name, the professor it may duplicate, Add. Pops
/// with that professor's name when it is tapped (the list then shows it).
class ProfessorAdd extends StatefulWidget {
  const ProfessorAdd({
    super.key,
    required this.campus,
    required this.dept,
    this.initial = '',
  });
  final String campus, dept, initial;

  @override
  State<ProfessorAdd> createState() => _ProfessorAddState();
}

class _ProfessorAddState extends State<ProfessorAdd> {
  late final _name = TextEditingController(text: widget.initial);
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    setState(() => _busy = true);
    try {
      await _store.add(_name.text.trim(), widget.campus, widget.dept);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        _say(context, problem(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Loaded<List<Professor>>(
      cacheKey: 'professors-add|${widget.campus}|${widget.dept}',
      load: () => _store.department(widget.campus, widget.dept),
      peek: () => _store.peekDepartment(widget.campus, widget.dept),
      gated: (context, profs, _, saved) {
        final name = _name.text.trim();
        final same =
            [
              for (final x in profs)
                if (!x.removed && sameName(x.name, name)) x,
            ].firstOrNull;
        // duplicateOf needs two name words each; likelySame also catches
        // "Dr. R. Menon" vs "Ramesh Menon".
        final dup =
            same ??
            (name.isEmpty
                ? null
                : duplicateOf(name, profs) ??
                    [
                      for (final x in livePicks(profs))
                        if (likelySame(x.name, name)) x,
                    ].firstOrNull);
        return PageFrame(
          header: PageHeader(
            eyebrow:
                '${campusName(widget.campus).toUpperCase()} · ${widget.dept}',
            title: 'Add a professor',
          ),
          bottom: BottomAction(
            child: PrimaryButton(
              label: dup == null ? 'Add' : 'Add anyway',
              onPressed:
                  saved || _busy || name.length < 2 || same != null
                      ? null
                      : _add,
            ),
          ),
          children: [
            AppTextField(
              controller: _name,
              label: 'Name',
              hint: 'Dr. R. Menon',
              labelAbove: true,
              onChanged: (_) => setState(() {}),
            ),
            if (same != null)
              Note(
                '${same.name} is already listed. Use that entry instead of '
                'adding it again.',
              ),
            if (dup != null) ...[
              const SectionLabel('Possible duplicates'),
              AppCard(
                padding: EdgeInsets.zero,
                child: CardRow(
                  leading: const IconTile(Icons.school_outlined),
                  title: dup.name,
                  titleLines: 2,
                  subtitle:
                      dup.removed
                          ? 'Removed · tap to open instead'
                          : 'Tap to open instead',
                  minHeight: 58,
                  onTap: () => Navigator.of(context).pop(dup.name),
                ),
              ),
              Note(
                'If this is the same person, open that entry. Two entries '
                'split their reviews in half.',
              ),
            ],
          ],
        );
      },
    );
  }
}
