part of 'add_evaluative_page.dart';

/// Fields, validation and saving; the layout is in [_AddEvaluativePageState].
abstract class _AddEvaluativeState extends State<AddEvaluativePage> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _weight = TextEditingController(
    text: widget.existing == null ? '' : marks2(widget.existing!.weight),
  );
  late final _average = TextEditingController(
    text:
        widget.existing?.average == null
            ? ''
            : marks2(widget.existing!.average!),
  );
  late final List<EvalPartFields> _parts = [
    for (final p in widget.existing?.parts ?? const <EvalPart>[])
      EvalPartFields(p),
  ];

  /// A new component opens on Several parts, the same layout as editing one
  /// (two blank parts); a saved one keeps the shape it was saved with.
  late bool _several =
      widget.existing == null || widget.existing!.parts.length > 1;
  late int _best = widget.existing?.countBest ?? 0;

  /// A snapshot of every field, taken once the initial (possibly padded)
  /// parts are in place — compared against on close to ask before
  /// discarding (BUG-18).
  late final String _initialSnapshot;

  @override
  void initState() {
    super.initState();
    if (_parts.isEmpty) _parts.add(EvalPartFields());
    if (_several && _parts.length < 2) _parts.add(EvalPartFields());
    _initialSnapshot = _snapshot();
  }

  String _snapshot() => [
    _name.text,
    _weight.text,
    _average.text,
    _several,
    _best,
    for (final f in _parts)
      [f.name.text, f.marks.text, f.outOf.text, f.average.text, f.date ?? ''],
  ].join('|');

  bool get _dirty => _snapshot() != _initialSnapshot;

  /// "Discard changes?" before closing with unsaved edits (BUG-18), the
  /// same confirm-dialog pattern used elsewhere (e.g. removing a course).
  Future<void> _close(BuildContext context) async {
    if (!_dirty) {
      Navigator.of(context).maybePop();
      return;
    }
    final discard = await confirmDialog(
      context,
      title: 'Discard changes?',
      body: 'The marks you typed for this component will be lost.',
      cancel: 'Keep editing',
      action: 'Discard',
      danger: true,
    );
    if (discard && context.mounted) Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _name.dispose();
    _weight.dispose();
    _average.dispose();
    for (final p in _parts) {
      p.dispose();
    }
    super.dispose();
  }

  List<EvalPartFields> get _active =>
      _several ? _parts : _parts.take(1).toList();

  /// Weight field error: 0–100 when the course is weighted (BUG-04); just
  /// "more than 0" against the course's own total otherwise.
  String? get _weightError {
    final w = double.tryParse(_weight.text);
    return widget.weighted ? percentError(w) : positiveError(w);
  }

  /// Every part's out-of, summed — the maximum the top-level class average
  /// can't exceed.
  double get _partsOutOf => _active.fold<double>(
    0,
    (s, f) => s + (double.tryParse(f.outOf.text) ?? 0),
  );

  /// The first field problem as currently typed, or null — drives Save's
  /// disabled state and the one error line shown for the compact fields
  /// (BUG-04), which have no room of their own for per-field text.
  String? get _fieldProblem {
    if (_weightError != null) return _weightError;
    // Deliberately not gating on `widget.unassigned` going negative here:
    // that's the course-wide "adds up to over 100" rule, which is the CR
    // scheme editor's call (BUG-05, enforced there) — this page already
    // shows it as an informational line, not a hard stop, since the
    // component's own 0–100 range (above) is what BUG-04 asks for.
    for (final f in _active) {
      final o = double.tryParse(f.outOf.text);
      if (positiveError(o) case final err?) return err;
      if (boundedError(double.tryParse(f.marks.text), o) case final err?) {
        return err;
      }
      if (boundedError(double.tryParse(f.average.text), o) case final err?) {
        return err;
      }
    }
    return boundedError(double.tryParse(_average.text), _partsOutOf);
  }

  /// The evaluative as currently entered, or null if it cannot be saved.
  Evaluative? get _draft {
    final w = double.tryParse(_weight.text);
    final parts = [for (final f in _active) f.toPart(!_several)];
    if (_name.text.trim().isEmpty || w == null || w <= 0) return null;
    if (parts.any((p) => p == null)) return null;
    if (_fieldProblem != null) return null;
    return Evaluative(
      courseId: widget.courseId,
      name: _name.text.trim(),
      weight: w,
      parts: parts.cast<EvalPart>(),
      countBest: _several && _best < parts.length ? _best : 0,
      average: double.tryParse(_average.text.trim()),
      sourceId: widget.existing?.sourceId,
    );
  }

  /// Whether a change to the official component may go ahead: true when it is
  /// not official, or the student made it theirs just now.
  Future<bool> _makeMine(String change) async {
    final off = widget.official, old = widget.existing;
    if (off == null || old == null) return true;
    final mine = await confirmDivergence(
      context,
      name: old.name,
      change: change,
    );
    if (mine) {
      await detach(widget.courseId, {
        componentGranule(old.sourceId!): off.updatedAt,
      });
    }
    return mine;
  }

  Future<void> _save() async {
    var e = _draft;
    final old = widget.existing;
    if (e == null) return;
    final change =
        old == null ? null : structuralChange(old, e, widget.weighted);
    if (change != null && !await _makeMine(change)) {
      // Keep official: only the marks are saved, on the official structure.
      e = Evaluative.fromJson(old!.toJson());
      for (final (i, p) in e.parts.indexed) {
        if (i < _draft!.parts.length) p.marks = _draft!.parts[i].marks;
      }
    }
    final back = old == null ? false : await _averages(old, e);
    await saveEvaluative(e, key: widget.existingKey);
    if (back && widget.averagesFrom != null) {
      await applyOfficial(widget.courseId, widget.averagesFrom!);
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Typing over a published average detaches that one average, with the
  /// same warning; clearing one you typed brings the official back (§8).
  /// Keep official puts the averages back as they were. True when an
  /// official average should be restored after saving.
  Future<bool> _averages(Evaluative old, Evaluative e) async {
    final off = widget.averagesFrom;
    final changes = averageChanges(old, e);
    if (off == null || changes.isEmpty) return false;
    final detached = detachedFor(widget.courseId);
    final cleared = <String>{
      for (final g in changes.keys)
        if (detached.containsKey(g) &&
            (g == componentAverageGranule(old.sourceId!)
                ? e.average == null
                : e.parts[int.parse(g.split('.').last)].average == null))
          g,
    };
    if (cleared.isNotEmpty) await reattach(widget.courseId, cleared.contains);
    final typed = {
      for (final g in changes.keys)
        if (!cleared.contains(g) && !detached.containsKey(g)) g,
    };
    if (typed.isEmpty) return cleared.isNotEmpty;
    if (!mounted) return false;
    final mine = await confirmDivergence(
      context,
      name: '${old.name}\'s average',
      change: changes[typed.first]!,
    );
    if (mine) {
      await detach(widget.courseId, {for (final g in typed) g: off.updatedAt});
    } else {
      e.average = old.average;
      for (final (i, p) in e.parts.indexed) {
        if (i < old.parts.length) p.average = old.parts[i].average;
      }
    }
    return cleared.isNotEmpty;
  }

  Future<void> _delete() async {
    if (!await _makeMine('Removing it')) return;
    await deleteEvaluative(widget.existingKey!);
    if (mounted) Navigator.of(context).pop();
  }

  /// Whether part [i]'s average is still the published one.
  bool _partOfficial(int i) {
    final e = widget.existing;
    if (e == null || widget.averagesFrom == null || i >= e.parts.length) {
      return false;
    }
    return partAverageOf(
          e,
          i,
          widget.averagesFrom,
          detachedFor(widget.courseId),
        )?.source ==
        AverageSource.official;
  }

  Future<void> _pickDate(EvalPartFields f) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(f.date ?? '') ?? now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 5),
    );
    if (d != null) setState(() => f.date = isoDate(d));
  }
}

/// A compact date field: "8 Sep", or "Date"; set, a × clears it.
class _DateChip extends StatelessWidget {
  const _DateChip({
    required this.date,
    required this.label,
    required this.onPick,
    required this.onClear,
  });

  /// ISO date, or null.
  final String? date;
  final String label;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final set = date != null;
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(color: p.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 36,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: InkWell(
                onTap: onPick,
                child: Semantics(
                  button: true,
                  label: set ? '$label, ${shortDate(date!)}' : label,
                  excludeSemantics: true,
                  child: Container(
                    height: 36,
                    constraints: const BoxConstraints(minWidth: 36),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    child: Text(
                      set ? shortDate(date!) : 'Date',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TypeScale.caption.copyWith(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: set ? p.text : p.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (set)
              Tooltip(
                message: 'Clear date',
                child: InkWell(
                  onTap: onClear,
                  child: SizedBox(
                    width: 20,
                    height: 36,
                    child: Icon(Icons.close_rounded, size: 12, color: p.text),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
