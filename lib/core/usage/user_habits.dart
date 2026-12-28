/// On-device learning and personal UI habits (7A–7D), stored inside the
/// existing `deviceBox` (no new Hive box, 0 Firestore reads/writes).
///
/// - **7A (Adaptive Prefetch):** `LearnedSelect` consults `coldStartPrior` so
///   returning users skip low-use modules while fresh devices benefit from
///   campus defaults.
/// - **7B (Personal UI Habits):** Persists preferred Calendar view/filters
///   (`habit.calView`) and a bounded LRU of opened courses (`habit.courses`).
/// - **7C (Learned Course Tags):** Debounced `POST /learn/tags` submitting
///   coarse `CORE|DEL|HUEL|OPEL` votes per single-degree programme (`prog`;
///   max 60, HMAC-deduped server-side) and a 6 h cached
///   `GET /learn/tags/<campus>[?prog=]` reader whose
///   [CourseTagVotes.consensusTag] needs `sqrt(cohort)` votes and a 95%
///   Wilson lower bound (180-day window first) before it overrides the
///   static category.
/// - **7D (Cold-Start Defaults):** On a fresh device (`!ScreenScore.seen`),
///   fetches `GET /learn/defaults/<campus>` once to seed initial prefetch
///   priority in `deviceBox` (`habit.defaults`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cgpa_calculator/core/grading/requirements.dart'
    show departments;
import 'package:cgpa_calculator/core/models/elective.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart'
    show programmesOf;
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/shared_feed/shared_feed.dart';
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:cgpa_calculator/core/usage/screen_score.dart';
import 'package:hive_ce/hive.dart';

/// `deviceBox` keys (cleared automatically on sign-out with `deviceBox`).
const habitCalViewKey = 'habit.calView';
const habitCoursesKey = 'habit.courses';
const habitDefaultsKey = 'habit.defaults';
const habitDefaultsFetchedKey = 'habit.defaultsFetched';
const habitLearnedTagsPrefix = 'habit.learnedTags.';

/// Maximum courses retained in the `habit.courses` LRU list.
const maxHabitCourses = 20;

/// Maximum calendar filter strings stored in `habit.calView`.
const maxHabitFilters = 12;

/// Maximum tag votes accepted per `POST /learn/tags` request.
const maxLearnedTagBatch = 60;

/// Cache TTL for `GET /learn/tags/<campus>` (matches Worker TTL).
const learnedTagsMaxAge = Duration(hours: 6);

/// Allowlisted tag codes matching `server/src/telemetry.ts`.
const allowedCourseTags = <String>{'CORE', 'DEL', 'HUEL', 'OPEL'};

final _courseIdRe = RegExp(r'^[A-Z0-9][A-Z0-9 _-]{1,23}$');

/// Maps a local [Elective] category to the Worker's tag code.
String? courseTagOfElective(Elective? e) => switch (e) {
  Elective.cdc1 || Elective.cdc2 => 'CORE',
  Elective.del1 || Elective.del2 => 'DEL',
  Elective.humanity => 'HUEL',
  Elective.open => 'OPEL',
  null => null,
};

/// The single-degree programmes one vote of [tag] on [courseId] counts for,
/// under [discipline] (`A7` -> A7; `B3A7` -> B3 and/or A7). On a dual degree a
/// `CORE`/`DEL` vote on a course of one half's department goes to that half
/// only; every other vote (`HUEL`, `OPEL`, any other department) goes to both.
/// Empty when the discipline names no programme.
List<String> tagVoteProgs(String courseId, String tag, String discipline) {
  final progs = programmesOf(discipline);
  if (progs.length < 2 || (tag != 'CORE' && tag != 'DEL')) return progs;
  final dept = courseId.trim().toUpperCase().split(RegExp(r'\s+')).first;
  final own = [
    for (final p in progs)
      if (departments[p]?.contains(dept) ?? false) p,
  ];
  return own.isEmpty ? progs : own;
}

/// 95% Wilson score lower bound of [hits] out of [n] (0 when [n] is 0).
double wilsonLower(int hits, int n, {double z = 1.96}) {
  if (n <= 0) return 0;
  final p = hits / n, z2 = z * z;
  final centre = p + z2 / (2 * n);
  final spread = z * math.sqrt(p * (1 - p) / n + z2 / (4 * n * n));
  return (centre - spread) / (1 + z2 / n);
}

/// Vote counts for one course returned by `GET /learn/tags/<campus>`, with
/// the last 180 days' counts in [recent] when the Worker sends them.
class CourseTagVotes {
  const CourseTagVotes({
    this.core = 0,
    this.del = 0,
    this.huel = 0,
    this.opel = 0,
    this.total = 0,
    this.recent,
  });

  final int core;
  final int del;
  final int huel;
  final int opel;
  final int total;
  final CourseTagVotes? recent;

  /// The learned tag once enough of the cohort agrees, else `null` (the
  /// caller keeps the static `categoryFor`). A known course needs `sqrt(N)`
  /// votes (5 to 35) and a 95% Wilson lower bound of 0.55; a new course
  /// `0.6 * sqrt(N)` votes (3 to 20) and 0.43. The 180-day window is used
  /// when it alone has enough votes, else all time.
  String? consensusTag({required int cohortSize, bool isNewCourse = false}) {
    final root = math.sqrt(math.max(cohortSize, 0));
    final minVotes =
        isNewCourse
            ? (0.6 * root).round().clamp(3, 20)
            : root.round().clamp(5, 35);
    final r = recent;
    final w =
        r != null && r.total >= minVotes
            ? r
            : total >= minVotes
            ? this
            : null;
    if (w == null) return null;
    final lead = w._leader;
    if (lead == null) return null;
    final (tag, n) = lead;
    return wilsonLower(n, w.total) >= (isNewCourse ? 0.43 : 0.55) ? tag : null;
  }

  /// The tag with the most votes; `null` on an exact tie for the lead.
  (String, int)? get _leader {
    final ranked = [
      ('CORE', core),
      ('DEL', del),
      ('HUEL', huel),
      ('OPEL', opel),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return ranked[0].$2 == ranked[1].$2 ? null : ranked[0];
  }

  Map<String, Object> toMap() => {
    'CORE': core,
    'DEL': del,
    'HUEL': huel,
    'OPEL': opel,
    'total': total,
    if (recent case final r?) 'recent': r.toMap(),
  };

  static CourseTagVotes fromMap(Map m) => CourseTagVotes(
    core: (m['CORE'] as num?)?.toInt() ?? 0,
    del: (m['DEL'] as num?)?.toInt() ?? 0,
    huel: (m['HUEL'] as num?)?.toInt() ?? 0,
    opel: (m['OPEL'] as num?)?.toInt() ?? 0,
    total: (m['total'] as num?)?.toInt() ?? 0,
    recent: m['recent'] is Map ? fromMap(m['recent'] as Map) : null,
  );
}

/// Snapshot of learned tags for a campus from `GET /learn/tags/<campus>`.
class LearnedTagsSnapshot {
  const LearnedTagsSnapshot({
    required this.campus,
    required this.updatedAt,
    required this.courses,
    this.cohortSize = 0,
  });

  final String campus;
  final int updatedAt;
  final Map<String, CourseTagVotes> courses;

  /// Students the counts are drawn from (`N` in [CourseTagVotes.consensusTag]).
  final int cohortSize;

  /// [CourseTagVotes.consensusTag] for [courseId] over this snapshot's cohort.
  String? consensusTag(String courseId, {bool isNewCourse = false}) =>
      courses[courseId.trim().toUpperCase()]?.consensusTag(
        cohortSize: cohortSize,
        isNewCourse: isNewCourse,
      );

  Map<String, Object?> toMap() => {
    'campus': campus,
    'updatedAt': updatedAt,
    'cohortSize': cohortSize,
    'courses': {for (final e in courses.entries) e.key: e.value.toMap()},
  };

  static LearnedTagsSnapshot fromMap(Map m) {
    final raw = m['courses'];
    final courses = <String, CourseTagVotes>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        if (e.value is Map) {
          courses['${e.key}'.toUpperCase()] = CourseTagVotes.fromMap(
            e.value as Map,
          );
        }
      }
    }
    return LearnedTagsSnapshot(
      campus: m['campus'] as String? ?? '',
      updatedAt: (m['updatedAt'] as num?)?.toInt() ?? 0,
      courses: courses,
      cohortSize: (m['cohortSize'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Saved Calendar UI habit (7B).
typedef CalViewHabit = ({String view, List<String> filters});

/// Cold-start defaults returned by `GET /learn/defaults/<campus>` (7D).
typedef ColdStartDefaults = ({
  String campus,
  int updatedAt,
  List<String> screens,
  List<String> actions,
});

/// Device-box-backed habits & learning coordinator (7A–7D).
class UserHabits {
  UserHabits({
    Object? Function(String key)? get,
    void Function(String key, Object value)? put,
    SharedFeed? feed,
    ScreenScore? scores,
    int Function()? nowMs,
    String Function()? discipline,
    this.tagDebounce = const Duration(seconds: 5),
  }) : _get = get ?? _deviceGet,
       _put = put ?? _devicePut,
       _feed = feed ?? sharedFeed,
       _scores = scores ?? ScreenScore.instance,
       _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       _discipline = discipline ?? (() => AppSettings.instance.discipline);

  final Object? Function(String) _get;
  final void Function(String, Object) _put;
  final SharedFeed _feed;
  final ScreenScore _scores;
  final int Function() _now;
  final String Function() _discipline;
  final Duration tagDebounce;

  Timer? _tagTimer;

  /// `course|prog` -> one queued vote (prog null when no programme is set).
  final _pendingTags = <String, ({String course, String tag, String? prog})>{};
  String? _pendingCampus;

  static Object? _deviceGet(String k) =>
      Hive.isBoxOpen(deviceBoxName) ? Hive.box(deviceBoxName).get(k) : null;

  static void _devicePut(String k, Object v) {
    if (Hive.isBoxOpen(deviceBoxName)) Hive.box(deviceBoxName).put(k, v);
  }

  // ---- 7B: Personal UI Habits ----

  /// Reads the saved Calendar view & filters, or `null` when unset.
  CalViewHabit? readCalView() {
    final raw = _get(habitCalViewKey);
    if (raw is! Map) return null;
    final view = raw['view'];
    if (view is! String || view.isEmpty) return null;
    final filters = <String>[
      if (raw['filters'] is List)
        for (final f in raw['filters'] as List)
          if (f is String && f.isNotEmpty) f,
    ];
    return (view: view, filters: filters.take(maxHabitFilters).toList());
  }

  /// Saves the preferred Calendar view & filters in `deviceBox`.
  void saveCalView(String view, {List<String> filters = const []}) {
    final trimmed = view.trim();
    if (trimmed.isEmpty || trimmed.length > 32) return;
    final cleanFilters = [
      for (final f in filters.take(maxHabitFilters))
        if (f.trim().isNotEmpty && f.trim().length <= 32) f.trim(),
    ];
    _put(habitCalViewKey, {'view': trimmed, 'filters': cleanFilters});
  }

  /// Returns the bounded LRU list of recently opened course IDs (newest first).
  List<String> topCourses({int limit = maxHabitCourses}) {
    final raw = _get(habitCoursesKey);
    if (raw is! List) return const [];
    final out = <String>[
      for (final item in raw)
        if (item is String && item.isNotEmpty) item,
    ];
    return out.take(limit.clamp(0, maxHabitCourses)).toList();
  }

  /// Moves [courseId] to the front of the bounded `habit.courses` LRU list.
  void recordCourseOpen(String courseId) {
    final id = courseId.trim().toUpperCase();
    if (!_courseIdRe.hasMatch(id)) return;
    final next = <String>[
      id,
      for (final existing in topCourses())
        if (existing != id) existing,
    ];
    _put(habitCoursesKey, next.take(maxHabitCourses).toList());
  }

  // ---- 7C: Learned Course Tags ----

  /// Queues the user's `CORE|DEL|HUEL|OPEL` classifications for a debounced
  /// background `POST /learn/tags` (HMAC-deduped server-side), one vote per
  /// single-degree programme from [tagVoteProgs].
  void scheduleTagSubmission(String campus, Map<String, String> tagsByCourse) {
    if (!_feed.enabled || campus.isEmpty || tagsByCourse.isEmpty) return;
    final discipline = _discipline();
    for (final e in tagsByCourse.entries) {
      final courseId = e.key.trim().toUpperCase();
      final tag = e.value.trim().toUpperCase();
      if (!_courseIdRe.hasMatch(courseId) || !allowedCourseTags.contains(tag)) {
        continue;
      }
      final progs = tagVoteProgs(courseId, tag, discipline);
      for (final prog in progs.isEmpty ? const <String?>[null] : progs) {
        _pendingTags['$courseId|$prog'] = (
          course: courseId,
          tag: tag,
          prog: prog,
        );
      }
    }
    if (_pendingTags.isEmpty) return;
    _pendingCampus = campus;
    _tagTimer?.cancel();
    _tagTimer = Timer(tagDebounce, () => unawaited(flushTags()));
  }

  /// Queues one hand-set category (a stored [Elective.tag]) as a tag vote;
  /// a missing campus or a tag outside `CORE|DEL|HUEL|OPEL` is skipped.
  void voteCourseCategory(String? campus, String courseId, String stored) {
    final tag = courseTagOfElective(Elective.fromTag(stored));
    if (campus == null || tag == null) return;
    scheduleTagSubmission(campus, {courseId: tag});
  }

  /// Immediately sends queued tag votes (max 60 per request) to `POST /learn/tags`.
  Future<bool> flushTags() async {
    _tagTimer?.cancel();
    _tagTimer = null;
    if (_pendingTags.isEmpty || _pendingCampus == null || !_feed.enabled) {
      _pendingTags.clear();
      return false;
    }
    final campus = _pendingCampus!;
    final items = <Map<String, String>>[
      for (final v in _pendingTags.values.take(maxLearnedTagBatch))
        {
          'course_id': v.course,
          'tag': v.tag,
          if (v.prog case final p?) 'prog': p,
        },
    ];
    _pendingTags.clear();
    final status = await _feed.postJson('/learn/tags', {
      'campus': campus,
      'tags': items,
    });
    return status == 200;
  }

  static String _tagsKey(String campus, String? prog) =>
      '$habitLearnedTagsPrefix$campus${prog == null ? '' : '.$prog'}';

  /// Reads the cached learned course tags snapshot synchronously, if present.
  LearnedTagsSnapshot? peekLearnedTags(String campus, {String? prog}) {
    final raw = _get(_tagsKey(campus, prog));
    if (raw is! String) return null;
    try {
      final m = jsonDecode(raw);
      if (m is Map && m['data'] is Map) {
        return LearnedTagsSnapshot.fromMap(m['data'] as Map);
      }
    } on Object {
      return null;
    }
    return null;
  }

  /// Fetches `GET /learn/tags/<campus>` (one programme's votes with [prog])
  /// with a 6 h cache in `deviceBox`.
  Future<LearnedTagsSnapshot?> learnedTags(
    String campus, {
    bool force = false,
    String? prog,
  }) async {
    final key = _tagsKey(campus, prog);
    final now = _now();
    if (!force) {
      final raw = _get(key);
      if (raw is String) {
        try {
          final m = jsonDecode(raw) as Map;
          final savedAt = (m['at'] as num?)?.toInt() ?? 0;
          if (now - savedAt < learnedTagsMaxAge.inMilliseconds &&
              m['data'] is Map) {
            return LearnedTagsSnapshot.fromMap(m['data'] as Map);
          }
        } on Object {
          // Fall through to refresh.
        }
      }
    }
    final query = prog == null ? '' : '?prog=${Uri.encodeQueryComponent(prog)}';
    final json = await _feed.getJson('/learn/tags/$campus$query');
    if (json == null) return peekLearnedTags(campus, prog: prog);
    final snap = LearnedTagsSnapshot.fromMap(json);
    _put(key, jsonEncode({'at': now, 'data': snap.toMap()}));
    return snap;
  }

  // ---- 7D: Cold-Start Defaults ----

  /// Returns saved cold-start screen IDs (normalised module IDs), if any.
  List<String> coldStartScreens() {
    final raw = _get(habitDefaultsKey);
    if (raw is! Map) return const [];
    final screens = raw['screens'];
    if (screens is! List) return const [];
    return [
      for (final s in screens)
        if (s is String && s.isNotEmpty) s,
    ];
  }

  /// On a fresh device (`!ScreenScore.seen`), fetches
  /// `GET /learn/defaults/<campus>` once and stores the screen prior in
  /// `deviceBox` so `LearnedSelect` can seed initial prefetch priority.
  Future<ColdStartDefaults?> seedColdStartDefaults(String campus) async {
    if (campus.isEmpty || !_feed.enabled) return null;
    if (_scores.seen || _get(habitDefaultsFetchedKey) == true) return null;
    _put(habitDefaultsFetchedKey, true);
    final json = await _feed.getJson('/learn/defaults/$campus');
    if (json == null) return null;
    final screens = <String>[
      if (json['screens'] is List)
        for (final s in json['screens'] as List)
          if (s is String && s.isNotEmpty) s,
    ];
    final actions = <String>[
      if (json['actions'] is List)
        for (final a in json['actions'] as List)
          if (a is String && a.isNotEmpty) a,
    ];
    final updatedAt = (json['updatedAt'] as num?)?.toInt() ?? _now();
    _put(habitDefaultsKey, {
      'campus': campus,
      'updatedAt': updatedAt,
      'screens': screens,
      'actions': actions,
    });
    return (
      campus: campus,
      updatedAt: updatedAt,
      screens: screens,
      actions: actions,
    );
  }

  /// Cancels any pending tag submission timer (tests / teardown).
  void dispose() {
    _tagTimer?.cancel();
    _tagTimer = null;
  }
}

/// Process-wide [UserHabits] instance backed by `deviceBox`.
final userHabits = UserHabits();
