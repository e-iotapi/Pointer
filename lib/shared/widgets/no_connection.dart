import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/icon_tile.dart';
import 'package:flutter/material.dart';

part 'no_connection.style.g.dart';

/// What a server-only screen (reviews, resources, a course page) shows when
/// it is offline and has no saved copy: says so plainly and offers Try again.
class NoConnection extends StatelessWidget {
  const NoConnection({super.key, required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final s = AppStyle.of(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: NoConnectionStyle.padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const IconTile(Icons.cloud_off_rounded, amber: true),
            const SizedBox(height: NoConnectionStyle.iconGap),
            Text(
              'No connection',
              textAlign: TextAlign.center,
              style: NoConnectionStyle.title(
                s,
              ).copyWith(color: NoConnectionStyle.titleInk(p)),
            ),
            const SizedBox(height: NoConnectionStyle.titleGap),
            Text(
              'This needs the internet and has not been saved on this device '
              'yet.',
              textAlign: TextAlign.center,
              style: NoConnectionStyle.body(
                s,
              ).copyWith(color: NoConnectionStyle.bodyInk(p)),
            ),
            const SizedBox(height: NoConnectionStyle.buttonGap),
            PrimaryButton(label: 'Try again', onPressed: onRetry),
          ],
        ),
      ),
    );
  }
}
