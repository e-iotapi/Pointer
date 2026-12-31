import 'package:cgpa_calculator/features/resources/resources_common.dart';
import 'package:cgpa_calculator/features/resources/resources_controller.dart';
import 'package:cgpa_calculator/shared/sheets/link_row.dart';
import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/shared/sheets/contribute_prompt.dart';
import 'package:cgpa_calculator/core/contrib/link_depts.dart';
import 'package:cgpa_calculator/core/storage/bookmarks.dart';
import 'package:cgpa_calculator/features/resources/bookmarks_page.dart';
import 'package:cgpa_calculator/features/resources/resource_courses_page.dart';
import 'package:cgpa_calculator/features/resources/resource_degree_page.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/features/resources/views/res_home_view.g.dart';
import 'package:cgpa_calculator/features/resources/views/res_home_view_model.g.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/shared/sheets/campus_prompt.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:flutter/material.dart';

/// Board `Resources` (§10.4): a card per degree, then Course resources.
class ResourcesPage extends StatefulWidget {
  const ResourcesPage({super.key});

  @override
  State<ResourcesPage> createState() => _ResourcesPageState();
}

class _ResourcesPageState extends State<ResourcesPage> {
  final _c = ResourcesController();
  final _searchT = SearchTelemetry('resources');

  String get _q => _c.q;

  void _open(Resource r) {
    _c.picked(r);
    _searchT.tapped();
    openResource(r);
  }

  @override
  void dispose() {
    _searchT.done();
    _c.dispose();
    super.dispose();
  }

  List<Widget> _found(String campus) {
    final p = AppPalette.of(context);
    if (_c.links == null) return const [Note('Searching…')];
    final found = _c.results();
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
    _c.addListener(() {
      _searchT.typed(_q, _c.links == null ? 0 : _c.results().length);
      if (mounted) setState(() {});
    });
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
    // Stabilize SearchBox and its subtree so toggling between home cards and
    // search results on the first keystroke never drops a character on web.
    return PopScope(
      canPop: _q.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        FocusManager.instance.primaryFocus?.unfocus();
        _c.clear();
      },
      child: Loaded<List<ResourceDegreeData>>(
      serverOnly: true,
      // A reopen shows the last links at once and refreshes behind them.
      cacheKey: degreesKey(campus),
      load: loadDegrees,
      peek: peekDegrees,
      builder:
          (context, degrees, reload) => PageFrame(
            header: ResHomeView(
              state: ResHomeData(
                eyebrow: resourcesEyebrow(campus, dual: dual),
              ),
              actions: const ResHomeActions(),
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
                  key: const ValueKey('resources-search'),
                  controller: _c.search,
                  hint: 'Search notes, papers, courses',
                  onChanged: (_) => _c.typed(campus),
                ),
                const SizedBox(height: Space.sm),
                // Single child slot keeps SearchBox's sibling list identical
                // across empty <-> non-empty queries on Flutter web.
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children:
                      _q.isNotEmpty
                          ? _found(campus)
                          : [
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
                ),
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
