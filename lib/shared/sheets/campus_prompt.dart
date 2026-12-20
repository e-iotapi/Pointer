import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// What an empty More page shows when `viewCampus` is null: a row to pick
/// one (an owner's address names no campus). The page is rebuilt on return.
Widget campusPrompt(BuildContext context) => Column(
  children: [
    const Note('Your address names no campus. Pick one to preview.'),
    AppCard(
      padding: EdgeInsets.zero,
      child: CardRow(
        title: 'Choose a campus',
        onTap: () async {
          final router = GoRouter.of(context);
          final where = router.state.uri.toString();
          if (await router.push<String>(Routes.previewCampus) != null) {
            router.pushReplacement(where);
          }
        },
      ),
    ),
  ],
);
