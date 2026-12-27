/// GoRouter screen tracking and key funnel helpers backed by [Telemetry].
library;

import 'package:cgpa_calculator/core/telemetry/telemetry.dart';
import 'package:go_router/go_router.dart';

export 'package:cgpa_calculator/core/telemetry/telemetry.dart'
    show Telemetry, telemetry;

/// First segments whose next segment is an id (course, resource, professor).
const _idParents = {
  'reviews',
  'resources',
  'courses',
  'course',
  'maintain',
  'professor',
  'professors',
};

/// Normalises a route name/path to a privacy-safe screen slug matching
/// `^[a-z0-9._:/-]{1,64}$`. Strips query params, fragments and emails.
///
/// With [pattern] (a GoRouter `fullPath` like `/more/reviews/:id`) only the
/// `:param` segments become `id`. A raw path instead keeps the segments up to
/// the first id-bearing one (`/more/reviews/CS F211` -> `/more/reviews/id`).
String telemetryRouteName(String? raw, {bool pattern = false}) {
  if (raw == null || raw.isEmpty) return 'unknown';
  final noQuery = raw.split('?').first.split('#').first.toLowerCase();
  if (noQuery.contains('@')) return 'redacted';
  final segs = <String>[];
  for (final s in noQuery.split('/')) {
    if (s.isEmpty) continue;
    if (pattern && s.startsWith(':')) {
      segs.add('id');
      continue;
    }
    final clean = s
        .replaceAll(RegExp(r'[^a-z0-9._-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    if (!pattern && segs.isNotEmpty && _idParents.contains(segs.last)) {
      segs.add('id');
      break;
    }
    segs.add(clean);
  }
  final safe = '/${segs.join('/')}';
  return safe.length > 64 ? safe.substring(0, 64) : safe;
}

/// Emits one `screen_view` per route change of [router], named from the
/// matched route pattern (never the URL, so ids and queries stay out).
/// Consecutive identical names are recorded once.
///
/// GoRouter's own pages carry only a relative `settings.name` (or none for
/// `pageBuilder` routes), so a `NavigatorObserver` cannot name screens.
void attachTelemetryRouter(GoRouter router, {Telemetry? sink}) {
  final out = sink ?? telemetry;
  String? last;
  router.routerDelegate.addListener(() {
    final cfg = router.routerDelegate.currentConfiguration;
    if (cfg.isEmpty) return;
    final name =
        cfg.fullPath.isNotEmpty
            ? telemetryRouteName(cfg.fullPath, pattern: true)
            : telemetryRouteName(cfg.uri.path);
    if (name == last) return;
    last = name;
    out.screenView(name);
  });
}

String _slug(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9._-]'), '_')
    .replaceAll(RegExp(r'_+'), '_');

/// Key product funnel helpers (anonymous, allowlisted event names).
abstract final class TelemetryFunnels {
  static void erpImportStarted([Telemetry? sink]) =>
      (sink ?? telemetry).funnel('erp_import_started');

  static void erpImportCompleted({int? courseCount, Telemetry? sink}) =>
      (sink ?? telemetry).funnel(
        'erp_import_completed',
        props: courseCount == null ? null : {'courses': courseCount},
      );

  /// Reviews stay anonymous: no course, stars, recommend, grade or marks.
  static void reviewSubmitted({
    required bool isEdit,
    required bool hasText,
    required bool hasProfessor,
    Telemetry? sink,
  }) => (sink ?? telemetry).funnel(
    'review_submitted',
    props: {'edit': isEdit, 'text': hasText, 'prof': hasProfessor},
  );

  static void resourceSubmitted({
    int? linkCount,
    String? scope,
    bool? direct,
    Telemetry? sink,
  }) => (sink ?? telemetry).funnel(
    'resource_submitted',
    props: {
      if (linkCount != null) 'links': linkCount,
      if (scope != null) 'scope': _slug(scope),
      if (direct != null) 'direct': direct,
    },
  );

  static void contributorApplied([Telemetry? sink]) =>
      (sink ?? telemetry).funnel('contributor_applied');

  static void gradesExported({String format = 'csv', Telemetry? sink}) =>
      (sink ?? telemetry).action(
        'grades_exported',
        props: {'format': _slug(format)},
      );

  static void gradesheetImageSaved([Telemetry? sink]) =>
      (sink ?? telemetry).action('gradesheet_image_saved');

  static void noticePosted({
    required String kind,
    required int campusCount,
    Telemetry? sink,
  }) => (sink ?? telemetry).action(
    'notice_posted',
    props: {'kind': _slug(kind), 'campuses': campusCount},
  );

  static void calendarViewed(String view, [Telemetry? sink]) =>
      (sink ?? telemetry).action('calendar_view', props: {'view': _slug(view)});

  static void courseOpened([Telemetry? sink]) =>
      (sink ?? telemetry).action('course_open');

  static void betaChannelToggled({required bool enabled, Telemetry? sink}) =>
      (sink ?? telemetry).action(
        'beta_channel_toggled',
        props: {'enabled': enabled},
      );
}
