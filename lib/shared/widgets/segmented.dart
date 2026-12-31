import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'segmented.style.g.dart';

/// Two equal buttons, radius 14, ink selected (§3.7): "One mark" / "Several
/// parts".
class SegmentedPair<T> extends StatelessWidget {
  const SegmentedPair({
    super.key,
    required this.a,
    required this.b,
    required this.value,
    required this.onChanged,
    this.height = SegmentedStyle.pairHeight,
    this.c,
  });

  final (T, String) a;
  final (T, String) b;

  /// An optional third button.
  final (T, String)? c;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    Widget seg((T, String) pair) {
      final on = pair.$1 == value;
      return Expanded(
        child: Semantics(
          selected: on,
          toggled: on,
          button: true,
          child: Material(
            color: SegmentedStyle.fill(p, on),
            borderRadius: BorderRadius.circular(SegmentedStyle.pairRadius),
            child: InkWell(
              borderRadius: BorderRadius.circular(SegmentedStyle.pairRadius),
              onTap: () => onChanged(pair.$1),
              child: Container(
                height: height,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(
                    SegmentedStyle.pairRadius,
                  ),
                  border:
                      on ? null : Border.all(color: SegmentedStyle.stroke(p)),
                ),
                child: Text(
                  pair.$2,
                  style: SegmentedStyle.label(
                    AppStyle.of(context),
                  ).copyWith(color: SegmentedStyle.pairInk(p, on)),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        seg(a),
        const SizedBox(width: SegmentedStyle.pairGap),
        seg(b),
        if (c case final c?) ...[
          const SizedBox(width: SegmentedStyle.pairGap),
          seg(c),
        ],
      ],
    );
  }
}

/// A tabbed track, 40 tall, radius 20, selected ink over `mutedTone.fill`
/// (Roster, ReviewsSearch).
class SegmentedTrack<T> extends StatelessWidget {
  const SegmentedTrack({
    super.key,
    required this.tabs,
    required this.value,
    required this.onChanged,
    this.height = SegmentedStyle.trackHeight,
  });

  final List<(T, String)> tabs;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      height: height,
      padding: const EdgeInsets.all(SegmentedStyle.trackInset),
      decoration: BoxDecoration(
        color: SegmentedStyle.trackFill(p),
        borderRadius: BorderRadius.circular(height / 2),
      ),
      child: Row(
        children: [
          for (final tab in tabs)
            Expanded(
              child: Semantics(
                selected: tab.$1 == value,
                toggled: tab.$1 == value,
                button: true,
                child: Material(
                  color: SegmentedStyle.fill(p, tab.$1 == value),
                  borderRadius: BorderRadius.circular(
                    height / 2 - SegmentedStyle.trackInset,
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(
                      height / 2 - SegmentedStyle.trackInset,
                    ),
                    onTap: () => onChanged(tab.$1),
                    child: Container(
                      alignment: Alignment.center,
                      child: Text(
                        tab.$2,
                        style: SegmentedStyle.label(
                          AppStyle.of(context),
                        ).copyWith(
                          color: SegmentedStyle.trackInk(p, tab.$1 == value),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
