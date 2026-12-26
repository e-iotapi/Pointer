import 'package:cgpa_calculator/admin/maintain.dart';
import 'package:cgpa_calculator/admin/widgets.dart';
import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/claim_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/search/hints.dart';
import 'package:cgpa_calculator/mastercourselist.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/shared/widgets/icon_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/scope_chip.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:flutter/material.dart';

/// Controls › Course tools › Claim a course (B2): a department takes over a
/// GEN-prefix core course of its programmes, or hands one back. Reads only
/// the cached claims of the campus.
class ClaimCoursePage extends StatefulWidget {
  const ClaimCoursePage({super.key, required this.campus});
  final String campus;

  @override
  State<ClaimCoursePage> createState() => _ClaimCoursePageState();
}

class _ClaimCoursePageState extends State<ClaimCoursePage> {
  // A link for a campus this person cannot claim on falls back to one they can.
  late String _campus = _reached(widget.campus);

  static String _reached(String asked) {
    final reach = myRoles.value.reach(Capability.claimElectives);
    if (myRoles.value.owner ||
        reach.any((r) => r.campus == 'all' || r.campus == asked)) {
      return asked;
    }
    return reach.firstOrNull?.campus ?? asked;
  }

  String? _dept;
  final _search = TextEditingController();
  int _loads = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<String> _depts() => claimDepts(myRoles.value, _campus);

  Future<bool> _confirm(String title, String body, String primary) async =>
      await showDialog<bool>(
        context: context,
        builder:
            (_) => IconDialog(
              icon: Icons.open_in_full_rounded,
              title: title,
              body: body,
              primary: primary,
              secondary: 'Cancel',
            ),
      ) ==
      true;

  Future<void> _run(Future<void> Function() save) async {
    try {
      await save();
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(problem(e))));
      }
      return;
    }
    if (mounted) setState(() => _loads++);
  }

  Future<void> _claim(Mastercourselist c, String dept) async {
    if (!await _confirm(
      'Claim ${c.id} for $dept?',
      'After you claim it, Electives can no longer manage its resources and '
          '$dept can.',
      'Claim course',
    )) {
      return;
    }
    await _run(() => ClaimStore(roleStore!).claim(_campus, c.id, dept));
  }

  Future<void> _unclaim(Mastercourselist c, String dept) async {
    if (!await _confirm(
      'Hand ${c.id} back to Electives?',
      'Electives manages its resources again and $dept no longer does.',
      'Unclaim',
    )) {
      return;
    }
    await _run(() => ClaimStore(roleStore!).unclaim(_campus, c.id));
  }

  @override
  Widget build(BuildContext context) {
    final me = myRoles.value;
    final campuses = {
      for (final r in me.reach(Capability.claimElectives)) r.campus,
    };
    final pills = me.owner || campuses.contains('all') || campuses.length > 1;
    final depts = _depts();
    final dept = depts.contains(_dept) ? _dept : depts.firstOrNull;
    final phrases = queryPhrases(_search.text.trim());
    bool matches(Mastercourselist c) =>
        phrases.isEmpty ||
        phrases.any((ph) => textMatches(ph, '${c.id} ${c.title}'));

    Widget rows(
      List<Mastercourselist> list,
      String label,
      void Function(Mastercourselist) onTap, {
      bool filled = false,
    }) => AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, c) in list.indexed) ...[
            if (i > 0) const CardDivider(),
            CardRow(
              title: '${c.id} · ${c.title}',
              titleLines: 2,
              minHeight: 58,
              trailing: PillButton(
                label: label,
                selected: filled,
                onPressed: () => onTap(c),
              ),
            ),
          ],
        ],
      ),
    );

    return PageFrame(
      header: const PageHeader(
        eyebrow: 'CONTROLS · COURSE TOOLS',
        title: 'Claim a course',
      ),
      children: [
        if (pills)
          CampusPills(
            campus: _campus,
            onSelected: (c) => setState(() => _campus = c),
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: ScopeChip(campusName(_campus), icon: Icons.place_outlined),
          ),
        const SizedBox(height: Space.sm),
        if (dept == null)
          const Note('Your role claims for no department on this campus.')
        else ...[
          if (depts.length > 1)
            ChoicePills<String>(
              values: depts,
              selected: dept,
              label: (d) => d,
              small: true,
              onSelected: (d) => setState(() => _dept = d),
            )
          else
            SectionLabel(departmentName(dept)),
          const SizedBox(height: Space.sm),
          SearchBox(
            controller: _search,
            hint: 'Search by code or title',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.sm),
          Loaded<Map<String, CourseClaim>>(
            key: ValueKey('$_campus|$_loads'),
            load: () => ClaimStore(roleStore!).claims(_campus),
            builder: (context, claims, _) {
              final claimable = [
                for (final c in claimableCourses(dept, claims))
                  if (matches(c)) c,
              ];
              final claimed = [
                for (final m in catalog.master)
                  if (claims[m.id]?.dept == dept && matches(m)) m,
              ]..sort((a, b) => a.id.compareTo(b.id));
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionLabel('Claimable electives'),
                  if (claimable.isEmpty)
                    const Note('No course to claim.')
                  else
                    rows(
                      claimable,
                      'Claim',
                      (c) => _claim(c, dept),
                      filled: true,
                    ),
                  const SizedBox(height: Space.sm),
                  SectionLabel('Claimed by ${departmentName(dept)}'),
                  if (claimed.isEmpty)
                    const Note('Nothing claimed yet.')
                  else
                    rows(claimed, 'Unclaim', (c) => _unclaim(c, dept)),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}

/// The departments [campus] lets [me] claim for: never GEN, never
/// a secretary's (B2).
@visibleForTesting
List<String> claimDepts(MyRoles me, String campus) {
  final reach = me.reach(Capability.claimElectives);
  final every = reach.any(
    (r) =>
        (r.campus == 'all' || r.campus == campus) &&
        (r.role != 'president' &&
            r.course == null &&
            (r.dept == null || r.dept == 'all')),
  );
  if (me.owner || every) {
    return [
      for (final d in departments.keys)
        if (d != genDept) d,
    ];
  }
  return {
    for (final r in reach)
      if (r.dept case final String d
          when r.campus == campus &&
              d != genDept &&
              !me.presidencies.any(
                (g) => g.campus == campus && g.scope == d && g.secretary,
              ))
        d,
  }.toList();
}
