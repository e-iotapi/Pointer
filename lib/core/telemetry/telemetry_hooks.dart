/// GoRouter observer and key funnel helpers backed by [Telemetry].
library;

import 'package:cgpa_calculator/core/telemetry/telemetry.dart';
import 'package:flutter/widgets.dart';

/// Normalises a route name/path to a privacy-safe screen slug matching
/// `^[a-z0-9._:/-]{1,64}$`. Strips query params, fragments, emails, and
/// collapses dynamic segments (e.g. course IDs under `/reviews/...`).
String telemetryRouteName(String? raw) {
  if (raw == null || raw.isEmpty) return 'unknown';
  final noQuery = raw.split('?').first.split('#').first.toLowerCase();
  if (noQuery.contains('@')) return 'redacted';
  final cleaned =
      noQuery
          .replaceAll(RegExp(r'[^a-z0-9._:/-]'), '_')
          .replaceAll(RegExp(r'_+'), '_');
  if (cleaned.isEmpty) return 'unknown';
  final segs = cleaned.split('/').where((s) => s.isNotEmpty).toList();
  final safe =
      segs.isEmpty
          ? '/'
          : segs.length >= 2 &&
              const {
                'reviews',
                'resources',
                'courses',
                'maintain',
                'professor',
                'professors',
              }.contains(segs.first)
          ? '/${segs.first}/id'
          : '/${segs.join('/')}';
  return safe.length > 64 ? safe.substring(0, 64) : safe;
}

/// [NavigatorObserver] that emits `screen_view` events to [telemetry] without
/// recording URLs, query parameters, emails, or personal identifiers.
class TelemetryNavigatorObserver extends NavigatorObserver {
  TelemetryNavigatorObserver({Telemetry? sink}) : _sink = sink ?? telemetry;

  final Telemetry _sink;
  String? _last;

  void _record(Route<dynamic>? route) {
    final raw = route?.settings.name;
    if (raw == null || raw.isEmpty) return;
    final name = telemetryRouteName(raw);
    if (name == _last) return;
    _last = name;
    _sink.screenView(name);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _record(newRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record(previousRoute);
}

/// Key product funnel helpers (anonymous, allowlisted event names).
abstract final class TelemetryFunnels {
  static void erpImportStarted([Telemetry? sink]) =>
      (sink ?? telemetry).funnel('erp_import_started');

  static void erpImportCompleted({int? courseCount, Telemetry? sink}) =>
      (sink ?? telemetry).funnel(
        'erp_import_completed',
        props: courseCount == null ? null : {'courses': courseCount},
      );

  static void reviewSubmitted([Telemetry? sink]) =>
      (sink ?? telemetry).funnel('review_submitted');

  static void resourceSubmitted([Telemetry? sink]) =>
      (sink ?? telemetry).funnel('resource_submitted');

  static void calendarViewed(String view, [Telemetry? sink]) =>
      (sink ?? telemetry).action(
        'calendar_view',
        props: {
          'view': view
              .toLowerCase()
              .replaceAll(RegExp(r'[^a-z0-9._-]'), '_')
              .replaceAll(RegExp(r'_+'), '_'),
        },
      );

  static void courseOpened([Telemetry? sink]) =>
      (sink ?? telemetry).action('course_open');
}
