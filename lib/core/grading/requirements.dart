import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/course_graph.dart';
import 'package:cgpa_calculator/core/models/elective.dart';
import 'package:cgpa_calculator/core/models/semesters.dart';
import 'package:cgpa_calculator/course.dart';

/// CDC and disciplinary-elective requirements for one discipline half.
class Requirement {
  const Requirement(
    this.cdcCourses,
    this.cdcCredits,
    this.delCourses,
    this.delCredits,
  );

  /// The number of CDC courses required.
  final int cdcCourses;

  /// The CDC credits required.
  final int cdcCredits;

  /// The number of disciplinary electives required.
  final int delCourses;

  /// The disciplinary-elective credits required.
  final int delCredits;
}

/// A count of courses and of units.
typedef Need = ({int courses, int units});

/// What a performance sheet says one degree needs. [cdc] is every core
/// course, taken and pending, with one PS II; the sheet's [del] is both
/// halves of a dual degree together.
class DegreeNeeds {
  const DegreeNeeds({
    required this.degree,
    this.cdc,
    this.hel,
    this.del,
    this.el,
  });

  /// The discipline these are for, e.g. "B3A7"; ignored under another.
  final String degree;

  /// The needs for core, humanity, disciplinary and open electives, when the
  /// sheet states them.
  final Need? cdc, hel, del, el;

  /// Serialises the needs, leaving out those not stated.
  Map<String, Object> toJson() => {
    'degree': degree,
    for (final (k, n) in [('CDC', cdc), ('HEL', hel), ('DEL', del), ('EL', el)])
      if (n != null) k: [n.courses, n.units],
  };

  /// Reads needs from [toJson] form, or `null` without a `degree`.
  static DegreeNeeds? fromJson(Map<String, dynamic> m) {
    if (m['degree'] is! String) return null;
    Need? need(String k) => switch (m[k]) {
      [final num c, final num u] => (courses: c.toInt(), units: u.toInt()),
      _ => null,
    };
    return DegreeNeeds(
      degree: m['degree'] as String,
      cdc: need('CDC'),
      hel: need('HEL'),
      del: need('DEL'),
      el: need('EL'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DegreeNeeds &&
      other.degree == degree &&
      other.cdc == cdc &&
      other.hel == hel &&
      other.del == del &&
      other.el == el;

  @override
  int get hashCode => Object.hash(degree, cdc, hel, del, el);
}

/// The departments whose codes each discipline's own courses carry. ECOM
/// courses are disciplinary electives for every electronics programme.
const departments = <String, Set<String>>{
  'A1': {'CHE'},
  'A2': {'CE'},
  'A3': {'EEE', 'ECOM'},
  'A4': {'ME'},
  'A5': {'PHA'},
  'A7': {'CS'},
  'A8': {'INSTR', 'ECOM'},
  'A9': {'BIOT'},
  'AA': {'ECE', 'ECOM'},
  'AB': {'MF'},
  'AC': {'ECOM'},
  'AD': {'MAC'},
  'AJ': {'ENVS'},
  'B1': {'BIO'},
  'B2': {'CHEM'},
  'B3': {'ECON', 'FIN'},
  'B4': {'MATH'},
  'B5': {'PHY'},
  'B7': {'SNS'},
};

bool _isElective(Elective? e) =>
    e != null && e != Elective.cdc1 && e != Elective.cdc2;

/// Which elective [id], taken as [taken], counts as under [discipline]. A
/// GS or HSS code is a humanity; a disciplinary elective belongs to the half
/// whose department offers it, or whose list has it; one from any other
/// department is an open elective. Core courses never pass through here,
/// and an id that is not a course code keeps [taken].
Elective electiveFor(String id, Elective taken, String discipline) {
  // Only a course code says where a course belongs.
  final dept = RegExp(r'^([A-Z]{2,5})\s+[A-Z]\d{3}').firstMatch(id.trim());
  if (dept == null) return taken;
  return _placed(dept.group(1)!, id, taken, discipline);
}

Elective _placed(String dept, String id, Elective taken, String discipline) {
  if (dept == 'GS' || dept == 'HSS') return Elective.humanity;
  // A course taken under a BITS code is an open elective, whatever else it
  // is cross-listed as.
  if (dept == 'BITS') return Elective.open;
  if (taken == Elective.humanity) return taken;
  final d = discipline.padRight(4, '-');
  final a = d.substring(2, 4), b = d.substring(0, 2);
  // Any code the course is cross-listed under can place it. The degree's own
  // department is its DEL even when tagged open (its projects are on no DEL
  // list); DELs past the need spill into the open card anyway.
  final depts = {for (final c in courseGraph.linked(id)) c.split(' ').first};
  if (depts.any(departments[a]?.contains ?? (_) => false)) {
    return Elective.del2;
  }
  if (depts.any(departments[b]?.contains ?? (_) => false)) {
    return Elective.del1;
  }
  if (taken == Elective.open) return taken;
  if (del[a]?.contains(id) ?? false) return Elective.del2;
  if (del[b]?.contains(id) ?? false) return Elective.del1;
  return Elective.open;
}

/// Course ids whose category the student set by hand. Theirs is final: the
/// department rules below never move them. Loaded with the settings.
Set<String> pinnedCategories = {};

/// The first degree's core: the M.Sc. half of a dual, else the single one.
Elective firstDegreeCore(String discipline) =>
    discipline.startsWith('--') ? Elective.cdc2 : Elective.cdc1;

/// The category [c] counts toward in the audit: exactly what the student
/// set, when they set it; the first degree's core for a common course; an
/// open elective for any other BITS course; its own for a core course (null
/// when it has none); [electiveFor] for an elective. With no discipline,
/// its own.
Elective? auditCategory(Course c, String discipline) {
  final e = Elective.fromTag(c.elective);
  if (discipline == '----' || pinnedCategories.contains(c.id.trim())) return e;
  // A dual's common-core row is shared with the B.E. half's own chart, not
  // exclusive to the M.Sc. half — first-year and PS courses count toward
  // neither half's core, only toward a single degree's (BUG-31).
  if (e == null && commonCore.contains(c.id.trim())) {
    return isDualDiscipline(discipline) ? null : firstDegreeCore(discipline);
  }
  // Any other BITS course is an open elective, tagged or not.
  if (e == null && c.id.trim().startsWith('BITS ')) return Elective.open;
  if (!_isElective(e)) return e;
  return electiveFor(c.id, e!, discipline);
}

/// Reference data, per discipline half ("A7", "B3"…).
const Map<String, Requirement> requirements = {
  'AD': Requirement(15, 48, 4, 12),
  'AA': Requirement(14, 48, 4, 12),
  'AB': Requirement(15, 48, 4, 12),
  'AC': Requirement(14, 48, 4, 12),
  'AJ': Requirement(14, 48, 4, 12),
  'A1': Requirement(15, 45, 5, 15),
  'A2': Requirement(17, 57, 4, 12),
  'A3': Requirement(15, 49, 4, 12),
  'A4': Requirement(16, 56, 4, 12),
  'A5': Requirement(16, 48, 4, 12),
  'A7': Requirement(14, 48, 4, 12),
  'A8': Requirement(14, 48, 4, 12),
  'A9': Requirement(13, 43, 5, 15),
  'B1': Requirement(14, 44, 5, 15),
  'B2': Requirement(12, 37, 5, 15),
  'B3': Requirement(14, 42, 6, 18),
  'B4': Requirement(14, 42, 5, 15),
  'B5': Requirement(15, 45, 4, 15),
  'B7': Requirement(15, 45, 5, 15),
  'B-': Requirement(0, 0, 0, 0),
};

/// Whether [c] counts for the audit: a letter grade, a grade that earns
/// credits without points (GD or config/grades.toml), or Ongoing, read from
/// the Actual profile only. Ongoing counts here and never in the CGPA.
bool countsTowardDegree(Course c) =>
    c.grade1 > 0 ||
    creditsWithoutPoints(c.grade1) ||
    c.grade1 == GradeCode.ongoing;

/// Codes of the common core: first-year and shared courses the chart gives
/// no half. They count as the first degree's core (B3 in B3A7).
Set<String> get commonCore => _commonCore.of(catalog);
final _commonCore = PerCatalog(
  (c) => {
    ...nonelist,
    for (final r in [...c.chartOld, ...c.chartNew])
      if (Elective.fromTag(r.elective) == null) r.id,
  },
);

/// [c] counts toward the degree but toward no requirement: no CDC or
/// elective category, and not common core. The Degree page lists these to
/// be assigned. An id that is not a course code cannot be judged, so it is
/// left where it was.
bool isUnassigned(Course c, String discipline) =>
    countsTowardDegree(c) &&
    auditCategory(c, discipline) == null &&
    !commonCore.contains(c.id.trim()) &&
    RegExp(r'^[A-Z]{2,5}\s+[A-Z]\d{3}').hasMatch(c.id.trim());

/// Passed courses whose [auditCategory] is in [categories]; null stands for
/// a core course with no half, never an unassigned one.
Iterable<Course> _passed(
  Iterable<Course> courses,
  String discipline,
  Set<Elective?> categories,
) => courses.where((c) {
  if (!countsTowardDegree(c)) return false;
  final e = auditCategory(c, discipline);
  return categories.contains(e) && (e != null || !isUnassigned(c, discipline));
});

/// Passed credits in [category], under [discipline]'s elective rules.
double earnedCredits(
  Elective category,
  Iterable<Course> courses, {
  String discipline = '----',
}) => _passed(courses, discipline, {
  category,
}).fold(0.0, (sum, c) => sum + c.credits);

/// Passed courses in [category]. Codes the course graph joins, including
/// ids that differ only by a lowercase `l` for `1` (§2.10), are one course.
int earnedCourses(
  Elective category,
  Iterable<Course> courses, {
  String discipline = '----',
}) =>
    _passed(courses, discipline, {
      category,
    }).map((c) => courseGraph.canonical(c.id)).toSet().length;

/// One card of the audit. A null requirement means none is shown.
class AuditCategory {
  const AuditCategory({
    required this.category,
    required this.label,
    required this.courses,
    required this.credits,
    this.requiredCourses,
    this.requiredCredits,
    this.members = const [],
    this.spilled = const [],
  });

  /// The card's category; CDC1 for the one core card a sheet gives.
  final Elective category;

  /// "CDC (A7)", "Humanity Electives"…
  final String label;

  /// The number of courses counted.
  final int courses;

  /// The credits counted.
  final double credits;

  /// The courses required, if a requirement is shown.
  final int? requiredCourses;

  /// The credits required, if a requirement is shown.
  final int? requiredCredits;

  /// The courses counted here, to list when the card is opened.
  final List<Course> members;

  /// Of [members], HELs and DELs taken beyond their own requirement, which
  /// count here as open electives.
  final List<Course> spilled;

  /// Whether the required credits and courses are met.
  bool get complete =>
      requiredCredits != null &&
      requiredCredits! > 0 &&
      credits >= requiredCredits! &&
      courses >= (requiredCourses ?? 0);

  /// Whether no course counts here yet.
  bool get notStarted => courses == 0;
}

/// The degree audit: total credits and one [AuditCategory] card each.
class DegreeAudit {
  const DegreeAudit(
    this.totalCredits,
    this.categories, {
    this.creditsLeft,
    this.ongoingCredits = 0,
    this.unassigned = const [],
  });

  /// Credits shown on the home screen's CGPA card, plus Ongoing ones: done
  /// for the degree, though not yet in the CGPA.
  final double totalCredits;

  /// The audit cards.
  final List<AuditCategory> categories;

  /// With a sheet's needs: what every card still lacks, added up.
  final double? creditsLeft;

  /// Of [totalCredits], how many are Ongoing.
  final double ongoingCredits;

  /// Counted courses that belong to no requirement.
  final List<Course> unassigned;
}

/// The audit for [discipline] ("B3A7", "--A7", "----" for none), in the order
/// the old analytics page showed it. Empty when no discipline is chosen.
/// [needs] from the student's own sheet win over the reference data, and
/// bring one card for every core course in place of one per half.
DegreeAudit degreeAudit(
  Iterable<Course> all,
  String discipline, {
  DegreeNeeds? needs,
}) {
  if (discipline == '----') return const DegreeAudit(0, []);
  final d = discipline.padRight(4, '-');
  final first = d.substring(0, 2);
  final second = d.substring(2, 4);
  // As the old page filtered: with no first half, only the second counts.
  final mine =
      all
          .where(
            (c) =>
                c.discipline == (first != '--' ? first : second) ||
                c.discipline == (first != '--' ? second : 'ccccc'),
          )
          .toList();
  final noReq = discipline.startsWith('B-');
  final sheet = needs?.degree == discipline ? needs : null;

  // A need of nothing at all shows the totals alone.
  AuditCategory card(
    Elective e,
    String label,
    Need? need, {
    Set<Elective?>? counts,
    Iterable<Course>? courses,
    List<Course> spilled = const [],
  }) {
    final passed = courses ?? _passed(mine, discipline, counts ?? {e});
    final set = need != null && (need.courses > 0 || need.units > 0);
    return AuditCategory(
      category: e,
      label: label,
      members: passed.toList(),
      spilled: spilled,
      courses: passed.map((c) => courseGraph.canonical(c.id)).toSet().length,
      credits: passed.fold(0.0, (s, c) => s + c.credits),
      requiredCourses: set ? need.courses : null,
      requiredCredits: set ? need.units : null,
    );
  }

  Need? cdc(Requirement? r) =>
      r == null ? null : (courses: r.cdcCourses, units: r.cdcCredits);
  Need? del(Requirement? r) =>
      r == null ? null : (courses: r.delCourses, units: r.delCredits);

  final a = requirements[second];
  final b = noReq ? null : requirements[first];
  final hasA = second.startsWith('A'), hasB = discipline.startsWith('B');
  // A dual's sheet gives one DEL total; each half keeps its own card, with
  // the reference data's share.
  final dual = hasA && hasB;
  final core = sheet?.cdc;
  final del2Need = dual ? del(a) : sheet?.del ?? del(a);
  final del1Need = dual || noReq ? del(b) : sheet?.del ?? del(b);
  final helNeed = sheet?.hel ?? (courses: 3, units: 8);
  // HELs, DELs and (with no sheet) the CDCs count toward their own
  // requirement until its credits are met, earliest first; any after that
  // are open electives, not just summed past 100% (BUG-12/31).
  final hel = _fill(_passed(mine, discipline, {Elective.humanity}), helNeed);
  final del2 = _fill(_passed(mine, discipline, {Elective.del2}), del2Need);
  final del1 = _fill(_passed(mine, discipline, {Elective.del1}), del1Need);
  final cdc1 =
      core == null
          ? _fill(_passed(mine, discipline, {Elective.cdc1}), cdc(b))
          : null;
  final cdc2 =
      core == null
          ? _fill(_passed(mine, discipline, {Elective.cdc2}), cdc(a))
          : null;
  final spilled = [
    ...hel.spill,
    if (hasA) ...del2.spill,
    if (hasB) ...del1.spill,
    if (hasB) ...?cdc1?.spill,
    if (hasA) ...?cdc2?.spill,
  ];
  final cards = [
    if (core != null)
      card(
        Elective.cdc1,
        'Core courses (CDC)',
        core,
        counts: {null, Elective.cdc1, Elective.cdc2},
      ),
    if (hasB) ...[
      if (cdc1 != null)
        card(Elective.cdc1, '$first Core · CDC1', cdc(b), courses: cdc1.keep),
      card(
        Elective.del1,
        dual ? 'Disciplinary Elective 1' : 'Disciplinary Electives',
        del1Need,
        courses: del1.keep,
      ),
    ],
    if (hasA) ...[
      if (cdc2 != null)
        card(
          Elective.cdc2,
          dual ? '$second Core · CDC2' : '$second Core',
          cdc(a),
          courses: cdc2.keep,
        ),
      card(
        Elective.del2,
        dual ? 'Disciplinary Elective 2' : 'Disciplinary Electives',
        del2Need,
        courses: del2.keep,
      ),
    ],
    card(Elective.humanity, 'Humanity Electives', helNeed, courses: hel.keep),
    card(
      Elective.open,
      'Open Electives',
      sheet?.el ?? (hasB ? null : (courses: 5, units: 15)),
      courses: [
        ..._passed(mine, discipline, {Elective.open}),
        ...spilled,
      ],
      spilled: spilled,
    ),
  ];
  final ongoing = latestAttempts(mine, Profile.actual, semestersFor(discipline))
      .where((c) => c.grade1 == GradeCode.ongoing)
      .fold(0.0, (s, c) => s + c.credits);
  return DegreeAudit(
    cumulativeTally(
          all,
          discipline: discipline,
          profile: Profile.actual,
        ).shownCredits +
        ongoing,
    cards,
    ongoingCredits: ongoing,
    unassigned: [
      for (final c in mine)
        if (isUnassigned(c, discipline)) c,
    ],
    // Always the sum of what each card still needs, so this agrees with
    // every card's own "X credits to go" (BUG-12: they used to be two
    // different numbers whenever there was no imported sheet).
    creditsLeft: cards.fold<double>(
      0,
      (s, c) =>
          s + ((c.requiredCredits ?? 0) - c.credits).clamp(0, double.infinity),
    ),
  );
}

/// [courses] in the order taken, split where [need]'s credits are met: the
/// course that reaches them still counts. No need, or one of no credits,
/// keeps every course.
({List<Course> keep, List<Course> spill}) _fill(
  Iterable<Course> courses,
  Need? need,
) {
  // Every semester, a dual's fifth year included.
  final order = semestersFor('B3A7');
  int at(Course c) {
    final i = order.indexOf(c.sem);
    return i < 0 ? order.length : i;
  }

  final sorted =
      courses.indexed.toList()..sort((x, y) {
        final bySem = at(x.$2).compareTo(at(y.$2));
        return bySem != 0 ? bySem : x.$1.compareTo(y.$1);
      });
  final units = need?.units ?? 0;
  if (units <= 0) return (keep: [for (final (_, c) in sorted) c], spill: []);
  final keep = <Course>[], spill = <Course>[];
  var got = 0.0;
  for (final (_, c) in sorted) {
    if (got >= units) {
      spill.add(c);
    } else {
      keep.add(c);
      got += c.credits;
    }
  }
  return (keep: keep, spill: spill);
}
