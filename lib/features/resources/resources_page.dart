import 'package:cgpa_calculator/features/resources/resources_common.dart';
import 'package:cgpa_calculator/shared/sheets/link_row.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:cgpa_calculator/core/catalog/course_labels.dart';
import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/core/resources/link_search.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/features/contribute/contribute_widgets.dart';
import 'package:cgpa_calculator/features/contribute/add_page.dart';
import 'package:cgpa_calculator/core/contrib/link_depts.dart';
import 'package:cgpa_calculator/core/storage/bookmarks.dart';
import 'package:cgpa_calculator/features/resources/bookmarks_page.dart';
import 'package:cgpa_calculator/features/resources/resource_courses_page.dart';
import 'package:cgpa_calculator/features/resources/resource_degree_page.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/shared/sheets/campus_prompt.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:flutter/material.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';

/// Board `Resources` (§10.4): a card per degree, then Course resources.
class ResourcesPage extends StatefulWidget {
  const ResourcesPage({super.key});

  @override
  State<ResourcesPage> createState() => _ResourcesPageState();
}

class _ResourcesPageState extends State<ResourcesPage> {
  final _search = TextEditingController();
  final _learner = QueryLearner();
  List<Resource>? _links;

  String get _q => _search.text.trim();

  List<Resource> _results() => searchLinks(
    _links ?? const [],
    _q,
    also: queryPhrases(_q).skip(1).toList(),
    learner: _learner,
    courseTitle: courseTitle,
    departmentName: departmentName,
  );

  void _typed(String campus) {
    setState(() {});
    _links ??= resourceStore?.peekAll(campus);
    if (_links == null) {
      resourceStore?.all(campus).then((l) {
        if (mounted) setState(() => _links = l);
      }, onError: (Object _) {});
    }
  }

  void _open(Resource r) {
    _learner.picked(r.id);
    openUrl(r.url);
  }

  @override
  void dispose() {
    _learner.dispose();
    _search.dispose();
    super.dispose();
  }

  List<Widget> _found(String campus) {
    final p = AppPalette.of(context);
    if (_links == null) return const [Note('Searching…')];
    final found = _results();
    if (found.isEmpty) return [Note('No links match “$_q”.')];
    return [
      AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final (i, r) in found.take(60).indexed) ...[
              if (i > 0) Divider(height: 1, indent: 15, color: p.divider),
              LinkRow(
                r: r,
                tag: r.courseIds.isEmpty ? r.department : r.courseIds.first,
                onTap: () => _open(r),
              ),
            ],
          ],
        ),
      ),
    ];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeShowContributePrompt(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final campus = viewCampus();
    final dual = isDualDegree();
    // Back with a search open closes the search, not the page (owner,
    // 2026-10-06).
    return PopScope(
      canPop: _q.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _search.clear();
        FocusManager.instance.primaryFocus?.unfocus();
        setState(() {});
      },
      child: Loaded<List<ResourceDegreeData>>(
      // A reopen shows the last links at once and refreshes behind them.
      cacheKey: degreesKey(campus),
      load: loadDegrees,
      peek: peekDegrees,
      builder:
          (context, degrees, reload) => PageFrame(
            header: PageHeader(
              eyebrow: resourcesEyebrow(campus, dual: dual),
              title: 'Resources',
            ),
            // Asks the department or the course; no default (owner,
            // 2026-10-06).
            bottom:
                campus == null || linkDepts(campus).isEmpty
                    ? null
                    : BottomAction(
                      child: PrimaryButton(
                        label: 'Add a link',
                        icon: Icons.add_rounded,
                        onPressed: () async {
                          await openRoute(
                            context,
                            Routes.contributeAdd,
                            () => const AddPage(),
                          );
                          reload();
                        },
                      ),
                    ),
            children: [
              if (roleStore == null)
                const Note('Sign in with your BITS account to see resources.')
              else if (campus == null)
                campusPrompt(context)
              else ...[
                SearchBox(
                  controller: _search,
                  hint: 'Search notes, papers, courses',
                  onChanged: (_) => _typed(campus),
                ),
                const SizedBox(height: Space.sm),
                if (_q.isNotEmpty)
                  ..._found(campus)
                else ...[
                for (final (i, d) in degrees.indexed) ...[
                  if (i > 0) const SizedBox(height: 9),
                  _ResourceCard(
                    code: d.code,
                    second: i > 0,
                    title: programmeName(d.code),
                    subtitle: 'Department links, notes and papers',
                    onTap:
                        () => openRoute(
                          context,
                          Routes.resourceDegree(d.code),
                          () => ResourceDegreePage(code: d.code),
                        ),
                  ),
                ],
                const SizedBox(height: 9),
                _ResourceCard(
                  icon: Icons.bookmark_border_rounded,
                  title: 'Bookmarked',
                  subtitle: switch (bookmarks.value.length) {
                    0 => 'Tap the bookmark on any link to keep it here',
                    1 => '1 link you saved',
                    final n => '$n links you saved',
                  },
                  // The count is redrawn on the way back.
                  onTap: () async {
                    await openRoute(
                      context,
                      Routes.resourceBookmarks,
                      () => const BookmarksPage(),
                    );
                    if (mounted) setState(() {});
                  },
                ),
                const SizedBox(height: 9),
                _ResourceCard(
                  icon: Icons.menu_book_outlined,
                  title: 'Course resources',
                  subtitle: 'Links for one course, with its CR’s contact',
                  onTap:
                      () => openRoute(
                        context,
                        Routes.resourceCourses,
                        () => const ResourceCoursesPage(),
                      ),
                ),
                ],
              ],
            ],
          ),
    ),
    );
  }
}

/// The More tab's card, with a degree code or an icon in the tile.
class _ResourceCard extends StatelessWidget {
  const _ResourceCard({
    this.code,
    this.second = false,
    this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String? code;
  final bool second;
  final IconData? icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final (fill, ink) =
        second
            ? (p.inverse, p.isDark ? p.onInverse : p.hero)
            : (p.hero, p.onHero);
    return Material(
      color: p.surface,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child:
                      code != null
                          ? Text(
                            code!,
                            style: TypeScale.label.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: ink,
                            ),
                          )
                          : Icon(icon, size: 21, color: ink),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TypeScale.body.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: p.text,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TypeScale.caption.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          height: 1.35,
                          color: p.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, color: p.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
