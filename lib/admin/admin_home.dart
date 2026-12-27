import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/shared/widgets/tier_tag.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/analytics/analytics_store.dart';
import 'package:cgpa_calculator/core/analytics/worker_analytics.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/count_badge.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/admin/views/admin_home_view.g.dart';
import 'package:cgpa_calculator/admin/views/admin_home_view_model.g.dart';
import 'package:flutter/material.dart';

export 'package:cgpa_calculator/admin/admin_home_parts.dart'
    show controlsNewUntil, termSpan;

/// Board `AdminHome` (§10.2). The layout is generated (`m_admin_home`); the
/// scope card and the tiles are code-owned parts in `admin_home_parts.dart`.
class AdminHome extends StatelessWidget {
  const AdminHome({super.key});

  @override
  Widget build(BuildContext context) =>
      const AdminHomeView(state: AdminHomeData(), actions: AdminHomeActions());
}

/// "1,240".
String _thousands(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// Owners only (§4, "Publishing, analytics"): Controls' structure over the
/// sampled day docs and exact people counts (docs/topics/04_quota_and_perf.md). Rows of
/// numbers, no charts; about 40 reads an open.
class SiteAnalytics extends StatefulWidget {
  const SiteAnalytics({super.key, this.now, this.loadWorker});

  /// Fixed in render tests, so the dates do not move daily.
  final DateTime? now;

  /// Optional override for fetching the Worker D1 telemetry summary in tests.
  final Future<WorkerAnalyticsSummary?> Function({int days, String? campus})?
  loadWorker;

  @override
  State<SiteAnalytics> createState() => _SiteAnalyticsState();
}

class _SiteAnalyticsState extends State<SiteAnalytics> {
  String? _campus;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final store = AnalyticsStore(roleStore!.db);
    return Loaded<(PeopleCounts, List<DayCounts>, WorkerAnalyticsSummary?)>(
      cacheKey: 'admin-home|$_campus',
      key: ValueKey(_campus),
      load: () async {
        final workerFn =
            widget.loadWorker ??
            ({int days = 30, String? campus}) =>
                fetchWorkerAnalytics(days: days, campus: campus);
        final r = await Future.wait<Object?>([
          store.counts(campus: _campus, now: widget.now),
          store.days(30, campus: _campus, now: widget.now),
          workerFn(days: 30, campus: _campus).then<WorkerAnalyticsSummary?>(
            (v) => v,
            onError: (Object _) => null,
          ),
        ]);
        return (
          r[0] as PeopleCounts,
          r[1] as List<DayCounts>,
          r[2] as WorkerAnalyticsSummary?,
        );
      },
      peek: () {
        final counts = store.peekCounts(campus: _campus);
        final days = store.peekDays(30, campus: _campus);
        return counts == null || days == null ? null : (counts, days, null);
      },
      builder: (context, data, _) {
        final (people, days, worker) = data;
        final today = days.first;
        final peakDay = days.fold<DayCounts?>(
          null,
          (b, d) => d.dau > 0 && (b == null || d.dau > b.dau) ? d : b,
        );
        Widget rows(List<Widget> children) => AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, c) in children.indexed) ...[
                if (i > 0) const CardDivider(),
                c,
              ],
            ],
          ),
        );
        CardRow row(
          String title,
          String value, {
          String? subtitle,
          bool peak = false,
        }) => CardRow(
          title: title,
          subtitle: subtitle,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (peak) ...[
                const CountBadge('PEAK', tone: CountTone.on),
                const SizedBox(width: Space.xs),
              ],
              Text(
                value,
                style: TypeScale.body.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        );
        String day(String d) {
          final t = DateTime.parse(d);
          const w = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
          const m = [
            'Jan',
            'Feb',
            'Mar',
            'Apr',
            'May',
            'Jun',
            'Jul',
            'Aug',
            'Sep',
            'Oct',
            'Nov',
            'Dec',
          ];
          return '${w[t.weekday - 1]} ${t.day} ${m[t.month - 1]}';
        }

        final hours =
            today.hours.entries.toList()
              ..sort((a, b) => a.key.compareTo(b.key));
        return PageFrame(
          header: const PageHeader(
            eyebrow: 'OWNERS ONLY',
            title: 'Site analytics',
          ),
          children: [
            ChoicePills<String?>(
              values: const [null, ...campuses],
              selected: _campus,
              label: (c) => c == null ? 'All campuses' : campusName(c),
              onSelected: (c) => setState(() => _campus = c),
            ),
            const SizedBox(height: Space.sm),
            Container(
              padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
              decoration: BoxDecoration(
                color: p.navBackground,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const TierTag('TODAY'),
                  const SizedBox(height: Space.sm),
                  Text(
                    'About ${_thousands(today.dau)} active · '
                    '${_thousands(people.users)} users · '
                    '${_thousands(people.newToday)} new',
                    style: TypeScale.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: p.isDark ? p.text : p.onInverse,
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    today.peak == null
                        ? 'No sampled activity yet today.'
                        : 'Busiest so far ${today.peak!.key}:00, '
                            'about ${_thousands(today.peak!.value)} opens.',
                    style: TypeScale.caption.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      height: 1.45,
                      color: p.navIcon,
                    ),
                  ),
                ],
              ),
            ),
            const SectionLabel('Users'),
            rows([
              row('Signed up', _thousands(people.users)),
              row('New this week', _thousands(people.newWeek)),
              row(
                'Active this week',
                _thousands(people.week),
                subtitle: 'Seen in the last 7 days, give or take a week',
              ),
              row('Active this month', _thousands(people.month)),
            ]),
            const SectionLabel('Daily actives, last 30 days'),
            rows([
              for (final d in days)
                row(day(d.day), _thousands(d.dau), peak: d == peakDay),
            ]),
            if (hours.isNotEmpty) ...[
              const SectionLabel('Today by hour'),
              rows([
                for (final h in hours)
                  row(
                    '${h.key}:00',
                    _thousands(h.value),
                    peak: h.key == today.peak?.key,
                  ),
              ]),
            ],
            if (worker != null) ...[
              const SectionLabel('Worker telemetry, last 30 days'),
              rows([
                row('Total events', _thousands(worker.totalEvents)),
                for (final e in (worker.totalsByEvent.entries.toList()
                  ..sort((a, b) => b.value.compareTo(a.value))))
                  row(e.key, _thousands(e.value)),
              ]),
              if (worker.topScreens.isNotEmpty) ...[
                const SectionLabel('Top screens'),
                rows([
                  for (final s in worker.topScreens.take(10))
                    row(s.name, _thousands(s.count)),
                ]),
              ],
              if (worker.topActions.isNotEmpty) ...[
                const SectionLabel('Top actions'),
                rows([
                  for (final a in worker.topActions.take(10))
                    row(a.name, _thousands(a.count)),
                ]),
              ],
              if (worker.funnels.isNotEmpty) ...[
                const SectionLabel('Funnels'),
                rows([
                  for (final f in worker.funnels.take(10))
                    row(f.name, _thousands(f.count)),
                ]),
              ],
              if (worker.errors.isNotEmpty) ...[
                const SectionLabel('Errors'),
                rows([
                  for (final err in worker.errors.take(10))
                    row(err.name, _thousands(err.count)),
                ]),
              ],
            ],
            const SizedBox(height: Space.sm),
            Notice(
              text: TextSpan(
                text:
                    worker == null
                        ? 'Active counts are estimates from 1 in 20 people a '
                            'day, in India time. User counts are exact.'
                        : 'Active counts are estimates from 1 in 20 people a '
                            'day, in India time. User counts are exact. '
                            'Telemetry rows come from anonymous Worker D1 '
                            'aggregates (zero PII).',
              ),
            ),
          ],
        );
      },
    );
  }
}
