import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/admin/dept_list.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:flutter/material.dart';

/// Every department, the chosen one ticked.
/// The shared department list ([deptBranches]) as a sheet: a row per
/// branch, so ELEC shows as its four branches. Pops the [Branch].
/// The [DeptSheet] row that stands for every listed department.
const Branch allBranch = (dept: 'all', programme: null);

class DeptSheet extends StatelessWidget {
  const DeptSheet({
    super.key,
    required this.campus,
    this.selected,
    this.only,
    this.gen = false,
    this.all = false,
  });

  /// Whether to start the list with "All departments" ([allBranch]).
  final bool all;

  /// Whether to start the list with Electives (GEN, B2) when [only] is null.
  final bool gen;

  /// Whose departments to list ([campusBranches]); null lists them all.
  final String? campus;
  final Branch? selected;

  /// Of those, the departments to offer; every one when null.
  final List<String>? only;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.92,
      builder:
          (context, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.outline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 11),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  'Department',
                  style: TypeScale.title.copyWith(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: Space.sm),
              FutureBuilder<List<Branch>>(
                future: campusBranches(campus),
                initialData: campusBranchesNow(campus),
                builder: (context, snap) {
                  // Board DeptSheetAppoint: Electives first.
                  final rows = [
                    if (all) allBranch,
                    if (only?.contains(genDept) ?? gen)
                      (dept: genDept, programme: null),
                    for (final b in snap.data ?? const <Branch>[])
                      if (b.dept != genDept &&
                          (only == null || only!.contains(b.dept)))
                        b,
                  ];
                  if (!snap.hasData) return const SizedBox(height: 120);
                  if (rows.isEmpty) {
                    return const Note('No departments on this campus yet.');
                  }
                  return AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final (i, b) in rows.indexed) ...[
                          if (i > 0) const CardDivider(),
                          CardRow(
                            title:
                                b == allBranch
                                    ? 'All departments'
                                    : branchName(b),
                            subtitle:
                                b == allBranch
                                    ? 'Every department listed below'
                                    : b.dept == genDept
                                    ? 'GEN · makes an Elective Contributor'
                                    : branchCodes(b),
                            titleLines: 2,
                            trailing:
                                b == selected
                                    ? Icon(Icons.check_rounded, color: p.text)
                                    : const SizedBox.shrink(),
                            onTap: () => Navigator.of(context).pop(b),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
    );
  }
}
