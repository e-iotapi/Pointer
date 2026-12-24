import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

part 'label_row.style.g.dart';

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
      final stack =
          _trailingWidth != null &&
          c.maxWidth - _trailingWidth! < LabelRowStyle.minSpare;
      if (stack) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            widget.label,
            const SizedBox(height: LabelRowStyle.stackGap),
            Align(alignment: Alignment.centerRight, child: measured),
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: widget.label),
          const SizedBox(width: LabelRowStyle.gap),
          measured,
        ],
      );
    },
  );
}
