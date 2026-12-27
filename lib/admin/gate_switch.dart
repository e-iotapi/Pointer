import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/shared/dates.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/shared/widgets/icon_tile.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/reviews/gate_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/reviews/gate_state.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/icon_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'package:cgpa_calculator/admin/views/admin_gate_view.g.dart';
import 'package:cgpa_calculator/admin/views/admin_gate_view_model.g.dart';

const _gateCampuses = ['goa', 'hyderabad', 'pilani'];

/// Board `CompulsorySwitch`: the review gate's own page, opened from
/// Controls › Reviews (owners and admins only; admins on their own campus).
class GateSwitchPage extends StatelessWidget {
  const GateSwitchPage({super.key, required this.campus});
  final String campus;

  @override
  Widget build(BuildContext context) => PageFrame(
    header: AdminGateView(
      state: AdminGateData(eyebrow: 'AT · ${campus.toUpperCase()}'),
      actions: const AdminGateActions(),
    ),
    children: [GateSwitchRow(campus: campus)],
  );
}

/// The switch for a campus. Switching on asks first (`SwitchOn`); off does
/// not.
class GateSwitchRow extends StatefulWidget {
  const GateSwitchRow({super.key, required this.campus});
  final String campus;

  @override
  State<GateSwitchRow> createState() => _GateSwitchRowState();
}

class _GateSwitchRowState extends State<GateSwitchRow> {
  late String _campus = widget.campus;
  GateInfo? _info;
  bool _busy = false;
  String? _failed;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Draws the saved row at once, then refreshes behind it.
  Future<void> _load() async {
    final roles = roleStore;
    if (roles == null) return;
    final c = _campus;
    setState(() {
      _info = peekGateInfo(_campus);
      _failed = null;
    });
    try {
      final v = await gateInfo(c);
      if (mounted && c == _campus) setState(() => _info = v);
    } catch (e) {
      if (mounted && c == _campus && _info == null) {
        setState(() => _failed = problem(e));
      }
    }
  }

  Future<void> _set(bool on) async {
    if (on &&
        await showDialog<bool>(
              context: context,
              builder:
                  (_) => IconDialog(
                    icon: Icons.lock_outline_rounded,
                    title: 'Turn on forced reviews for ${campusName(_campus)}?',
                    body:
                        'Every student will need to review their electives, up '
                        'to 5, before they can read any review. You can turn '
                        'it off any time.',
                    primary: 'Turn on',
                    secondary: 'Cancel',
                  ),
            ) !=
            true) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await GateStore(roleStore!).set(_campus, on);
      await forget('gateinfo|$_campus');
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(problem(e))));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  String _status() {
    final i = _info;
    final since =
        i?.at == null || !i!.on
            ? null
            : shortDay(DateTime.fromMillisecondsSinceEpoch(i.at!), year: true);
    final by = i != null && i.on ? i.by : null;
    return 'Turned on by: ${by ?? 'not on yet'} · since: ${since ?? '—'}';
  }

  @override
  Widget build(BuildContext context) {
    final on = _info?.on ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (myRoles.value.owner) ...[
          ChoicePills<String>(
            values: _gateCampuses,
            selected: _campus,
            label: campusName,
            onSelected: (c) {
              _campus = c;
              _load();
            },
          ),
          const SizedBox(height: Space.sm),
        ],
        if (_failed != null && _info == null) ...[
          Notice(text: TextSpan(text: _failed), warning: true),
          const SizedBox(height: Space.sm),
          SizedBox(
            height: Sizes.minTouch,
            child: OutlinedButton(onPressed: _load, child: const Text('Try again')),
          ),
          const SizedBox(height: Space.sm),
        ],
        AppCard(
          padding: EdgeInsets.zero,
          child: CardRow(
            leading: IconTile(Icons.lock_outline_rounded),
            title: 'Compulsory reviews',
            titleLines: 2,
            subtitle:
                'Students from 2-2 on must review their electives before '
                'reading reviews.',
            minHeight: 58,
            trailing: Semantics(
              label: 'Compulsory reviews',
              child: Switch(
                value: on,
                onChanged: _busy || _info == null ? null : _set,
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
        for (final t in [
          _status(),
          'Needed per student = the smaller of the electives they have '
              'taken and 5.',
        ])
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Text(
              t,
              style: TypeScale.caption.copyWith(
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                height: 1.45,
                color: AppPalette.of(context).textMuted,
              ),
            ),
          ),
      ],
    );
  }
}
