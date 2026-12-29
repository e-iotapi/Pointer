import 'dart:async';

import 'package:cgpa_calculator/admin/admin_home.dart' show termSpan;
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/shared/dates.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/scope_chip.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/shared/widgets/select_row.dart';
import 'package:cgpa_calculator/admin/dept_list.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/catalog/course_search.dart';
import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/core/roles/role_defs.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/timings.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cgpa_calculator/admin/views/admin_grant_view.g.dart';
import 'package:cgpa_calculator/admin/views/admin_grant_view_model.g.dart';
import 'package:cgpa_calculator/admin/grant_form_dept_sheet.dart';
import 'package:cgpa_calculator/admin/grant_form_helpers.dart';

export 'package:cgpa_calculator/admin/grant_form_dept_sheet.dart';
export 'package:cgpa_calculator/admin/grant_form_helpers.dart' show grantLabel;

/// What the form opens with, e.g. from Roster › Volunteers: Appoint as CR.
typedef GrantPrefill = ({GrantRole? role, String? email, String? scope});

/// Board `AdminGrant`: appoint by address. Only someone who has signed in
/// can be appointed; campus is read from the address, never picked; one
/// scope per grant (§4, §16.3 fix 12).
class AdminGrant extends StatefulWidget {
  const AdminGrant({super.key, this.prefill, this.closeOffers = const []});
  final GrantPrefill? prefill;

  /// Volunteer offers the appointment closes, in its batch (§16.3 fix 16).
  final List<String> closeOffers;

  @override
  State<AdminGrant> createState() => _AdminGrantState();
}

class _AdminGrantState extends State<AdminGrant> {
  late final _email = TextEditingController(text: widget.prefill?.email ?? '');
  late final _course = TextEditingController(
    text:
        widget.prefill?.role == GrantRole.course
            ? widget.prefill?.scope ?? ''
            : '',
  );
  late GrantRole? _role = widget.prefill?.role ?? _tiers.lastOrNull?.role;
  bool _secretary = false;

  /// The custom role picked, when [_role] is [GrantRole.custom].
  RoleDef? _customDef;

  /// Electives (GEN, B2): a department grant with no branch.
  late bool _electives = widget.prefill?.scope == genDept;
  late String? _dept =
      widget.prefill?.role == GrantRole.dept ? widget.prefill?.scope : null;
  String? _programme;

  /// The picked row of the shared department list, for its label and tick.
  Branch? get _branch => switch (_dept) {
    null => null,
    final d => (
      dept: d,
      programme:
          (departments[d]?.programmes.length ?? 0) > 1 ? _programme : null,
    ),
  };
  String? _found; // the person's name
  bool _looked = false, _busy = false, _early = false;
  DateTime? _earlier;
  GrantTerms _terms = defaultTerms;
  Timer? _debounce;

  final _roles = myRoles.value;

  RoleDefs get _defs => _roles.roleDefs;

  /// The roles this person may appoint: the built-ins by [MyRoles.mayAppoint]
  /// (M1), a secretary by a president's own say.
  List<GrantTier> get _tiers => [
    if (_roles.mayAppoint(_defs['admin']!)) GrantTier.admin,
    if (_roles.mayAppoint(_defs['president']!)) ...[
      GrantTier.president,
      GrantTier.electives,
    ],
    if (_roles.mayAppoint(_defs['president']!) ||
        _roles.presidencies.isNotEmpty)
      GrantTier.secretary,
    if (_roles.mayAppoint(_defs['cr']!)) GrantTier.course,
  ];

  /// Custom roles, after the built-ins, that this person may give.
  List<RoleDef> get _customRoles => [
    for (final d in _defs.byId.values)
      if (!d.builtin && _roles.mayAppoint(d, email: _address)) d,
  ];

  GrantTier? get _tier => switch (_role) {
    GrantRole.admin => GrantTier.admin,
    GrantRole.dept =>
      _electives
          ? GrantTier.electives
          : _secretary
          ? GrantTier.secretary
          : GrantTier.president,
    GrantRole.course => GrantTier.course,
    // Contributors are approved from requests, never granted by form.
    GrantRole.contributor || GrantRole.custom || null => null,
  };

  // "f20230800@goa" is enough; the campus domain is filled in.
  String get _address => fullBitsAddress(_email.text);
  String? get _campus =>
      _role == GrantRole.admin ? 'all' : campusOfAddress(_address);

  /// The role's own term, for a custom grant.
  int get _termDays =>
      _customDef?.termDays ?? termDays(_terms, _role ?? GrantRole.course);

  @override
  void initState() {
    super.initState();
    roleStore?.terms().then((t) {
      if (mounted) setState(() => _terms = t);
    });
    if (_address.isNotEmpty) _lookUp();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _email.dispose();
    _course.dispose();
    super.dispose();
  }

  /// Looks the address up 400 ms after typing stops; no button (N18).
  void _typed(String _) {
    _debounce?.cancel();
    setState(() {
      _looked = false;
      _found = null;
    });
    _debounce = Timer(const Duration(milliseconds: 400), _lookUp);
  }

  Future<void> _pickDept() async {
    final v = await showModalBottomSheet<Branch>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DeptSheet(campus: _campus, selected: _branch),
    );
    if (v == null || !mounted) return;
    setState(() {
      _dept = v.dept;
      _programme = v.programme ?? departments[v.dept]?.programmes.single;
    });
  }

  Future<void> _lookUp() async {
    final a = _address;
    if (a.isEmpty) return;
    final name = await roleStore?.personName(a);
    if (!mounted || a != _address) return;
    setState(() {
      _found = name;
      _looked = true;
    });
  }

  /// Why this cannot be granted, in words; null when it can.
  String? get _refusal => _addressRefusal ?? _courseRefusal;

  /// Why this address cannot hold the role; shown under the address.
  String? get _addressRefusal => grantAddressRefusal(
    _address,
    _role,
    me: roleStore?.me,
    custom: _customDef,
  );

  /// Why this course cannot be granted; shown under the course field, where
  /// it was typed, not off screen under the address.
  String? get _courseRefusal {
    if (_address.isEmpty || _addressRefusal != null) return null;
    final code = _course.text.trim().toUpperCase();
    // Only once no course starts with it: "C" is a code still being typed.
    if (_role == GrantRole.course &&
        code.isNotEmpty &&
        catalogLoaded &&
        !catalog.master.any((m) => bareCode(m.id).startsWith(bareCode(code))) &&
        _nameHits.isEmpty) {
      return '$code is not in the catalogue.';
    }
    if (_role == GrantRole.course && !_roles.owner && !_roles.admin) {
      final course = _course.text.trim();
      final ok = _roles.mayAppoint(
        _defs['cr']!,
        at: Reach(
          role: 'cr',
          campus: _campus ?? '',
          dept: course.isEmpty ? _roles.presidencies.firstOrNull?.scope : null,
          course: course.isEmpty ? null : course,
        ),
      );
      if (!ok) {
        return 'You appoint CRs for your own department, on your own campus.';
      }
    }
    return null;
  }

  String? get _scope => switch (_role) {
    GrantRole.admin => 'all',
    GrantRole.dept => _electives ? genDept : _dept,
    GrantRole.course =>
      _course.text.trim().isEmpty ? null : _course.text.trim().toUpperCase(),
    GrantRole.custom => 'role',
    GrantRole.contributor || null => null,
  };

  String _hitsFor = '';
  List<CourseHit> _hits = const [];

  /// Catalogue courses for what is typed: by code or by name.
  List<CourseHit> get _nameHits {
    final t = _course.text;
    if (t != _hitsFor) {
      _hitsFor = t;
      _hits = searchCourses(
        t,
        held: const [],
        // No programme: the CR form only needs the code and title.
        discipline: '----',
        limit: 6,
      );
    }
    return _hits;
  }

  /// Catalogue courses matching what is typed, until one is exact.
  List<CourseHit> get _suggestions {
    final q = bareCode(_course.text);
    if (q.length < 2 || _exactCourse) return const [];
    return _nameHits;
  }

  /// Whether the typed code is a catalogue course, spacing aside.
  bool get _exactCourse =>
      catalog.master.any((m) => bareCode(m.id) == bareCode(_course.text));

  /// A secretary ends with the appointing president's own term.
  DateTime? get _secretaryEnds {
    if (!_secretary) return null;
    final mine =
        _roles.presidencies
            .where((g) => g.campus == _campus && g.scope == _scope)
            .firstOrNull;
    return mine == null || mine.expiresAt.isAfter(_fullTerm)
        ? null
        : mine.expiresAt;
  }

  DateTime get _fullTerm =>
      DateTime.now().add(Duration(days: _termDays)).subtract(clockSlack);

  bool get _ready =>
      !_busy &&
      _found != null &&
      _refusal == null &&
      _campus != null &&
      _scope != null &&
      (_role != GrantRole.course || !catalogLoaded || _exactCourse) &&
      (_role != GrantRole.dept || _electives || _programme != null) &&
      (_role != GrantRole.custom || _customDef != null);

  Future<void> _grant() async {
    setState(() => _busy = true);
    try {
      final ok = await roleStore!.appoint(
        role: _role!,
        email: _address,
        campus: _campus!,
        scope: _scope!,
        programme: _role == GrantRole.dept && !_electives ? _programme : null,
        secretary: _role == GrantRole.dept && _secretary,
        roleId: _role == GrantRole.custom ? _customDef?.id : null,
        expiresAt:
            _early && _earlier != null
                ? _earlier!
                : _secretaryEnds ?? _fullTerm,
        closeOffers: widget.closeOffers,
      );
      if (!mounted) return;
      if (!ok) {
        setState(() => _found = null);
        return;
      }
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text('Appointed $_found.')));
      Navigator.of(context).maybePop();
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(problem(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A refusal, in the red box.
  Widget _refused(AppPalette p, String text) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: p.behind.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: p.behind.withValues(alpha: 0.6)),
    ),
    child: Text(
      text,
      style: TypeScale.caption.copyWith(
        fontSize: 11,
        height: 1.45,
        color: p.behind,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final batch = batchOfAddress(_address);
    final refusal = _addressRefusal;
    final role = _role;
    final canTerms = _roles.owner || _roles.admin;
    final ends = _early && _earlier != null ? _earlier! : null;
    final muted = TypeScale.caption.copyWith(
      fontSize: 11,
      height: 1.45,
      color: p.textMuted,
    );

    return PageFrame(
      header: const AdminGrantView(
        state: AdminGrantData(),
        actions: AdminGrantActions(),
      ),
      bottom: BottomAction(
        child: PrimaryButton(
          label:
              _busy
                  ? 'Granting…'
                  : grantLabel(
                    role,
                    _scope,
                    _found == null ? null : _campus,
                    secretary: _secretary,
                    roleName: _customDef?.name,
                  ),
          onPressed: _ready ? _grant : null,
        ),
      ),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppTextField(
                controller: _email,
                label: 'BITS student address',
                hint: 'f20230802@goa',
                labelAbove: true,
                onChanged: _typed,
              ),
              if (campusOfAddress(_address) != null || batch != null) ...[
                const SizedBox(height: Space.sm),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (campusOfAddress(_address) case final c?)
                      ScopeChip(campusName(c), icon: Icons.lock_outline),
                    if (batch != null)
                      ScopeChip('Student · $batch', muted: true),
                  ],
                ),
              ],
              if (_looked) ...[
                const SizedBox(height: Space.sm),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color:
                        _found == null
                            ? p.behind.withValues(alpha: 0.12)
                            : p.hero.withValues(alpha: p.isDark ? 0.22 : 0.45),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _found == null
                            ? Icons.close_rounded
                            : Icons.check_rounded,
                        size: 15,
                        color: _found == null ? p.behind : p.text,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _found == null
                              ? 'Can not be found'
                              : '$_found uses Pointer',
                          style: TypeScale.body.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _found == null ? p.behind : p.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(4, Space.sm, 4, 0),
                child: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(
                        text:
                            'Only someone who has signed in to Pointer can be '
                            'appointed; any other address shows ',
                      ),
                      TextSpan(
                        text: 'Can not be found',
                        style: TextStyle(
                          color: p.behind,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const TextSpan(
                        text:
                            '. Campus is read from the address and cannot be '
                            'picked.',
                      ),
                    ],
                  ),
                  style: muted,
                ),
              ),
              if (refusal != null) ...[
                const SizedBox(height: Space.sm),
                _refused(p, refusal),
              ],
            ],
          ),
        ),
        const SizedBox(height: Space.sm),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('Role'),
              ChoicePills<Object>(
                values: [..._tiers, ..._customRoles],
                selected: _role == GrantRole.custom ? _customDef : _tier,
                // "President" keeps the pills short (N18, G2).
                label:
                    (t) => switch (t) {
                      GrantTier t => t.label,
                      RoleDef d => '${d.name} · ${rolePillScope(d)}',
                      _ => '',
                    },
                onSelected:
                    (t) => setState(() {
                      if (t is RoleDef) {
                        _role = GrantRole.custom;
                        _customDef = t;
                        _secretary = _electives = false;
                      } else if (t is GrantTier) {
                        _role = t.role;
                        _customDef = null;
                        _secretary = t == GrantTier.secretary;
                        _electives = t == GrantTier.electives;
                      }
                    }),
              ),
              const Note(
                'Custom roles you may give are listed after the built-in '
                'ones. One custom role per person: this replaces any they '
                'hold.',
              ),
            ],
          ),
        ),
        if (role == GrantRole.custom && _customDef != null) ...[
          const SizedBox(height: Space.sm),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('Scope · set by the role'),
                ScopeChip(roleScopeText(_customDef!), icon: Icons.lock_outline),
                const Note(
                  'Change it in Roles; it applies to everyone holding the '
                  'role.',
                ),
              ],
            ),
          ),
        ] else if (role == GrantRole.dept || role == GrantRole.course) ...[
          const SizedBox(height: Space.sm),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('Scope · one per grant'),
                if (role == GrantRole.dept && _electives)
                  const Note(
                    'GEN · Electives. Manages the resources, reviews, '
                    'structures and professors of courses no department '
                    'owns. No branch, and no handover.',
                  )
                else if (role == GrantRole.dept) ...[
                  SelectRow(
                    text:
                        _dept == null
                            ? 'Choose a department'
                            : '${branchName(_branch!)} · '
                                '${branchCodes(_branch!)}',
                    placeholder: _dept == null,
                    onTap: _pickDept,
                  ),
                  if (_dept != null) ...[
                    const SectionLabel('Appointed for'),
                    ChoicePills<String>(
                      values: departments[_dept]!.programmes,
                      selected: _programme,
                      label: (c) => c,
                      onSelected: (c) => setState(() => _programme = c),
                      equal: true,
                    ),
                    Note(
                      departments[_dept]!.programmes.length > 1
                          ? 'Every ${departmentName(_dept!).toLowerCase()} '
                              'president controls all its branches, as '
                              'equals. The branch is kept for the roster and '
                              'for handover.'
                          : '${programmeName(_programme ?? '')} — kept for the '
                              'roster and for handover.',
                    ),
                  ],
                ] else ...[
                  AppTextField(
                    controller: _course,
                    label: 'Course code',
                    hint: 'EEE F211',
                    labelAbove: true,
                    onChanged: (_) => setState(() {}),
                  ),
                  if (_courseRefusal case final r?) ...[
                    const SizedBox(height: Space.sm),
                    _refused(p, r),
                  ],
                  // Always there, so the pills come and go inside it: a
                  // sibling appearing beside the field changed its
                  // semantics parent, and Flutter web then emptied the
                  // field mid-typing.
                  Semantics(
                    container: true,
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: _suggestions.isEmpty ? 0 : Space.sm,
                      ),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final h in _suggestions)
                            PillButton(
                              label: coursePillLabel(h, _course.text),
                              onPressed:
                                  () => setState(() => _course.text = h.id),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const Note(
                    'A CR\'s scope is the course, never a section. A CR of '
                    'three courses holds three grants.',
                  ),
                ],
              ],
            ),
          ),
        ],
        if (role != null) ...[
          const SizedBox(height: Space.sm),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('Expires'),
                ChoicePills<bool>(
                  values: const [false, true],
                  selected: _early,
                  label:
                      (e) =>
                          e
                              ? 'Earlier date'
                              : 'Full term · ${termSpan(_termDays)}',
                  onSelected: (e) async {
                    if (!e) return setState(() => _early = false);
                    final d = await showDatePicker(
                      context: context,
                      firstDate: DateTime.now().add(const Duration(days: 1)),
                      lastDate: _fullTerm,
                      initialDate: _fullTerm,
                    );
                    if (d != null) {
                      setState(() {
                        _early = true;
                        _earlier = d;
                      });
                    }
                  },
                ),
                if (_secretary && ends == null)
                  const Note(
                    'Ends with the department president\'s term, so both are '
                    'chosen together. A grant can end sooner, never later.',
                  )
                else
                  Note(
                    'Ends ${shortDay(ends ?? _fullTerm, year: true)}'
                    '${ends == null ? ', counted from today' : ''}. '
                    '${role == GrantRole.custom ? 'The term comes from the role. ' : ''}'
                    'A grant can end sooner than its term, never later.',
                  ),
                if (canTerms && role != GrantRole.custom)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => context.push(Routes.adminTerms),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Grant terms',
                                style: TypeScale.caption.copyWith(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.text,
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: p.text,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
