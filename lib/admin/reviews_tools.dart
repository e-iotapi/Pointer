import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/admin/course_tools.dart';
import 'package:cgpa_calculator/admin/gate_switch.dart';
import 'package:cgpa_calculator/admin/open_as.dart';
import 'package:cgpa_calculator/admin/widgets.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/icon_tile.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/reviews/gate_state.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/count_badge.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'package:cgpa_calculator/admin/views/admin_reviews_tools_view.g.dart';
import 'package:cgpa_calculator/admin/views/admin_reviews_tools_view_model.g.dart';

/// Board `Rl_Reviews`: Controls › Reviews. Campus pills, then one group:
/// review moderation (department, then its queue) and the compulsory-reviews
/// switch page for the picked campus, with its ON/OFF state.
class ReviewsToolsPage extends StatefulWidget {
  const ReviewsToolsPage({super.key});

  @override
  State<ReviewsToolsPage> createState() => _ReviewsToolsPageState();
}

class _ReviewsToolsPageState extends State<ReviewsToolsPage> {
  String _campus = firstReachedCampus(reviewsCaps);

  Future<void> _push(String location, Widget page) async {
    await openRoute(context, location, () => page);
    // The switch page may have turned the gate on or off.
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    bool can(Capability c) => effectiveRoles.reach(c).isNotEmpty;
    final rows = [
      if (can(Capability.moderateReviews))
              CardRow(
                leading: IconTile(Icons.rate_review_outlined),
                title: 'Review moderation',
                subtitle: 'Pick a department, then its queue',
                minHeight: 58,
                onTap:
                    () => _push(
                      Routes.reviewsDept(_campus),
                      ViewAsDeptPage(
                        tools: true,
                        reviews: true,
                        campus: _campus,
                      ),
                    ),
              ),
      if (can(Capability.reviewGateSwitch))
              CardRow(
                leading: IconTile(Icons.lock_outline_rounded),
                title: 'Compulsory reviews',
                subtitle: 'Lock reviews until electives are reviewed',
                minHeight: 58,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FutureBuilder<GateInfo?>(
                      key: ValueKey(_campus),
                      future: roleStore == null ? null : gateInfo(_campus),
                      initialData: peekGateInfo(_campus),
                      builder: (_, snap) {
                        final on = snap.data?.on;
                        if (on == null) return const SizedBox.shrink();
                        return on
                            ? const CountBadge('ON', tone: CountTone.on)
                            : const CountBadge('OFF', tone: CountTone.neutral);
                      },
                    ),
                    Icon(Icons.chevron_right_rounded, color: p.textMuted),
                  ],
                ),
                onTap:
                    () => _push(
                      Routes.reviewsGate(_campus),
                      GateSwitchPage(campus: _campus),
                    ),
              ),
    ];
    return PageFrame(
      header: const AdminReviewsToolsView(
        state: AdminReviewsToolsData(),
        actions: AdminReviewsToolsActions(),
      ),
      children: [
        if (effectiveRoles.owner)
          CampusPills(
            campus: _campus,
            onSelected: (c) => setState(() => _campus = c),
          )
        else
          SectionLabel(campusName(_campus)),
        const SizedBox(height: Space.sm),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, r) in rows.indexed) ...[
                if (i > 0) const CardDivider(),
                r,
              ],
            ],
          ),
        ),
        const Note(
          'Moderation hides or restores a review and is logged with your name. '
          'Compulsory reviews applies to the whole campus.',
        ),
      ],
    );
  }
}
