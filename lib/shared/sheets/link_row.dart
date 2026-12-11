import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/storage/bookmarks.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

/// One link: title, host and who added it; opens in the browser. [onReport]
/// adds the Report this link path (§6).
class LinkRow extends StatelessWidget {
  const LinkRow({
    super.key,
    required this.r,
    this.onReport,
    this.tag,
    this.trailing,
    this.onTap,
    this.showAdder = true,
    this.bookmark = true,
  });

  final Resource r;
  final VoidCallback? onReport;
  final String? tag;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showAdder;

  /// The bookmark button, on every link a student opens.
  final bool bookmark;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final by = r.addedByName.isEmpty ? '' : ' · added by ${r.addedByName}';
    return InkWell(
      onTap: onTap ?? () => openUrl(r.url),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: EdgeInsets.only(
            left: 15,
            right: onReport == null && !bookmark ? 15 : 4,
          ),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: p.surfaceSunken,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  switch (r.kind) {
                    'video' => Icons.play_circle_outline_rounded,
                    'doc' => Icons.description_outlined,
                    'folder' => Icons.folder_outlined,
                    _ => Icons.link_rounded,
                  },
                  size: 15,
                  color: p.icon,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              r.title,
                              style: TypeScale.body.copyWith(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (tag != null) ...[
                            const SizedBox(width: 6),
                            _InkTag(tag!),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${r.host}${showAdder ? by : ''}',
                        style: TypeScale.caption.copyWith(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w500,
                          color: p.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (trailing != null) trailing!,
              if (bookmark && trailing == null) BookmarkButton(r),
              if (onReport != null)
                SizedBox.square(
                  dimension: 44,
                  child: IconButton(
                    tooltip: 'More options for this link',
                    icon: Icon(Icons.more_horiz, size: 18, color: p.textMuted),
                    onPressed: onReport,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An 18 px ink tag with mint text: "FROM CS F301", or a course code.
class _InkTag extends StatelessWidget {
  const _InkTag(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: p.inverse,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          text,
          // Mint on ink reads in light; dark's ink is pale, so its own text.
          style: TypeScale.label.copyWith(
            fontSize: 8.5,
            color: p.isDark ? p.onInverse : p.hero,
          ),
        ),
      ),
    );
  }
}

/// The bookmark button on a link row.
class BookmarkButton extends StatelessWidget {
  const BookmarkButton(this.r, {super.key});
  final Resource r;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: bookmarks,
    builder: (context, m, _) {
      final on = m.containsKey(r.id);
      final p = AppPalette.of(context);
      return SizedBox.square(
        dimension: 44,
        child: IconButton(
          tooltip: on ? 'Remove bookmark' : 'Bookmark',
          icon: Icon(
            on ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
            size: 19,
            color: on ? p.text : p.textMuted,
          ),
          onPressed: () => toggleBookmark(r),
        ),
      );
    },
  );
}
