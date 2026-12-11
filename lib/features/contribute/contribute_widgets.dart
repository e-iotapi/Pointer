import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/features/contribute/apply_page.dart';
import 'package:cgpa_calculator/core/contrib/contribute_state.dart';
import 'package:cgpa_calculator/shared/widgets/icon_dialog.dart' show SheetButton;
import 'package:flutter/material.dart';

/// The first Resources open of a session offers to become a contributor, to
/// anyone who has not applied (or was declined). In-memory flag, no print.
/// Off in widget tests, like [contributePromptShown].
bool reviewsPromptOff = false;

Future<void> maybeShowContributePrompt(
  BuildContext context, {
  bool reviews = false,
}) async {
  // Reviews asks on every open (owner, 2026-10-06); elsewhere once a run.
  if ((reviews ? reviewsPromptOff : contributePromptShown) ||
      roleStore == null ||
      viewCampus() == null) {
    return;
  }
  if (contributesDirectly) return;
  if (!reviews) contributePromptShown = true;
  await refreshContribState();
  if (!context.mounted) return;
  final s = contribState.value;
  if (s != ContribState.none && s != ContribState.declined) return;
  final apply = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    barrierColor: Colors.black.withValues(alpha: .34),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
    ),
    builder: (_) => _PromptSheet(reviews: reviews),
  );
  if (apply == true && context.mounted) {
    openRoute(context, Routes.contributeApply, () => const ApplyPage());
  }
}

/// Board `PfContribPrompt`: the offer, with Not now and Apply now.
class _PromptSheet extends StatelessWidget {
  const _PromptSheet({this.reviews = false});

  /// The Reviews copy: points for reviews, and the leaderboard.
  final bool reviews;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 34),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: p.outline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 13),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Contribute to the Community Now',
                        style: TypeScale.title.copyWith(
                          fontSize: 21,
                          letterSpacing: -0.5,
                          color: p.text,
                        ),
                      ),
                      Text(
                        'Become a Contributor',
                        style: TypeScale.caption.copyWith(
                          fontSize: 11.5,
                          color: p.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Material(
                  color: p.chipFill,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.pop(context, false),
                    child: SizedBox.square(
                      dimension: 44,
                      child: Icon(Icons.close_rounded, size: 20, color: p.text),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 13),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                reviews
                    ? 'Become a contributor and claim a username to show up on '
                        'the leaderboard. You earn 2 points for every course '
                        'review and 4 for each approved link you share.'
                    : 'Share links to notes, papers and handouts for any course '
                        'on your campus. Approvers confirm each link within 15 '
                        'days. You earn 4 points for each approved link.',
                style: TypeScale.caption.copyWith(
                  fontSize: 12,
                  height: 1.45,
                  color: p.textMuted,
                ),
              ),
            ),
            if (!reviews) const Note('Shown once each time you open the app.'),
            const SizedBox(height: 30),
            Row(
              children: [
                Expanded(
                  child: SheetButton(
                    'Not now',
                    onTap: () => Navigator.pop(context, false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SheetButton(
                    'Apply now',
                    ink: true,
                    onTap: () => Navigator.pop(context, true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
