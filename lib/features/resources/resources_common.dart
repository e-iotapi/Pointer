import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/resources/resource_store.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:flutter/material.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';

/// Board `ReportLink`: why, an optional note, send. Goes to the owners and
/// the department's president; the link stays up until one of them acts.
Future<void> reportLink(BuildContext context, Resource r) async {
  final store = resourceStore;
  if (store == null) return;
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ReportSheet(r: r, store: store),
  );
  if (sent == null || !context.mounted) return;
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(
          sent
              ? 'Reported. Thank you.'
              : 'You have already reported this link.',
        ),
      ),
    );
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.r, required this.store});
  final Resource r;
  final ResourceStore store;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  ReportReason? _reason;
  final _note = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final ok = await widget.store.report(
        widget.r,
        _reason!,
        note: _note.text,
      );
      if (mounted) Navigator.of(context).pop(ok);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = problem(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final r = widget.r;
    // Scrolls, so 2x text on a small phone never overflows (N37).
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 40,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: p.outline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 11),
          Text(
            'Report this link',
            style: TypeScale.title.copyWith(
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${r.title} · ${r.host}'
            '${r.addedByName.isEmpty ? '' : ' · added by ${r.addedByName}'}',
            style: TypeScale.caption.copyWith(
              fontSize: 11.5,
              height: 1.45,
              color: p.textMuted,
            ),
          ),
          const SizedBox(height: 11),
          for (final reason in ReportReason.values) ...[
            _ReasonButton(
              label: reason.label,
              on: _reason == reason,
              onTap: () => setState(() => _reason = reason),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 3),
          AppTextField(
            controller: _note,
            label: 'Add a note (optional)',
            dense: true,
          ),
          if (_error != null)
            Text(_error!, style: TypeScale.caption.copyWith(color: p.behind)),
          const SizedBox(height: 11),
          PrimaryButton(
            label: _busy ? 'Sending…' : 'Send report',
            onPressed: _reason == null || _busy ? null : _send,
          ),
          const SizedBox(height: 11),
          Text(
            'Goes to the owners and your department president. The link '
            'stays up until one of them acts.',
            style: TypeScale.caption.copyWith(height: 1.45, color: p.textMuted),
          ),
        ],
      ),
    );
  }
}

/// A 44 tall, radius 14, left-aligned reason with a radio dot; ink when on.
class _ReasonButton extends StatelessWidget {
  const _ReasonButton({
    required this.label,
    required this.on,
    required this.onTap,
  });
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final fg = on ? p.onInverse : p.text;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: on,
      child: Material(
        color: on ? p.inverse : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: on ? BorderSide.none : BorderSide(color: p.outline),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    on
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 16,
                    color: on ? p.hero : p.textMuted,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      style: TypeScale.body.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The "Are you the department president?" block: the owners' public contact,
/// nothing while it is switched off. Shared by every empty state that points
/// students at the people who can fix it.
Widget publicContactBlock(BuildContext context) {
  final p = AppPalette.of(context);
  final caption = TypeScale.caption.copyWith(height: 1.45, color: p.textMuted);
  return FutureBuilder<PublicContact?>(
    future: roleStore?.publicContact().catchError((_) => null),
    builder: (context, s) {
      final c = s.data;
      if (c == null || !c.enabled || c.target.isEmpty) {
        return const SizedBox.shrink();
      }
      final uri = switch (c.method) {
        'phone' => Uri.parse('tel:${c.target}'),
        'email' => Uri.parse('mailto:${c.target}'),
        _ => Uri.parse(
          'https://wa.me/${c.target.replaceAll(RegExp(r'[^0-9]'), '')}',
        ),
      };
      final tone = p.noticeTone;
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
              decoration: BoxDecoration(
                color: tone.fill,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ARE YOU THE DEPARTMENT PRESIDENT?',
                    style: TypeScale.label.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: tone.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'You can post resources for your whole department '
                    'once you have access. Get in touch and it takes a '
                    'minute to set up.',
                    style: TypeScale.body.copyWith(
                      fontSize: 12,
                      height: 1.45,
                      color: tone.text,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ContactRow(
                    name: c.name,
                    how: switch (c.method) {
                      'phone' => 'By phone',
                      'email' => 'By email',
                      _ => 'On WhatsApp',
                    },
                    onTap: () => openUrl('$uri'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'This block shows only while the owners keep a public '
              'contact switched on.',
              style: caption,
            ),
          ],
        ),
      );
    },
  );
}

/// Board `ResourcesEmpty` (§10.5): who can fix an empty department, with the
/// public contact when it is switched on.
class ResourcesEmpty extends StatelessWidget {
  const ResourcesEmpty({super.key, this.onRepresentatives});
  final VoidCallback? onRepresentatives;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          radius: 22,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
          child: Column(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: p.surfaceSunken,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(Icons.folder_outlined, size: 24, color: p.icon),
              ),
              const SizedBox(height: 12),
              Text(
                'No resources here yet',
                textAlign: TextAlign.center,
                style: TypeScale.body.copyWith(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Ask your CR or department president to add some — they can '
                'post Drive links, notes, past papers and lecture videos for '
                'the whole department.',
                textAlign: TextAlign.center,
                style: TypeScale.body.copyWith(
                  fontSize: 12,
                  height: 1.5,
                  color: p.textMuted,
                ),
              ),
              if (onRepresentatives != null) ...[
                const SizedBox(height: 12),
                Material(
                  color: p.inverse,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: onRepresentatives,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 42),
                      child: Center(
                        widthFactor: 1,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 8,
                          ),
                          child: Text(
                            'Find your representatives',
                            textAlign: TextAlign.center,
                            style: TypeScale.body.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: p.onInverse,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        publicContactBlock(context),
      ],
    );
  }
}

/// The ink row in the public contact block: a mint disc, then "Message"
/// and the name over how. The number itself is never drawn.
class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.name,
    required this.how,
    required this.onTap,
  });
  final String name, how;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Material(
      color: p.inverse,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: p.hero,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 14,
                    color: p.onHero,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Message $name',
                        style: TypeScale.body.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: p.onInverse,
                        ),
                      ),
                      Text(
                        how,
                        style: TypeScale.caption.copyWith(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w500,
                          color: p.onInverse.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One degree's department and its links.
typedef ResourceDegreeData = ({String code, String dept, List<Resource> links});

/// The signed-in student's degrees with their department links: the hub and
/// each degree screen share it (one cache key, [degreesKey]).
Future<List<ResourceDegreeData>> loadDegrees() async {
  final store = resourceStore;
  final campus = viewCampus();
  if (store == null || campus == null) return const [];
  return [
    for (final code in programmesOf(AppSettings.instance.discipline))
      if (departmentOfProgramme(code) case final dept?)
        (code: code, dept: dept, links: await store.department(campus, dept)),
  ];
}

/// [loadDegrees] from the saved copies, or null when any is missing.
List<ResourceDegreeData>? peekDegrees() {
  final store = resourceStore, campus = viewCampus();
  if (store == null || campus == null) return null;
  final out = <ResourceDegreeData>[];
  for (final code in programmesOf(AppSettings.instance.discipline)) {
    final dept = departmentOfProgramme(code);
    if (dept == null) continue;
    final links = store.peekDepartment(campus, dept);
    if (links == null) return null;
    out.add((code: code, dept: dept, links: links));
  }
  return out;
}

String degreesKey(String? campus) =>
    'resources|$campus|${programmesOf(AppSettings.instance.discipline).join(',')}';

/// "GOA · DUAL DEGREE" from the parts that are known: never a stray
/// separator when the campus is not (§8.11 fix 1).
String resourcesEyebrow(String? campus, {required bool dual}) => [
  if (campus != null) campusName(campus).toUpperCase(),
  if (dual) 'DUAL DEGREE',
].join(' · ');

/// Whether the signed-in student is on a dual degree.
bool isDualDegree() => programmesOf(AppSettings.instance.discipline).length > 1;
