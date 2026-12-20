import 'package:cgpa_calculator/core/grading/marks.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:hive_ce/hive.dart';

/// Evaluatives and course configs, keyed `eval:<courseId>:<n>` and
/// `config:<courseId>`. Registered with sync in lib/sync.dart (§2.4).
const marksBoxName = 'marksBox';

Box get _box => Hive.box(marksBoxName);

/// [courseId]'s evaluatives with their keys, in the order added.
List<(String, Evaluative)> evaluativesFor(String courseId) => [
  for (final k in _box.keys)
    if (k is String && k.startsWith('eval:$courseId:'))
      if (_box.get(k) case final Evaluative e) (k, e),
]..sort((a, b) => _seq(a.$1).compareTo(_seq(b.$1)));

int _seq(String key) => int.tryParse(key.split(':').last) ?? 0;

/// Every evaluative, for the calendar.
List<Evaluative> allEvaluatives() => [
  for (final v in _box.values)
    if (v is Evaluative) v,
];

/// Saves under [key], or a new key when null. Returns the key.
Future<String> saveEvaluative(Evaluative e, {String? key}) async {
  key ??= 'eval:${e.courseId}:${DateTime.now().microsecondsSinceEpoch}';
  await _box.put(key, e);
  return key;
}

/// Seeded on an ordinary course when it is added, with weights at 0 so the
/// "% still unassigned" line asks for them rather than a guess skewing the
/// total. A scheme the class publishes, or anything the user edits, wins.
const defaultComponents = ['Quiz 1', 'Quiz 2', 'Midsem', 'Compre'];

/// Courses with no quizzes: projects, Practice School, theses, seminars,
/// study and reading courses.
final _noQuizzes = RegExp(
  r'project|practice\s*school|thesis|seminar|study|reading',
  caseSensitive: false,
);

/// Whether a course titled [title] gets the default quiz components.
bool takesDefaultComponents(String title) => !_noQuizzes.hasMatch(title);

/// Seeds [defaultComponents] on [courseId] when it takes them and has no
/// marks data at all. Never overwrites.
Future<void> seedDefaultComponents(String courseId, String title) async {
  if (!Hive.isBoxOpen(marksBoxName) || !takesDefaultComponents(title)) return;
  if (configFor(courseId) != null || evaluativesFor(courseId).isNotEmpty) {
    return;
  }
  // Explicit keys: on the web the clock ticks in milliseconds, so four saves
  // in a row could share one.
  final base = DateTime.now().microsecondsSinceEpoch;
  for (final (i, name) in defaultComponents.indexed) {
    await saveEvaluative(
      Evaluative(
        courseId: courseId,
        name: name,
        weight: 0,
        parts: [EvalPart(name: '', outOf: 0)],
        seeded: true,
      ),
      key: 'eval:$courseId:${base + i}',
    );
  }
}

/// Deletes the stored component under [key].
Future<void> deleteEvaluative(String key) => _box.delete(key);

/// A seeded placeholder nobody has edited: no scheme at all (§5). Older data
/// has no flag, so a Quiz 1 / Quiz 2 / Midsem / Compre at weight 0 with no
/// marks is one too.
bool isSeed(Evaluative e) =>
    e.sourceId == null &&
    e.weight == 0 &&
    defaultComponents.contains(e.name) &&
    e.parts.every((p) => p.marks == null);

/// Whether any of [courseIds] has a real mark or an edited scheme: unedited
/// seeded placeholders do not count. False when the box is not open.
bool hasMarksFor(Iterable<String> courseIds) =>
    Hive.isBoxOpen(marksBoxName) &&
    courseIds.any((id) => evaluativesFor(id).any((e) => !isSeed(e.$2)));

/// Deletes every component and the configuration of [courseId].
Future<void> clearMarks(String courseId) async {
  for (final (k, _) in evaluativesFor(courseId)) {
    await deleteEvaluative(k);
  }
  await _box.delete('config:$courseId');
}

/// The stored marking configuration of [courseId], or `null`.
CourseConfig? configFor(String courseId) {
  final v = _box.get('config:$courseId');
  return v is CourseConfig ? v : null;
}

/// Stores [c] under its course.
Future<void> saveConfig(CourseConfig c) => _box.put('config:${c.courseId}', c);

/// The running total of [courseId] from its stored components.
MarksSummary summaryFor(String courseId) => MarksSummary([
  for (final (_, e) in evaluativesFor(courseId)) e,
], configFor(courseId));

/// Class-average delta per course id, only where one exists.
Map<String, double> classDeltas() {
  if (!Hive.isBoxOpen(marksBoxName)) return {};
  final ids = {
    for (final k in _box.keys)
      if (k is String && k.startsWith('config:')) k.substring(7),
  };
  return {
    for (final id in ids)
      if (summaryFor(id).classDelta case final d?) id: d,
  };
}
