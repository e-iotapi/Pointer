import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/grading/marks.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/shared/format.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/count_pill.dart';
import 'package:cgpa_calculator/shared/widgets/dashed_outline.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/segmented.dart';
import 'package:cgpa_calculator/core/grading/official_scheme.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/storage/offerings.dart';
import 'package:cgpa_calculator/core/storage/overrides.dart';
import 'package:cgpa_calculator/core/grading/average_sources.dart';
import 'package:cgpa_calculator/features/marks/add_evaluative_helpers.dart';
import 'package:cgpa_calculator/features/marks/widgets/divergence.dart';
import 'package:cgpa_calculator/features/marks/views/marks_add_eval_view.g.dart';
import 'package:cgpa_calculator/features/marks/views/marks_add_eval_view_model.g.dart';
import 'package:flutter/material.dart';

part 'add_evaluative_state.dart';

/// Add or edit one evaluative: a single mark, or several parts of which all
/// or the best N count.
class AddEvaluativePage extends StatefulWidget {
  const AddEvaluativePage({
    super.key,
    required this.courseId,
    required this.weighted,
    required this.unassigned,
    this.existing,
    this.existingKey,
    this.official,
    this.averagesFrom,
  });

  final String courseId;
  final bool weighted;

  /// Weight not yet given to any other evaluative.
  final double unassigned;
  final Evaluative? existing;
  final String? existingKey;

  /// Set when [existing] follows this offering and is still official: a
  /// change to what it publishes asks first (docs/topics/02_data_sync_and_hive.md).
  final Offering? official;

  /// The course's offering, for where each class average comes from and
  /// the way back to a published one (§8).
  final Offering? averagesFrom;

  @override
  State<AddEvaluativePage> createState() => _AddEvaluativePageState();
}

class _AddEvaluativePageState extends _AddEvaluativeState {
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final n = _active.length;
    final draft = _draft;
    final name = _name.text.trim();
    final head = TypeScale.label.copyWith(
      fontSize: 9.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.4,
      color: p.textMuted,
    );
    Widget card(List<Widget> children) => Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: children,
      ),
    );

    return PageFrame(
      // The header is generated (`marks_add_eval`).
      header: MarksAddEvalView(
        state: MarksAddEvalData(
          eyebrow:
              '${widget.courseId} · '
              '${widget.existing == null ? 'NEW' : 'EDIT'} COMPONENT',
          title: name.isEmpty ? 'New component' : name,
          canDelete: widget.existingKey != null,
        ),
        actions: MarksAddEvalActions(
          onClose: () => _close(context),
          onDelete: _delete,
        ),
      ),
      bottom: BottomAction(
        child: PrimaryButton(
          label: widget.existingKey == null ? 'Add component' : 'Save',
          onPressed: draft == null ? null : _save,
        ),
      ),
      children: [
        if (widget.official != null) ...[
          const Notice(
            warning: true,
            text: TextSpan(
              children: [
                TextSpan(
                  text: 'Official component. ',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text:
                      'Your marks are always yours. Changing the weight, an '
                      'out of, a date or an average makes this component '
                      'yours, and it stops updating.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        card([
          AppTextField(
            controller: _name,
            label: 'COMPONENT NAME',
            labelAbove: true,
            onChanged: (_) => setState(() {}),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.weighted ? 'WEIGHT' : 'OUT OF', style: head),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      SizedBox(
                        width: 60,
                        child: CompactField(
                          c: _weight,
                          error: _weightError != null,
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      if (widget.weighted) ...[
                        const SizedBox(width: 5),
                        Text(
                          '%',
                          style: TypeScale.body.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.icon,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(child: _averageField(draft, head)),
            ],
          ),
          if (widget.weighted)
            Text(_unassignedLine(), style: head.copyWith(letterSpacing: 0)),
          if (_fieldProblem case final problem?)
            Text(
              problem,
              style: head.copyWith(letterSpacing: 0, color: p.behind),
            ),
        ]),
        const SizedBox(height: 10),
        card([
          SegmentedPair<bool>(
            a: (false, 'One mark'),
            b: (true, 'Several parts'),
            value: _several,
            onChanged:
                (several) => setState(() {
                  _several = several;
                  if (several && _parts.length < 2) {
                    _parts.add(EvalPartFields());
                  }
                }),
          ),
          if (_several && n >= 2) ...[
            Text('HOW MANY COUNT', style: head),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var k = n; k >= 1; k--)
                  CountPill(
                    label: k == n ? 'All $n' : 'Best $k of $n',
                    selected: (_best == 0 || _best >= n) ? k == n : _best == k,
                    onTap: () => setState(() => _best = k == n ? 0 : k),
                  ),
              ],
            ),
          ] else if (!_several)
            _singleRow(head),
        ]),
        if (_several) ...[
          const SizedBox(height: 10),
          _partsCard(draft, head, card),
        ],
        const SizedBox(height: 10),
        _preview(draft, p),
      ],
    );
  }

  String _unassignedLine() {
    final left = widget.unassigned - (double.tryParse(_weight.text) ?? 0);
    return left >= 0
        ? '${marks2(left)}% still unassigned'
        : '${marks2(-left)}% over 100';
  }

  Widget _averageField(Evaluative? draft, TextStyle head) {
    final p = AppPalette.of(context);
    final a =
        draft == null
            ? null
            : componentAverageOf(
              draft,
              widget.averagesFrom,
              detachedFor(widget.courseId),
            );
    final outOf = _partsOutOf;
    final shown =
        _average.text.trim().isEmpty &&
        a != null &&
        a.source != AverageSource.yours;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('CLASS AVERAGE', style: head),
        const SizedBox(height: 5),
        if (shown)
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Color.lerp(p.surface, p.hero, 0.4),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  marks2(a.value),
                  style: TypeScale.body.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: p.isDark ? p.hero : const Color(0xFF1F5240),
                  ),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    [
                      if (outOf > 0) 'of ${marks2(outOf)}',
                      a.source == AverageSource.official
                          ? 'official'
                          : 'from parts',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TypeScale.caption.copyWith(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: p.isDark ? p.hero : const Color(0xFF2C7A62),
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          SizedBox(
            height: 36,
            child: CompactField(
              c: _average,
              hint: outOf > 0 ? 'of ${marks2(outOf)}' : 'Optional',
              error:
                  boundedError(double.tryParse(_average.text), outOf) != null,
              onChanged: (_) => setState(() {}),
            ),
          ),
      ],
    );
  }

  Widget _singleRow(TextStyle head) {
    final f = _parts.first;
    final outOf = double.tryParse(f.outOf.text);
    void changed(String _) => setState(() {});
    Widget col(String label, Widget child, {double? width}) => SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(label, style: head), const SizedBox(height: 5), child],
      ),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        col(
          'YOU',
          CompactField(
            c: f.marks,
            error: boundedError(double.tryParse(f.marks.text), outOf) != null,
            onChanged: changed,
          ),
          width: 64,
        ),
        col(
          'OUT OF',
          CompactField(
            c: f.outOf,
            error: positiveError(outOf) != null,
            onChanged: changed,
          ),
          width: 64,
        ),
        col(
          'DATE',
          _DateChip(
            date: f.date,
            label: 'Date',
            onPick: () => _pickDate(f),
            onClear: () => setState(() => f.date = null),
          ),
          width: 64,
        ),
      ],
    );
  }

  Widget _partsCard(
    Evaluative? draft,
    TextStyle head,
    Widget Function(List<Widget>) card,
  ) {
    final p = AppPalette.of(context);
    final colHead = head.copyWith(fontSize: 8.5, letterSpacing: 0.2);
    final dropped =
        draft == null ? const <EvalPart>{} : droppedParts(draft).toSet();
    return LayoutBuilder(
      builder: (context, c) {
        final narrow =
            c.maxWidth < 340 || MediaQuery.textScalerOf(context).scale(1) > 1.3;
        Widget headCell(String t, double w) => SizedBox(
          width: w,
          child: Text(t, textAlign: TextAlign.center, style: colHead),
        );
        return card([
          Row(
            children: [
              Expanded(child: Text('PARTS', style: head)),
              if (!narrow) ...[
                headCell('DATE', 52),
                const SizedBox(width: 5),
                headCell('YOU', 40),
                const SizedBox(width: 5),
                headCell('OUT OF', 40),
                const SizedBox(width: 5),
                headCell('AVG', 46),
              ],
            ],
          ),
          for (final (i, f) in _parts.indexed)
            _partRow(
              f,
              i,
              narrow: narrow,
              dropped:
                  draft != null &&
                  i < draft.parts.length &&
                  dropped.contains(draft.parts[i]),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  'Averages fill in by themselves when the CR publishes '
                  'them. The copy button adds the next part below.',
                  style: TypeScale.caption.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: p.textMuted,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Semantics(
                button: true,
                label: 'Add a part',
                excludeSemantics: true,
                child: InkWell(
                  onTap: () => setState(() => _parts.add(EvalPartFields())),
                  customBorder: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: DashedOutline(
                    color: p.outline,
                    radius: 18,
                    child: SizedBox(
                      height: 36,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Center(
                          child: Text(
                            '+ Part',
                            style: TypeScale.caption.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: p.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ]);
      },
    );
  }

  Widget _partRow(
    EvalPartFields f,
    int i, {
    required bool narrow,
    required bool dropped,
  }) {
    final p = AppPalette.of(context);
    void changed(String _) => setState(() {});
    final outOf = double.tryParse(f.outOf.text);
    Widget field(Widget child, double w) {
      final box = SizedBox(width: w, child: child);
      return dropped
          ? DashedOutline(color: p.outline, radius: 11, child: box)
          : box;
    }

    final official = _partOfficial(i) && f.average.text.isNotEmpty;
    final fields = [
      field(
        _DateChip(
          date: f.date,
          label: 'Part ${i + 1} date',
          onPick: () => _pickDate(f),
          onClear: () => setState(() => f.date = null),
        ),
        52,
      ),
      field(
        CompactField(
          c: f.marks,
          hint: 'You',
          error: boundedError(double.tryParse(f.marks.text), outOf) != null,
          onChanged: changed,
        ),
        40,
      ),
      field(
        CompactField(
          c: f.outOf,
          hint: 'Of',
          error: positiveError(outOf) != null,
          onChanged: changed,
        ),
        40,
      ),
      field(
        official
            ? Tooltip(
              message: 'Published by the CR',
              child: CompactField(c: f.average, official: true),
            )
            : CompactField(
              c: f.average,
              hint: 'Avg',
              error:
                  boundedError(double.tryParse(f.average.text), outOf) != null,
              onChanged: changed,
            ),
        46,
      ),
    ];
    final partLabel = Text(
      dropped ? 'PART ${i + 1} · DROPPED' : 'PART ${i + 1}',
      style: TypeScale.label.copyWith(
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
        color: p.textMuted.withValues(alpha: 0.8),
      ),
    );
    return Opacity(
      opacity: dropped ? 0.6 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: TextField(
                    controller: f.name,
                    onChanged: changed,
                    style: TypeScale.body.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.text,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Part ${i + 1} name',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: BorderSide(color: p.outline),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: BorderSide(color: p.outline),
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Duplicate part ${i + 1}',
                onPressed:
                    () => setState(
                      () => _parts.insert(i + 1, EvalPartFields.after(f)),
                    ),
                icon: Icon(Icons.copy_rounded, color: p.textMuted, size: 16),
              ),
              if (_parts.length > 2)
                IconButton(
                  tooltip: 'Remove part ${i + 1}',
                  onPressed:
                      () => setState(() {
                        _parts.removeAt(i).dispose();
                        if (_best >= _parts.length) _best = 0;
                      }),
                  icon: Icon(Icons.close_rounded, color: p.textMuted, size: 15),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (narrow) ...[
            partLabel,
            const SizedBox(height: 4),
            Wrap(spacing: 5, runSpacing: 5, children: fields),
          ] else
            Row(
              children: [
                Expanded(child: partLabel),
                for (final (j, w) in fields.indexed) ...[
                  if (j > 0) const SizedBox(width: 5),
                  w,
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _preview(Evaluative? d, AppPalette p) {
    final value = d == null ? null : contribution(d);
    final avg = d == null ? null : componentAverage(d);
    final how = [
      if (d == null)
        'Fill in a name, a weight and each out of'
      else if (d.countBest > 0)
        'best ${d.countBest} of ${d.parts.length}'
      else if (d.parts.length > 1)
        'all ${d.parts.length} count'
      else
        'one mark',
      if (avg != null) 'class ${marks2(avg.value)}',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(15, 11, 15, 11),
      decoration: BoxDecoration(
        color: p.hero,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'THIS COMPONENT GIVES YOU',
                  style: TypeScale.label.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: p.onHero,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  how,
                  style: TypeScale.caption.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: p.onHeroMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: value == null ? '—' : value.toStringAsFixed(1),
                  style: TypeScale.display.copyWith(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    color: p.onHero,
                  ),
                ),
                if (d != null)
                  TextSpan(
                    text: ' / ${marks2(d.weight)}',
                    style: TypeScale.body.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.onHeroMuted,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
