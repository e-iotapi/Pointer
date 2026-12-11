/// Pieces every maintainer screen shares, drawn from the admin boards.
library;

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/core/live/live_heads.dart' show liveMoved;
import 'package:cgpa_calculator/core/roles/claim_store.dart' show ClaimError;
import 'package:cgpa_calculator/core/roles/role_defs.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart' show myRoles;
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/dashed_outline.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:flutter/material.dart';
import 'package:cgpa_calculator/shared/short_email.dart';

import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';

export 'package:cgpa_calculator/shared/short_email.dart';

/// "PEOPLE", "OWNER ONLY": the small caps above a group.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, Space.md, 4, Space.xs),
    child: Text(
      text.toUpperCase(),
      style: TypeScale.label.copyWith(color: AppPalette.of(context).textMuted),
    ),
  );
}

/// A card of rows with hairlines between them.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0)
              Divider(height: 1, indent: 15, endIndent: 15, color: p.divider),
            c,
          ],
        ],
      ),
    );
  }
}

/// Icon, title, a muted line under it, and a chevron; the whole row taps.
class NavRow extends StatelessWidget {
  const NavRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.accent = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// The mint square, for the primary action in a group.
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return CardRow(
      leading: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: accent ? p.hero : p.surfaceSunken,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, size: 17, color: accent ? p.onHero : p.icon),
      ),
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      onTap: onTap,
    );
  }
}

/// OWNER, ADMIN, PRESIDENT, CR.
class TierTag extends StatelessWidget {
  const TierTag(
    this.text, {
    super.key,
    this.strong = false,
    this.plain = false,
  });
  final String text;

  /// The grey tag a custom role wears (board `Rl_People`).
  final bool plain;

  /// Dark ground: owners and admins, and CRs on the boards.
  final bool strong;

  /// The tag for [d]: a built-in's own tag (presidents get the light one), a
  /// custom role's name in grey.
  static TierTag of(RoleDef d) =>
      d.builtin
          ? TierTag(d.tag, strong: d.id != 'president')
          : TierTag(d.name.toUpperCase(), plain: true);

  /// The tag for [g], named by its role in [defs] when that is known.
  static TierTag ofGrant(Grant g, RoleDefs defs) {
    final d = switch (g.role) {
      GrantRole.admin => defs['admin'],
      GrantRole.dept => defs['president'],
      GrantRole.course => defs['cr'],
      GrantRole.custom => defs[g.roleId ?? ''],
      GrantRole.contributor => null,
    };
    return d != null
        ? of(d)
        : TierTag(g.role.tag, strong: g.role != GrantRole.dept);
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color:
            plain
                ? p.surfaceSunken
                : strong
                ? p.navBackground
                : p.hero,
        borderRadius: BorderRadius.circular(11),
      ),
      // On top, not a border: one size in both themes.
      foregroundDecoration:
          strong && p.isDark
              ? BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: p.divider),
              )
              : null,
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          text,
          style: TypeScale.caption.copyWith(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.3,
            color:
                plain
                    ? p.text
                    : strong
                    ? p.hero
                    : p.onHero,
          ),
        ),
      ),
    );
  }
}

/// A campus or scope pill; [muted] for the second, grey one.
class ScopeChip extends StatelessWidget {
  const ScopeChip(
    this.text, {
    super.key,
    this.muted = false,
    this.icon,
    this.height = 26,
  });
  final String text;
  final bool muted;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: muted ? p.surfaceSunken : p.hero,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: muted ? p.text : p.onHero),
            const SizedBox(width: 5),
          ],
          Text(
            text,
            style: TypeScale.caption.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: muted ? p.text : p.onHero,
            ),
          ),
        ],
      ),
    );
  }
}

/// Every maintainer screen wears its scope in the header (§13): a campus
/// pill and a department or course pill.
class ScopePills extends StatelessWidget {
  const ScopePills({super.key, required this.campus, this.scope});
  final String campus;
  final String? scope;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      ScopeChip(campusName(campus), icon: Icons.place_outlined),
      if (scope != null) ScopeChip(scope!, muted: true),
    ],
  );
}

/// A small muted paragraph under a group.
class Note extends StatelessWidget {
  const Note(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, Space.sm, 4, 0),
    child: Text(
      text,
      style: TypeScale.caption.copyWith(
        fontSize: 11,
        height: 1.45,
        color: AppPalette.of(context).textMuted,
      ),
    ),
  );
}

/// The four campuses as equal pills (the board's short "Hyd"), as the Open as
/// pickers draw them.
class CampusPills extends StatelessWidget {
  const CampusPills({super.key, required this.campus, required this.onSelected});
  final String campus;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => ChoicePills<String>(
    values: [for (final c in Campus.values) c.name],
    selected: campus,
    label: (c) => c == 'hyderabad' ? 'Hyd' : campusName(c),
    equal: true,
    onSelected: onSelected,
  );
}

/// A row of choices, one selected, flexing to the width.
class ChoicePills<T> extends StatelessWidget {
  const ChoicePills({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.equal = false,
    this.count,
    this.small = false,
  });

  /// The 32 high, 11.5 pt pills of the Your links board.
  final bool small;

  final List<T> values;
  final T? selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;

  /// Equal-width children in a `Row`, for tab rows. A hugging `Wrap`
  /// otherwise.
  final bool equal;

  /// An optional trailing count, shown after the label as " 214".
  final String Function(T)? count;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    Widget pill(T v) {
      final on = v == selected;
      final n = count?.call(v);
      final text = Text(
        n == null ? label(v) : '${label(v)} $n',
        maxLines: equal ? 1 : null,
        style: TypeScale.body.copyWith(
          fontSize: small ? 11.5 : 12.5,
          fontWeight: on ? FontWeight.w700 : FontWeight.w600,
          color: on ? p.onInverse : p.text,
        ),
      );
      return Semantics(
        selected: on,
        button: true,
        label: n == null ? label(v) : '${label(v)} $n',
        // One node: the label replaces the text inside, and so the tap moves up.
        excludeSemantics: true,
        onTap: () => onSelected(v),
        child: Material(
          color: on ? p.inverse : Colors.transparent,
          shape: StadiumBorder(
            side:
                on
                    ? BorderSide.none
                    : BorderSide(color: small ? p.outline : p.border),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => onSelected(v),
            child: Container(
              height: small ? 32 : Sizes.pill,
              constraints: const BoxConstraints(minWidth: 44),
              // Equal tabs share the width, so they keep only a little
              // padding of their own (§10.1 item 2).
              padding: EdgeInsets.symmetric(horizontal: equal ? 4 : (small ? 12 : 14)),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                // An equal tab shrinks its label rather than break a word.
                child:
                    equal
                        ? FittedBox(fit: BoxFit.scaleDown, child: text)
                        : text,
              ),
            ),
          ),
        ),
      );
    }

    if (equal) {
      return Row(
        children: [
          for (final (i, v) in values.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(child: pill(v)),
          ],
        ],
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [for (final v in values) pill(v)],
    );
  }
}

/// "12 minutes ago", "Yesterday, 18:40", "3 days ago", "27 Sep".
String ago(DateTime? at, {DateTime? now}) {
  if (at == null) return 'just now';
  final n = now ?? DateTime.now();
  final d = n.difference(at);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) {
    return '${d.inMinutes} minute${d.inMinutes == 1 ? '' : 's'} ago';
  }
  if (d.inHours < 24 && n.day == at.day) {
    return '${d.inHours} hour${d.inHours == 1 ? '' : 's'} ago';
  }
  if (d.inDays < 2) {
    return 'Yesterday, ${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}';
  }
  if (d.inDays < 14) return '${d.inDays} days ago';
  return shortDay(at);
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "27 Sep 2027", or "27 Sep" when [year] is false.
String shortDay(DateTime d, {bool year = false}) =>
    '${d.day} ${_months[d.month - 1]}${year ? ' ${d.year}' : ''}';

/// A failed load or save, said plainly. Never includes the raw exception.
String problem(Object e) {
  if (e is ClaimError) return 'Another department already manages this course.';
  final s = '$e';
  if (s.contains('permission-denied')) {
    return 'Not allowed. Your access may have ended; sign in again or ask an '
        'owner.';
  }
  if (s.contains('unavailable') || s.contains('network')) {
    return 'No connection. Nothing was changed.';
  }
  if (s.contains('failed-precondition')) {
    return 'This list needs a database update an owner has to deploy. Try '
        'again later.';
  }
  debugPrint('$e');
  return "Couldn't load this. Try again.";
}

/// What each keyed [Loaded] screen last showed, for this app session: a
/// screen opened again shows it at once and refreshes behind it (TM-16).
final _loadedCache = <String, Object?>{};
final _loadedInFlight = <String, Future<Object?>>{};

/// Loads [key] once even when a prefetch and the screen ask together.
Future<T> _loadKeyed<T>(String key, Future<T> Function() load) async =>
    await (_loadedInFlight[key] ??= load()
            .then<Object?>((v) => _loadedCache[key] = v)
            .whenComplete(() {
              _loadedInFlight.remove(key);
            }))
        as T;

/// Loads the screen keyed [key] in the background, so it opens with data.
/// A failure is dropped: the screen loads (and reports) it on open.
Future<void> prefetchLoaded<T>(String key, Future<T> Function() load) =>
    _loadKeyed(key, load).then((_) {}, onError: (Object _) {});

/// Loads [load] and shows a spinner, the error, or [builder]'s result. With
/// a [cacheKey], a screen opened before shows its last data at once while
/// [load] refreshes it, and a failed refresh keeps that data.
class Loaded<T> extends StatefulWidget {
  const Loaded({
    super.key,
    required this.load,
    this.builder,
    this.gated,
    this.cacheKey,
    this.peek,
  }) : assert(builder != null || gated != null);
  final Future<T> Function() load;
  final Widget Function(BuildContext, T, VoidCallback reload)? builder;

  /// Like [builder], told whether the data is only a saved copy (the fresh
  /// load has not completed): the screen disables every action that writes
  /// until it is false.
  final Widget Function(BuildContext, T, VoidCallback reload, bool saved)?
  gated;
  final String? cacheKey;

  /// The store's saved copy, read synchronously: drawn in the first frame
  /// until [load] completes. Null when there is none.
  final T? Function()? peek;

  @override
  State<Loaded<T>> createState() => _LoadedState<T>();
}

class _LoadedState<T> extends State<Loaded<T>> {
  /// The latest data a load completed with: preferred over the first peek.
  T? _last;

  /// The failed load already reported, so a rebuild doesn't report it again.
  Future<T>? _toldFailed;

  // A live marker moved: load again. The stores refetch only what moved, so
  // a screen whose data did not move costs no reads.
  void _onLive() {
    if (mounted) _reload();
  }

  // The person's roles changed (live): draw again with them, no new load.
  void _onRoles() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    liveMoved.addListener(_onLive);
    myRoles.addListener(_onRoles);
  }

  @override
  void dispose() {
    liveMoved.removeListener(_onLive);
    myRoles.removeListener(_onRoles);
    super.dispose();
  }

  Widget _draw(BuildContext context, T v, bool saved) =>
      widget.gated?.call(context, v, _reload, saved) ??
      widget.builder!(context, v, _reload);

  late Future<T> _f = switch (widget.cacheKey) {
    final key? => _loadKeyed(key, widget.load),
    null => widget.load(),
  };

  // A peek is only a hint (e.g. no store signed in yet): never let it throw.
  late final T? _peeked = () {
    try {
      return widget.peek?.call();
    } on Object catch (e) {
      debugPrint('[Pointer] peek failed: $e');
      return null;
    }
  }();

  bool get _cached =>
      widget.cacheKey != null && _loadedCache.containsKey(widget.cacheKey);

  /// A fresh load (after a change): never shares an earlier one in flight.
  void _reload() => setState(() {
    final key = widget.cacheKey;
    _f =
        (key == null
            ? widget.load()
            : widget.load().then((v) => _loadedCache[key] = v))
          ..ignore();
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _f,
    builder: (context, s) {
      if (s.hasData && s.connectionState == ConnectionState.done) {
        _last = s.data as T;
        return _draw(context, s.data as T, false);
      }
      if ((_cached || _peeked != null) &&
          (s.hasError || s.connectionState != ConnectionState.done)) {
        if (s.hasError) {
          debugPrint('[Pointer] refresh failed: ${s.error}');
          // A gated screen keeps its writes off until a load completes: say
          // why, and offer the retry (once per failed load).
          if (widget.gated != null && !identical(_toldFailed, _f)) {
            _toldFailed = _f;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                SnackBar(
                  content: Text(
                    "Couldn't refresh: ${problem(s.error!)} Showing the last "
                    'saved copy; changes are off until it refreshes.',
                  ),
                  action: SnackBarAction(label: 'Try again', onPressed: _reload),
                ),
              );
            });
          }
        }
        return _draw(
          context,
          _last ??
              (_cached ? _loadedCache[widget.cacheKey] as T : _peeked as T),
          true,
        );
      }
      if (s.hasError) {
        // A rebuild (and FutureBuilder's own re-subscription) only happens
        // on the next frame, so ignore() keeps a synchronously-rejected
        // reload from being flagged as an unhandled Future error first.
        return Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Notice(text: TextSpan(text: problem(s.error!)), warning: true),
              const SizedBox(height: Space.sm),
              SizedBox(
                height: Sizes.minTouch,
                child: OutlinedButton(
                  onPressed: _reload,
                  child: const Text('Try again'),
                ),
              ),
            ],
          ),
        );
      }
      if (s.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.all(Space.xxl),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return _draw(context, s.data as T, false);
    },
  );
}

/// Reports [child]'s laid-out size after every layout, without affecting
/// it.
class _MeasureSize extends SingleChildRenderObjectWidget {
  const _MeasureSize({required this.onChange, required Widget super.child});
  final ValueChanged<Size> onChange;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasureSize(onChange);
}

class _RenderMeasureSize extends RenderProxyBox {
  _RenderMeasureSize(this.onChange);
  final ValueChanged<Size> onChange;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    final newSize = child?.size ?? Size.zero;
    if (_last == newSize) return;
    _last = newSize;
    WidgetsBinding.instance.addPostFrameCallback((_) => onChange(newSize));
  }
}

/// A label beside a trailing action, that stacks under it instead of
/// squeezing when there isn't 96 px to spare (N4).
class LabelRow extends StatefulWidget {
  const LabelRow({super.key, required this.label, required this.trailing});
  final Widget label;
  final Widget trailing;

  @override
  State<LabelRow> createState() => _LabelRowState();
}

class _LabelRowState extends State<LabelRow> {
  double? _trailingWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final measured = _MeasureSize(
        onChange: (size) {
          if (mounted && _trailingWidth != size.width) {
            setState(() => _trailingWidth = size.width);
          }
        },
        child: widget.trailing,
      );
      final stack = _trailingWidth != null && c.maxWidth - _trailingWidth! < 96;
      if (stack) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            widget.label,
            const SizedBox(height: 6),
            Align(alignment: Alignment.centerRight, child: measured),
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: widget.label),
          const SizedBox(width: 8),
          measured,
        ],
      );
    },
  );
}

/// "f20230456@goa" — the part before the domain, for the Audit log.
/// A name, then its email in the short campus form (`f20190001@goa`); the
/// name keeps up to 60% of the row (N5).
class NameEmail extends StatelessWidget {
  const NameEmail(this.name, this.email, {super.key});
  final String name;
  final String email;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return LayoutBuilder(
      builder:
          (context, c) => Row(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: c.maxWidth * 0.6),
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TypeScale.body.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  shortEmail(email),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: TypeScale.caption.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: p.textMuted,
                  ),
                ),
              ),
            ],
          ),
    );
  }
}

/// The header of a manager home (Controls, Your department; §10.1 item 3):
/// eyebrow and a 27/800 title, with Back to Pointer on the right.
class ManagerHomeHeader extends StatelessWidget {
  const ManagerHomeHeader({
    super.key,
    required this.eyebrow,
    required this.title,
  });
  final String eyebrow, title;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final eyebrowText = Text(
      eyebrow,
      style: TypeScale.label.copyWith(color: p.textMuted),
    );
    final titleText = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TypeScale.title.copyWith(
        fontSize: 27,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
      ),
    );
    final back = PillButton(
      label: 'Back to Pointer',
      icon: Icons.arrow_back_rounded,
      padding: 12,
      onPressed: () {
        final nav = Navigator.of(context);
        if (nav.canPop()) {
          nav.pop();
        } else {
          GoRouter.maybeOf(context)?.go('/');
        }
      },
    );
    // Large text: the button gets a line of its own, so the eyebrow and the
    // title keep the full width.
    if (MediaQuery.textScalerOf(context).scale(10) > 12) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(alignment: Alignment.centerRight, child: back),
          const SizedBox(height: 6),
          eyebrowText,
          const SizedBox(height: 2),
          titleText,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [eyebrowText, const SizedBox(height: 2), titleText],
          ),
        ),
        const SizedBox(width: Space.sm),
        back,
      ],
    );
  }
}

/// A 44-tall select: the choice and a chevron, opening a sheet (not a
/// Material dropdown).
class SelectRow extends StatelessWidget {
  const SelectRow({
    super.key,
    required this.text,
    required this.onTap,
    this.placeholder = false,
    this.fill,
  });
  final String text;
  final VoidCallback onTap;
  final bool placeholder;

  /// Overrides the box colour (default: the page background).
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Material(
      color: fill ?? p.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.outline),
      ),
      child: InkWell(
        customBorder: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    text,
                    style: TypeScale.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: placeholder ? p.textMuted : p.text,
                    ),
                  ),
                ),
                Icon(Icons.expand_more_rounded, color: p.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An underlined text action with a 44 px target.
class TextLink extends StatelessWidget {
  const TextLink(this.text, {super.key, required this.onTap});
  final String text;

  /// Null while the action waits (the link stays, not tappable).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      child: Center(
        child: Text(
          text,
          style: TypeScale.caption.copyWith(
            fontWeight: FontWeight.w700,
            decoration: TextDecoration.underline,
            color: AppPalette.of(context).text,
          ),
        ),
      ),
    ),
  );
}

/// An outlined amber pill, 34 tall: the quiet answer to a report.
class AmberPill extends StatelessWidget {
  const AmberPill(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppPalette.of(context).noticeTone;
    return Material(
      color: Colors.transparent,
      shape: StadiumBorder(side: BorderSide(color: t.text, width: 1.2)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 15),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TypeScale.body.copyWith(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: t.text,
            ),
          ),
        ),
      ),
    );
  }
}

/// The ink card in both modes: a mint eyebrow, then a line of [text] or
/// any [children].
class InkCard extends StatelessWidget {
  const InkCard({
    super.key,
    required this.eyebrow,
    this.text,
    this.children = const [],
  });
  final String eyebrow;
  final String? text;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppCard(
      color: p.navBackground,
      // Dark mode's ink is the card colour, so outline it to keep it set apart.
      border: p.isDark ? BorderSide(color: p.hero) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            eyebrow,
            style: TypeScale.label.copyWith(color: p.hero, letterSpacing: 1.2),
          ),
          const SizedBox(height: 6),
          if (text != null)
            Text(
              text!,
              style: TypeScale.caption.copyWith(height: 1.45, color: p.navIcon),
            ),
          ...children,
        ],
      ),
    );
  }
}

/// A row's leading icon on a 34 px rounded tile; amber for an action that
/// needs care (Hand over).
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.amber = false, this.mint = false});
  final IconData icon;
  final bool amber, mint;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final t = p.noticeTone;
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color:
            amber
                ? t.fill
                : mint
                ? p.hero
                : p.surfaceSunken,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(
        icon,
        size: 17,
        color:
            amber
                ? t.text
                : mint
                ? p.onHero
                : p.icon,
      ),
    );
  }
}

/// A 20 tall chip for a fact about a row: filled, or dashed for something
/// not there yet ("No scheme yet", "no avg").
class MiniChip extends StatelessWidget {
  const MiniChip(
    this.text, {
    super.key,
    this.fill,
    this.ink,
    this.dashed = false,
  });
  final String text;
  final Color? fill, ink;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final box = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 20),
      child: Center(
        widthFactor: 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            text,
            maxLines: 1,
            style: TypeScale.caption.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: ink ?? p.textMuted,
            ),
          ),
        ),
      ),
    );
    return dashed
        ? DashedOutline(color: p.textMuted, radius: 10, child: box)
        : DecoratedBox(
          decoration: BoxDecoration(
            color: fill ?? p.surfaceSunken,
            borderRadius: BorderRadius.circular(10),
          ),
          child: box,
        );
  }
}
