/// GoRouter screen tracking and key funnel helpers backed by [Telemetry].
library;

import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/diag/error_log.dart';
import 'package:cgpa_calculator/core/telemetry/error_telemetry.dart';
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
  if (noQuery.contains('@') || noQuery.contains('%40')) return 'redacted';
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

/// Coarse time-on-screen bucket: `lt3s`, `3_15s`, `15_60s` or `60s_plus`.
String dwellBucket(Duration d) =>
    d.inSeconds < 3
        ? 'lt3s'
        : d.inSeconds < 15
        ? '3_15s'
        : d.inSeconds < 60
        ? '15_60s'
        : '60s_plus';

/// Emits one `screen_view` per route change of [router], named from the
/// matched route pattern (never the URL, so ids and queries stay out), with
/// the previous screen as `from` and how long it was open as `dwell_bucket`.
/// Consecutive identical names are recorded once.
///
/// GoRouter's own pages carry only a relative `settings.name` (or none for
/// `pageBuilder` routes), so a `NavigatorObserver` cannot name screens.
void attachTelemetryRouter(
  GoRouter router, {
  Telemetry? sink,
  DateTime Function()? now,
}) {
  final out = sink ?? telemetry;
  final clock = now ?? DateTime.now;
  String? last;
  DateTime? since;
  router.routerDelegate.addListener(() {
    final cfg = router.routerDelegate.currentConfiguration;
    if (cfg.isEmpty) return;
    final name =
        cfg.fullPath.isNotEmpty
            ? telemetryRouteName(cfg.fullPath, pattern: true)
            : telemetryRouteName(cfg.uri.path);
    errorLog.route = name;
    if (name == last) return;
    final at = clock();
    out.screenView(
      name,
      props: {
        if (last != null) 'from': last,
        if (since != null) 'dwell_bucket': dwellBucket(at.difference(since!)),
      },
    );
    last = name;
    since = at;
  });
}

final _projectNo = RegExp(r'\b[A-Z](266|366|367|376|377|491)\b');
final _projectTitle = RegExp(
  r'study project|thesis|\b(sop|dop|lop)\b',
  caseSensitive: false,
);
final _psId = RegExp(r'^BITS F(221|231|241|412|413)\b');
final _psTitle = RegExp(r'practice school|\bps\b', caseSensitive: false);
final _labTitle = RegExp(r'\blab\b|laborator|workshop', caseSensitive: false);

/// A course's coarse kind for telemetry (never its id): `project` (study,
/// lab, design and special projects, SOP/DOP/LOP, thesis), `ps` (Practice
/// School), `lab`, else `regular`.
String courseKind(String courseId, [String title = '']) {
  final id = courseId.trim().toUpperCase();
  if (_psId.hasMatch(id) || _psTitle.hasMatch(title)) return 'ps';
  if (_projectNo.hasMatch(id) || _projectTitle.hasMatch(title)) {
    return 'project';
  }
  if (_labTitle.hasMatch(title)) return 'lab';
  return 'regular';
}

/// [courseKind] with [courseId]'s catalogue title (the id alone before the
/// catalogue loads).
String courseKindOf(String courseId) => courseKind(
  courseId,
  catalogLoaded
      ? catalog.master.where((m) => m.id == courseId).firstOrNull?.title ?? ''
      : '',
);

/// `empty`, `short` (< 100 chars), `medium` (< 500) or `long`.
String textBucket(String text) {
  final n = text.trim().length;
  return n == 0
      ? 'empty'
      : n < 100
      ? 'short'
      : n < 500
      ? 'medium'
      : 'long';
}

/// What a search query looks like, never the query: `code` (a course code
/// such as `CS F211`), `dept` (one short word like `CS` or `econ`), else
/// `keyword`.
String searchQueryKind(String q) {
  final t = q.trim();
  if (RegExp(r'^[A-Za-z]{2,5}\s*[A-Za-z]?\d{2,4}').hasMatch(t)) return 'code';
  return RegExp(r'^[A-Za-z]{2,5}$').hasMatch(t) ? 'dept' : 'keyword';
}

/// One search box's `search_performed`: [typed] on every query change,
/// [tapped] when a result is opened, [done] when the page closes. Sends at
/// most one event per query: on a tap, or on close/clear when nothing was
/// tapped. The query text itself is never sent.
class SearchTelemetry {
  SearchTelemetry(this.surface, {Telemetry? sink}) : _sink = sink;

  /// `reviews`, `resources`, `courses` or `professors`.
  final String surface;
  final Telemetry? _sink;
  String _query = '';
  int _results = 0;
  bool _sent = false;

  void typed(String query, int results) {
    final q = query.trim();
    if (q != _query) {
      if (q.isEmpty) done();
      _sent = false;
    }
    _query = q;
    _results = results;
  }

  void tapped() => _emit(true);

  void done() => _emit(false);

  void _emit(bool tapped) {
    if (_query.isEmpty || _sent) return;
    _sent = true;
    (_sink ?? telemetry).action(
      'search_performed',
      props: {
        'surface': surface,
        'query_kind': searchQueryKind(_query),
        'result_bucket':
            _results == 0
                ? '0'
                : _results <= 3
                ? '1_3'
                : '4_plus',
        'tapped': tapped,
      },
    );
  }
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

  /// [stage]: `parse`, `match` or `apply`. Also counts an `import_err`.
  static void erpImportFailed(String stage, Object error, [Telemetry? sink]) {
    final out = sink ?? telemetry;
    out.funnel('erp_import_failed', props: {'stage': stage});
    errorCode('import_err', error, stage: stage, sink: out);
  }

  /// A caught failure as a stable, non-minified code (`sync_err`,
  /// `import_err`, `auth_err`) with the error's class name only.
  static void errorCode(
    String code,
    Object error, {
    String? stage,
    Telemetry? sink,
  }) => (sink ?? telemetry).error(
    code,
    props: {'type': safeErrorType(error), if (stage != null) 'stage': stage},
  );

  /// Reviews stay anonymous: no course, stars, recommend, grade, marks or
  /// text. [source] is `gate`, `organic`, `prompt_sheet` or `course_page`.
  static void reviewSubmitted({
    required bool isEdit,
    required bool hasText,
    required bool hasProfessor,
    String source = 'organic',
    bool gateOn = false,
    String text = '',
    String courseKind = 'regular',
    Telemetry? sink,
  }) => (sink ?? telemetry).funnel(
    'review_submitted',
    props: {
      'edit': isEdit,
      'text': hasText,
      'prof': hasProfessor,
      'source': source,
      'gate_on': gateOn,
      'text_bucket': textBucket(text),
      'course_kind': courseKind,
    },
  );

  /// The compulsory-reviews lock was drawn with [pending] reviews to go.
  static void reviewGateShown(int pending, [Telemetry? sink]) =>
      (sink ?? telemetry).funnel(
        'review_gate_shown',
        props: {'pending': pending},
      );

  /// [action]: `started`, `dismissed` or `completed`.
  static void reviewGateAction(String action, [Telemetry? sink]) =>
      (sink ?? telemetry).funnel(
        'review_gate_action',
        props: {'action': action},
      );

  /// A form closed unsent. [form]: `review`, `contribute` or `notice`.
  static void formAbandoned(
    String form, {
    required bool hadInput,
    Telemetry? sink,
  }) => (sink ?? telemetry).action(
    'form_abandoned',
    props: {'form': form, 'had_input': hadInput},
  );

  static void noticeShown({
    required String kind,
    required String prio,
    required bool hasButton,
    Telemetry? sink,
  }) => (sink ?? telemetry).action(
    'notice_shown',
    props: {'kind': _slug(kind), 'prio': _slug(prio), 'has_btn': hasButton},
  );

  /// [action]: `cta`, `dismiss_btn` or `dismiss_outside`.
  static void noticeAction(String action, Duration dwell, [Telemetry? sink]) =>
      (sink ?? telemetry).action(
        'notice_action',
        props: {'action': action, 'dwell_bucket': dwellBucket(dwell)},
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

  static void courseOpened({String kind = 'regular', Telemetry? sink}) =>
      (sink ?? telemetry).action('course_open', props: {'course_kind': kind});

  static void professorViewed({String? kind, Telemetry? sink}) =>
      (sink ?? telemetry).action(
        'professor_viewed',
        props: {if (kind != null) 'course_kind': kind},
      );

  static void resourceOpened({String kind = 'regular', Telemetry? sink}) =>
      (sink ?? telemetry).action(
        'resource_opened',
        props: {'course_kind': kind},
      );

  static void betaChannelToggled({required bool enabled, Telemetry? sink}) =>
      (sink ?? telemetry).action(
        'beta_channel_toggled',
        props: {'enabled': enabled},
      );
}
