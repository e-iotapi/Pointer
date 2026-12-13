part of 'maintain.dart';

/// `CrHome`'s COURSE AVERAGE: the CR types it on the course's scale (0 to
/// "Graded out of", see offering_scale.dart) once it is out; it is stored in
/// course units on this term's offering, with the scheme it belongs to.
class _CourseAverage extends StatefulWidget {
  const _CourseAverage({required this.o, required this.onSaved});
  final Offering o;
  final VoidCallback onSaved;

  @override
  State<_CourseAverage> createState() => _CourseAverageState();
}

class _CourseAverageState extends State<_CourseAverage> {
  late final double _scale = scaleOf(widget.o);
  late final double _units = courseUnits(
    weighted: widget.o.weighted,
    totalMarks: widget.o.totalMarks,
  );

  /// The saved average on the manager's scale.
  late final double? _shown = switch (widget.o.courseAverage) {
    final a? => toShown(a, scale: _scale, units: _units),
    null => null,
  };
  late final _c = TextEditingController(text: _shown == null ? '' : _n(_shown));
  bool _saving = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// The typed value: null when blank, NaN when it isn't 0 to the scale.
  double? get _value {
    final t = _c.text.trim();
    if (t.isEmpty) return null;
    final v = double.tryParse(t);
    return v == null || v < 0 || v > _scale ? double.nan : v;
  }

  Future<void> _save() async {
    final o = widget.o;
    final v = _value;
    setState(() => _saving = true);
    try {
      await _store.save(
        Offering(
          courseId: o.courseId,
          campus: o.campus,
          term: o.term,
          weighted: o.weighted,
          totalMarks: o.totalMarks,
          components: o.components,
          courseAverage:
              v == null ? null : toStored(v, scale: _scale, units: _units),
          professors: o.professors,
          updatedAt: o.updatedAt,
          outOf: o.outOf,
        ),
        v == null
            ? 'Cleared the course average for ${o.courseId} in '
                '${termLabel(o.term)}'
            : 'Set the course average for ${o.courseId} in '
                '${termLabel(o.term)} to ${_n(v)} of ${_n(_scale)}',
      );
      widget.onSaved();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(problem(e))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final v = _value;
    final bad = v != null && v.isNaN;
    final changed = v != _shown && !bad;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: AppTextField(
                  controller: _c,
                  label: 'Out of ${_n(_scale)}',
                  hint: 'Blank until it is out',
                  number: true,
                  labelAbove: true,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: Space.sm),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: PillButton(
                  label: _saving ? 'Saving…' : 'Save',
                  selected: true,
                  onPressed: changed && !_saving ? _save : null,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.xs),
        Text(
          bad
              ? 'Type a number from 0 to ${_n(_scale)}.'
              : 'Stored against this term and this component set. Students '
                  'see it beside their own marks; clear it to take it back.',
          style: TypeScale.caption.copyWith(
            height: 1.45,
            color: bad ? p.behind : p.textMuted,
          ),
        ),
      ],
    );
  }
}

Text _name(String name) => Text(
  name,
  style: TypeScale.body.copyWith(fontSize: 13, fontWeight: FontWeight.w700),
);

/// Board `CrHome`: one course, as its CR keeps it this term (§13.3).
class CrHome extends StatelessWidget {
  const CrHome({super.key, required this.campus, required this.courseId});
  final String campus, courseId;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    // Large text puts a component's chips under its name.
    final stack = MediaQuery.textScalerOf(context).scale(10) > 12;
    return Loaded<Offering?>(
      cacheKey: 'cr-home|$campus|$courseId',
      load: () => _store.offering(courseId, campus, maintainedTerm),
      peek: () => _store.peekOffering(courseId, campus, maintainedTerm),
      builder: (context, o, reload) {
        Future<void> edit() async {
          final existing = await freshOffering(courseId, campus, o);
          if (!context.mounted) return;
          final saved = await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder:
                  (_) => AdminSchemeEditorPage(
                    courseId: courseId,
                    campus: campus,
                    term: maintainedTerm,
                    existing: existing,
                  ),
            ),
          );
          if (saved == true) reload();
        }

        return PageFrame(
          header: PageHeader(eyebrow: 'COURSE MANAGER', title: courseId),
          children: [
            ScopePills(campus: campus, scope: termLabel(maintainedTerm)),
            const SizedBox(height: Space.xs),
            Text(
              courseTitle(courseId),
              style: TypeScale.body.copyWith(color: p.textMuted),
            ),
            const SizedBox(height: Space.md),
            TakenBy(
              campus: campus,
              courseId: courseId,
              offering: o,
              onSaved: reload,
            ),
            const SizedBox(height: Space.md),
            Row(
              children: [
                const Expanded(child: SectionLabel('Evaluation scheme')),
                TextLink(o?.hasScheme ?? false ? 'Edit' : 'Add', onTap: edit),
              ],
            ),
            if (o == null || !o.hasScheme)
              const Note(
                'No scheme yet. Students see their own components until you '
                'add one.',
              )
            else ...[
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, c) in o.components.indexed) ...[
                      if (i > 0) const CardDivider(),
                      InkWell(
                        onTap: edit,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 52),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 10,
                            ),
                            child: Flex(
                              direction:
                                  stack ? Axis.vertical : Axis.horizontal,
                              crossAxisAlignment:
                                  stack
                                      ? CrossAxisAlignment.start
                                      : CrossAxisAlignment.center,
                              children: [
                                if (stack)
                                  _name(c.name)
                                else
                                  Expanded(child: _name(c.name)),
                                const SizedBox(width: Space.sm, height: 6),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    MiniChip(
                                      o.weighted
                                          ? '${_n(c.weight)}%'
                                          : _n(c.weight),
                                      ink: p.text,
                                    ),
                                    const SizedBox(width: 5),
                                    if (c.average case final a?)
                                      MiniChip(
                                        'avg ${a.toStringAsFixed(1)}',
                                        fill: p.hero,
                                        ink: p.onHero,
                                      )
                                    else
                                      const MiniChip('no avg', dashed: true),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: Space.xs),
              Text(
                '${schemeLine(o)} · edited by '
                '${o.updatedByName.isEmpty ? 'someone' : o.updatedByName} '
                '${ago(DateTime.fromMillisecondsSinceEpoch(o.updatedAt))}',
                style: TypeScale.caption.copyWith(color: p.textMuted),
              ),
            ],
            const SectionLabel('Course average'),
            if (o == null || !o.hasScheme)
              const Note(
                'Add the scheme first. An average without its components '
                'compares nothing.',
              )
            else
              _CourseAverage(o: o, onSaved: reload),
            const SizedBox(height: Space.md),
            CourseResources(campus: campus, courseId: courseId),
          ],
        );
      },
    );
  }
}
