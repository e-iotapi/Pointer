/// The timetable PDF reader (web/tt/, the same JS the owner script runs) as a Dart call. Nothing
/// here touches Firestore; the admin page shows [TtExtract.checks] and, if [TtExtract.canPublish],
/// hands [TtExtract.doc] and [TtExtract.chunks] to `TimetablePublisher`.
library;

import 'dart:convert';

import 'package:cgpa_calculator/core/platform/browser.dart' as browser;

/// The chunk byte limit (tools/timetable/publish.mjs `CHUNK_BYTES`).
const ttChunkBytes = 900000;

/// The reader said no (`ok: false`); [message] is fit to show.
class TtReadError implements Exception {
  const TtReadError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One line of the check panel: [level] is `ok`, `warn`, `error` or `fix` (unreadable rows).
class TtCheck {
  const TtCheck(
    this.level,
    this.id,
    this.title,
    this.detail, [
    this.items = const [],
  ]);
  final String level, id, title;
  final List<String> detail;

  /// The sections (`'CS F111|L1'`) this check is about; empty for a check that is not about
  /// sections.
  final List<String> items;

  static TtCheck fromJson(Map m) => TtCheck(
    m['level'] as String,
    m['id'] as String,
    m['title'] as String,
    [for (final d in (m['detail'] as List? ?? const [])) '$d'],
    [for (final d in (m['items'] as List? ?? const [])) '$d'],
  );
}

/// A PDF row the reader could not parse: where it is and its raw text, for the admin to enter by
/// hand or skip. Screen only; never stored.
class TtFix {
  const TtFix(this.page, this.line, this.text, this.why);
  final int page, line;
  final String text, why;
}

/// What `extract` returns: the parsed timetable plus its check report.
class TtExtract {
  const TtExtract({
    required this.doc,
    required this.chunks,
    required this.checks,
    required this.diff,
    required this.canPublish,
    required this.stats,
    required this.unparsed,
    required this.pdfCampus,
    required this.pdfSem,
    this.conflicts = const [],
  });

  /// The reader's exam-time conflicts, handed back to `recheck`.
  final List<Object?> conflicts;

  /// The published meta shape plus `courses` (marker and publishedAt are placeholders).
  final Map<String, dynamic> doc;

  /// `[{n, courses}]`, each under the chunk byte limit ([ttChunkBytes]).
  final List<Map<String, dynamic>> chunks;
  final List<TtCheck> checks;

  /// `added`, `removed`, `changed` section counts against the live timetable.
  final Map<String, int> diff;
  final Map<String, int> stats;

  /// Unreadable rows. `canPublish` ignores them: the UI holds Publish until each is fixed
  /// (merged into [doc] and [chunks] by the UI) or skipped.
  final List<TtFix> unparsed;
  final bool canPublish;
  final String? pdfCampus, pdfSem;

  static TtExtract fromJson(String json) {
    final m = jsonDecode(json) as Map<String, dynamic>;
    if (m['ok'] != true) {
      throw TtReadError('${m['error'] ?? 'Could not read that PDF.'}');
    }
    final r = m['report'] as Map;
    final pdf = (m['pdf'] as Map?) ?? const {};
    return TtExtract(
      doc: Map<String, dynamic>.from(m['doc'] as Map),
      chunks: wrapChunks(m['chunks'] as List),
      checks: [for (final c in r['checks'] as List) TtCheck.fromJson(c as Map)],
      diff: {
        for (final e in (r['diff'] as Map).entries)
          e.key as String: (e.value as num).toInt(),
      },
      stats: {
        for (final e in (m['stats'] as Map).entries)
          e.key as String: (e.value as num).toInt(),
      },
      unparsed: [
        for (final u in r['fix'] as List)
          TtFix(
            (u as Map)['page'] as int,
            u['line'] as int,
            '${u['text']}',
            '${u['why']}',
          ),
      ],
      canPublish: r['canPublish'] == true,
      pdfCampus: pdf['campus'] as String?,
      pdfSem: pdf['sem'] as String?,
      conflicts: (m['conflicts'] as List?) ?? const [],
    );
  }
}

/// The reader's chunks are bare course maps; the published chunk docs are `{n, courses}`.
List<Map<String, dynamic>> wrapChunks(List raw) => [
  for (final (n, c) in raw.indexed)
    {'n': n, 'courses': Map<String, dynamic>.from(c as Map)},
];

class TimetableTool {
  /// [call] defaults to the browser bridge; tests pass a fake.
  TimetableTool({Future<String> Function(String fn, List<String> args)? call})
    : _call = call ?? browser.ttTool;
  final Future<String> Function(String fn, List<String> args) _call;

  /// Parses [itemsJson] (what `pickPdfText` returns) for [campus] and [sem], with the live
  /// timetable doc (to carry professor links and diff) and the catalogue course ids.
  Future<TtExtract> extract(
    String itemsJson, {
    required String campus,
    required String sem,
    Map<String, dynamic>? live,
    Set<String> catalogIds = const {},
  }) async => TtExtract.fromJson(
    await _call('extract', [
      itemsJson,
      campus,
      sem,
      live == null ? '' : jsonEncode(live),
      jsonEncode(catalogIds.toList()),
    ]),
  );

  /// Re-runs the checks on [doc] (sections the admin fixed before publishing). Returns the new
  /// checks, diff and whether Publish is open.
  Future<({List<TtCheck> checks, Map<String, int> diff, bool canPublish})>
  recheck(
    Map<String, dynamic> doc, {
    required String campus,
    required String sem,
    required TtExtract from,
    Map<String, dynamic>? live,
    Set<String> catalogIds = const {},
  }) async {
    final m =
        jsonDecode(
              await _call('recheck', [
                jsonEncode(doc),
                campus,
                sem,
                live == null ? '' : jsonEncode(live),
                jsonEncode(catalogIds.toList()),
                jsonEncode({'campus': from.pdfCampus, 'sem': from.pdfSem}),
                jsonEncode(from.conflicts),
              ]),
            )
            as Map;
    if (m['ok'] != true) throw TtReadError('${m['error']}');
    final r = m['report'] as Map;
    return (
      checks: [for (final c in r['checks'] as List) TtCheck.fromJson(c as Map)],
      diff: {
        for (final e in (r['diff'] as Map).entries)
          e.key as String: (e.value as num).toInt(),
      },
      canPublish: r['canPublish'] == true,
    );
  }

  /// Packs [courses] into chunks under the byte limit (after rows were entered by hand).
  Future<List<Map<String, dynamic>>> pack(Map<String, dynamic> courses) async {
    final m = jsonDecode(await _call('pack', [jsonEncode(courses)])) as Map;
    if (m['ok'] != true) throw TtReadError('${m['error']}');
    return wrapChunks(m['chunks'] as List);
  }

  /// The semester the PDF's cover names (`2026-1`), or null.
  Future<String?> semOf(String itemsJson) async =>
      jsonDecode(await _call('semOf', [itemsJson])) as String?;
}
