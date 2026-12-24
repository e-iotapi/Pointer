import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

part 'not_found_page.style.g.dart';

/// The router's `errorBuilder` (T3.4): a plain, on-brand page for a bad
/// link, never the exception's own text.
class NotFoundPage extends StatelessWidget {
  const NotFoundPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return PageFrame(
      header: const PageHeader(
        eyebrow: 'POINTER',
        title: "This page doesn't exist",
        leading: false,
      ),
      children: [
        Padding(
          padding: NotFoundPageStyle.padding,
          child: Text(
            'The link may be old, or the page moved.',
            style: NotFoundPageStyle.body(
              AppStyle.of(context),
            ).copyWith(height: 1.45, color: NotFoundPageStyle.ink(p)),
          ),
        ),
        const SizedBox(height: NotFoundPageStyle.buttonGap),
        PrimaryButton(label: 'Home', onPressed: () => context.go(Routes.home)),
      ],
    );
  }
}
