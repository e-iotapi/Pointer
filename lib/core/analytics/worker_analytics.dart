/// Owner-only Worker analytics summary (`GET /analytics/summary`).
library;

import 'package:cgpa_calculator/core/shared_feed/shared_feed.dart';

/// One ranked telemetry name + count row from D1 `telemetry_daily`.
typedef RankedMetric = ({String name, int count});

/// One day's aggregated telemetry total.
typedef DailyMetric = ({String day, int total, Map<String, int> byEvent});

/// Decoded response from `GET /analytics/summary?days=N&campus=C`.
class WorkerAnalyticsSummary {
  const WorkerAnalyticsSummary({
    required this.days,
    required this.campus,
    this.totalsByEvent = const {},
    this.topScreens = const [],
    this.topActions = const [],
    this.funnels = const [],
    this.errors = const [],
    this.dailySeries = const [],
  });

  final int days;
  final String campus;
  final Map<String, int> totalsByEvent;
  final List<RankedMetric> topScreens;
  final List<RankedMetric> topActions;
  final List<RankedMetric> funnels;
  final List<RankedMetric> errors;
  final List<DailyMetric> dailySeries;

  int get totalEvents =>
      totalsByEvent.values.fold(0, (sum, count) => sum + count);

  static WorkerAnalyticsSummary fromMap(Map<String, dynamic> m) {
    List<RankedMetric> ranked(Object? raw) => [
      if (raw is List)
        for (final item in raw)
          if (item is Map && item['name'] is String && item['count'] is num)
            (name: item['name'] as String, count: (item['count'] as num).toInt()),
    ];
    final totals = <String, int>{};
    if (m['totalsByEvent'] case final Map rawTotals) {
      for (final e in rawTotals.entries) {
        if (e.value is num) totals['${e.key}'] = (e.value as num).toInt();
      }
    }
    final series = <DailyMetric>[
      if (m['dailySeries'] is List)
        for (final item in m['dailySeries'] as List)
          if (item is Map && item['day'] is String && item['total'] is num)
            (
              day: item['day'] as String,
              total: (item['total'] as num).toInt(),
              byEvent: {
                if (item['byEvent'] is Map)
                  for (final e in (item['byEvent'] as Map).entries)
                    if (e.value is num) '${e.key}': (e.value as num).toInt(),
              },
            ),
    ];
    return WorkerAnalyticsSummary(
      days: (m['days'] as num?)?.toInt() ?? 30,
      campus: m['campus'] as String? ?? 'all',
      totalsByEvent: totals,
      topScreens: ranked(m['topScreens']),
      topActions: ranked(m['topActions']),
      funnels: ranked(m['funnels']),
      errors: ranked(m['errors']),
      dailySeries: series,
    );
  }
}

/// Fetches the owner-only D1 telemetry summary from the Worker.
/// Returns `null` when the Worker is unset, offline, unauthorised, or failing.
Future<WorkerAnalyticsSummary?> fetchWorkerAnalytics({
  int days = 30,
  String? campus,
  SharedFeed? feed,
}) async {
  final clamped = days.clamp(1, 90);
  final campusQuery =
      campus == null || campus.isEmpty
          ? ''
          : '&campus=${Uri.encodeQueryComponent(campus)}';
  final json = await (feed ?? sharedFeed).getJson(
    '/analytics/summary?days=$clamped$campusQuery',
    ignoreSkipWorker: true,
  );
  if (json == null) return null;
  try {
    return WorkerAnalyticsSummary.fromMap(json);
  } on Object {
    return null;
  }
}
