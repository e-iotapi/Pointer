part of 'dept_resources.dart';

/// Drives a reported pulse: runs only while [active] and its page is on top
/// (a pushed page pauses it). Under reduced motion it keeps a slower, dot-only
/// pulse, 1 ↔ 0.4 over 2400 ms: the board keeps the Reported dot pulsing
/// (docs/topics/05_ui_and_routing.md).
mixin _Pulse<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T> {
  late final pulse = AnimationController(vsync: this);
  bool still = false;

  bool get active;
  Duration get period;

  /// Runs there and back rather than restarting; always under reduced motion.
  bool get bounce => still;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncPulse();
  }

  void syncPulse() {
    final s = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shown = ModalRoute.isCurrentOf(context) ?? true;
    if (s != still || pulse.duration == null) {
      still = s;
      pulse.stop();
      pulse.duration = s ? const Duration(milliseconds: 2400) : period;
    }
    if (active && shown) {
      if (!pulse.isAnimating) pulse.repeat(reverse: bounce);
    } else {
      pulse.stop();
    }
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }
}

/// A tab label that turns amber and pulses while anything is reported
/// (§16.3 fix 17). Only a ring layer and the dot animate, by transform and
/// opacity; the pill itself never rebuilds per tick (docs/topics/05_ui_and_routing.md).
class PulsingTab extends StatefulWidget {
  const PulsingTab({super.key, required this.label, required this.active});
  final String label;
  final bool active;

  @override
  State<PulsingTab> createState() => _PulsingTabState();
}

class _PulsingTabState extends State<PulsingTab>
    with SingleTickerProviderStateMixin, _Pulse {
  @override
  bool get active => widget.active;

  @override
  Duration get period => const Duration(milliseconds: 1800);

  @override
  void didUpdateWidget(PulsingTab old) {
    super.didUpdateWidget(old);
    syncPulse();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    if (!widget.active) return Text(widget.label);
    final t = p.noticeTone;
    final shape = BorderRadius.circular(99);
    final pill = DecoratedBox(
      decoration: BoxDecoration(color: t.fill, borderRadius: shape),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FadeTransition(
              opacity: Tween(begin: 1.0, end: still ? 0.4 : 0.5).animate(pulse),
              child: SizedBox.square(
                dimension: 7,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: t.text,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(widget.label, style: TextStyle(color: t.text)),
          ],
        ),
      ),
    );
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          // The ring: grows 6 px past the pill and fades, as the old
          // spreading shadow did, by transform and opacity only.
          if (!still)
            Positioned.fill(
              child: FadeTransition(
                opacity: Tween(begin: 0.35, end: 0.0).animate(pulse),
                child: LayoutBuilder(
                  builder:
                      (_, c) => AnimatedBuilder(
                        animation: pulse,
                        builder:
                            (_, ring) => Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.diagonal3Values(
                                1 + 12 * pulse.value / c.maxWidth,
                                1 + 12 * pulse.value / c.maxHeight,
                                1,
                              ),
                              child: ring,
                            ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: t.text,
                            borderRadius: shape,
                          ),
                        ),
                      ),
                ),
              ),
            ),
          pill,
        ],
      ),
    );
  }
}

/// Department Resources' tabs: equal pills that ease between states. The
/// last one is Reported; while anything is reported it is amber with a
/// pulsing dot, and amber-filled when selected.
class _Tabs extends StatefulWidget {
  const _Tabs({
    required this.tabs,
    required this.selected,
    required this.reported,
    required this.onSelected,
  });
  final List<String> tabs;
  final int selected;
  final bool reported;
  final ValueChanged<int> onSelected;

  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs>
    with SingleTickerProviderStateMixin, _Pulse {
  @override
  bool get active => widget.reported;

  @override
  Duration get period => const Duration(milliseconds: 1400);

  @override
  bool get bounce => true;

  @override
  void didUpdateWidget(_Tabs old) {
    super.didUpdateWidget(old);
    syncPulse();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final t = p.noticeTone;
    Widget pill(int i) {
      final on = i == widget.selected;
      final amber = widget.reported && i == widget.tabs.length - 1;
      final fill =
          on
              ? (amber ? t.text : p.inverse)
              : (amber ? t.fill : p.inverse.withValues(alpha: 0));
      final ink =
          on ? (amber ? t.fill : p.onInverse) : (amber ? t.text : p.text);
      final edge = on || amber ? fill : p.border;
      return Semantics(
        selected: on,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onSelected(i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            height: Sizes.pill,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: ShapeDecoration(
              color: fill,
              shape: StadiumBorder(side: BorderSide(color: edge)),
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (amber) ...[
                      // Its own layer: only the dot's opacity moves.
                      RepaintBoundary(
                        child: FadeTransition(
                          opacity: Tween(
                            begin: still ? 0.4 : 0.35,
                            end: 1.0,
                          ).animate(pulse),
                          child: Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: ink,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 220),
                      style: TypeScale.body.copyWith(
                        fontSize: 12.5,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                        color: ink,
                      ),
                      child: Text(widget.tabs[i], maxLines: 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        for (var i = 0; i < widget.tabs.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(child: pill(i)),
        ],
      ],
    );
  }
}

/// A link a CR's course rolled up into the department list: a mint wash.
class _RolledUp extends StatelessWidget {
  const _RolledUp({required this.on, required this.child});
  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      on
          ? ColoredBox(
            color: AppPalette.of(context).hero.withValues(alpha: 0.35),
            child: child,
          )
          : child;
}

/// The ink card that says how course links roll up.
class _RollupCard extends StatelessWidget {
  const _RollupCard();

  @override
  Widget build(BuildContext context) => const InkCard(
    eyebrow: 'ROLLUP',
    text:
        'A link a CR adds to a course appears here too, unless the '
        'department already has it. Matching is on the address, not the '
        'name. Unpin removes it from this list only.',
  );
}
