import 'package:cgpa_calculator/admin/dept_list.dart';
import 'package:cgpa_calculator/admin/grant_form.dart';
import 'package:cgpa_calculator/admin/widgets.dart';
import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/shared/dates.dart';
import 'package:cgpa_calculator/shared/short_email.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/select_row.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/contacts.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/roles/volunteer_message.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The departments of [campus] where I hold [cap]: one for a president or a
/// custom role scoped to a department, all of them for wider reach.
List<String> deptsReached(Capability cap, String campus) {
  final out = <String>{};
  for (final x in myRoles.value.reach(cap)) {
    if (x.campus != 'all' && x.campus != campus) continue;
    final d = x.dept;
    if (d == null || d == 'all') return departments.keys.toList();
    out.add(d);
  }
  return out.toList();
}

/// The department whose offers the tab opens on: the first where I may
/// appoint CRs (a president's own).
String? defaultDept(String campus) =>
    deptsReached(Capability.appointCrs, campus).firstOrNull;

/// The Volunteers tab's "All departments" choice, for wider reach.
const allDepts = 'all';

/// Open offers in [depts] of [campus] this term, by course. A course is in
/// one department, so the maps merge without clashes.
Future<Map<String, List<Volunteer>>> offersIn(
  String campus,
  List<String> depts,
) async {
  final store = ContactStore(roleStore!);
  final term = currentTerm(DateTime.now());
  final each = await Future.wait([
    for (final d in depts) store.offers(campus, d, term: term),
  ]);
  return {for (final m in each) ...m};
}

/// The saved [offersIn]; null if any department is not saved.
Map<String, List<Volunteer>>? peekOffersIn(String campus, List<String> depts) {
  final store = ContactStore(roleStore!);
  final term = currentTerm(DateTime.now());
  final out = <String, List<Volunteer>>{};
  for (final d in depts) {
    final m = store.peekOffers(campus, d, term: term);
    if (m == null) return null;
    out.addAll(m);
  }
  return out;
}

int _count(Map<String, List<Volunteer>> byCourse) =>
    byCourse.values.fold<int>(0, (n, l) => n + l.length);

/// Open offers the Volunteers tab starts on, for its label: every department
/// I reach (one for a president).
Future<int> openOffers(String campus) async {
  final depts = deptsReached(Capability.appointCrs, campus);
  if (depts.isEmpty || roleStore == null) return 0;
  return _count(await offersIn(campus, depts));
}

/// The saved [openOffers]; null when not saved.
int? peekOpenOffers(String campus) {
  final depts = deptsReached(Capability.appointCrs, campus);
  if (depts.isEmpty || roleStore == null) return 0;
  return switch (peekOffersIn(campus, depts)) {
    final m? => _count(m),
    null => null,
  };
}

/// Roster › Volunteers (§16.3 fix 16): open CR offers in a department, by
/// course. Copy a message for the course's WhatsApp group, appoint, or
/// dismiss.
class VolunteersTab extends StatefulWidget {
  const VolunteersTab({super.key, required this.campus, this.onChanged});
  final String campus;

  /// Called after an offer is dismissed or a CR is appointed so the parent
  /// tab's open-offer count refreshes immediately.
  final VoidCallback? onChanged;

  @override
  State<VolunteersTab> createState() => _VolunteersTabState();
}

class _VolunteersTabState extends State<VolunteersTab> {
  /// Wider reach opens on every department at once; a president on theirs.
  late String? _dept =
      _depts.length > 1 ? allDepts : defaultDept(widget.campus);

  /// The row picked from the shared department list; its label.
  Branch? _branch;
  int _loads = 0;

  ContactStore get _store => ContactStore(roleStore!);

  List<String> get _depts => deptsReached(Capability.appointCrs, widget.campus);

  String _message(String courseId, List<Volunteer> offers) {
    final dept = _dept == allDepts ? deptOf(courseId) : _dept!;
    // Display: the name the message is signed with.
    final pres =
        myRoles.value.presidencies
            .where((g) => g.campus == widget.campus && g.scope == dept)
            .firstOrNull;
    return volunteerMessage(
      courseCode: courseId,
      courseTitle:
          catalog.master.where((m) => m.id == courseId).firstOrNull?.title ??
          '',
      volunteers: [for (final v in offers) v.name],
      deadline: deadlineText(defaultDeadline(DateTime.now())),
      presidentName: pres?.name ?? roleStore!.myName,
      departmentName: departments[dept]?.name ?? dept,
      deptKey: dept,
      campusName: campusName(widget.campus),
    );
  }

  Future<void> _act(Future<void> Function() f, String done) async {
    try {
      await f();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(done)));
      setState(() => _loads++);
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(problem(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final dept = _dept;
    if (dept == null) {
      return const Note('Volunteers reach department presidents.');
    }
    final depts = dept == allDepts ? _depts : [dept];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_depts.length > 1) ...[
          // The shared department list, as Open as and Merge show it.
          SelectRow(
            text:
                dept == allDepts
                    ? 'All departments'
                    : '${branchName(_branch ?? (dept: dept, programme: null))} · '
                        '${branchCodes(_branch ?? (dept: dept, programme: null))}',
            onTap: () async {
              final v = await showModalBottomSheet<Branch>(
                context: context,
                isScrollControlled: true,
                builder:
                    (_) => DeptSheet(
                      campus: widget.campus,
                      selected: dept == allDepts ? allBranch : _branch,
                      only: _depts,
                      all: true,
                    ),
              );
              if (v == null || !mounted) return;
              setState(() {
                _branch = v;
                _dept = v.dept;
              });
            },
          ),
          const SizedBox(height: Space.sm),
        ],
        Loaded<Map<String, List<Volunteer>>>(
          cacheKey: 'volunteers|${widget.campus}|$dept|${currentTerm(DateTime.now())}',
          key: ValueKey('$dept|$_loads'),
          load: () => offersIn(widget.campus, depts),
          peek: () => peekOffersIn(widget.campus, depts),
          builder: (context, byCourse, _) {
            if (byCourse.isEmpty) {
              return Note(
                'No open offers in '
                '${dept == allDepts ? 'any department' : dept}. Students '
                'volunteer from Representatives when a course has no CR.',
              );
            }
            final courses = byCourse.keys.toList()..sort();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final c in courses) ...[
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(15, 6, 6, 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '$c · ${byCourse[c]!.length} '
                                  'offer${byCourse[c]!.length == 1 ? '' : 's'}',
                                  style: TypeScale.body.copyWith(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: p.text,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip:
                                    byCourse[c]!.length == 1
                                        ? 'Copy the objection notice'
                                        : 'Copy the election notice',
                                icon: Icon(
                                  Icons.content_paste_rounded,
                                  size: 19,
                                  color: p.icon,
                                ),
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(
                                      text: _message(c, byCourse[c]!),
                                    ),
                                  );
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Copied. Edit it in WhatsApp before '
                                        'sending.',
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        for (final (i, v) in byCourse[c]!.indexed) ...[
                          if (i > 0) const CardDivider(),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(15, 8, 15, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                NameEmail(v.name, shortEmail(v.email)),
                                if (v.createdAt != null)
                                  Text(
                                    'Offered ${ago(v.createdAt)}',
                                    style: TypeScale.caption.copyWith(
                                      color: p.textMuted,
                                    ),
                                  ),
                                const SizedBox(height: Space.sm),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    PillButton(
                                      label: 'Appoint as CR',
                                      selected: true,
                                      onPressed: () async {
                                        await Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder:
                                                (_) => AdminGrant(
                                                  prefill: (
                                                    role: GrantRole.course,
                                                    email: v.email,
                                                    scope: c,
                                                  ),
                                                  closeOffers: [
                                                    for (final o
                                                        in byCourse[c]!)
                                                      o.id,
                                                  ],
                                                ),
                                          ),
                                        );
                                        if (mounted) {
                                          setState(() => _loads++);
                                          widget.onChanged?.call();
                                        }
                                      },
                                    ),
                                    PillButton(
                                      label: 'Dismiss',
                                      onPressed:
                                          () => _act(
                                            () => _store.dismiss(v),
                                            'Dismissed.',
                                          ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: Space.sm),
        Note(
          'The message proposes an election for several offers and an '
          'objection notice for one. Pointer sends nothing and records '
          'nothing; appoint here once the group has decided. Offers close '
          'when the term ends.',
        ),
      ],
    );
  }
}
