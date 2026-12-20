import 'package:cgpa_calculator/core/reviews/gate_state.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';

/// Loads the review gate when a gated Reviews screen opens (no prefetch job
/// does it any more). Until a first copy exists it draws [header] and a
/// spinner, so a deep link never shows an unlocked screen the gate would
/// lock; a saved copy draws at once and the load refreshes it behind.
class GateReady extends StatefulWidget {
  const GateReady({
    super.key,
    required this.campus,
    required this.header,
    required this.builder,
    this.above = const [],
  });
  final String campus;
  final Widget header;
  final WidgetBuilder builder;

  /// Drawn between the header and the spinner (a screen's tabs).
  final List<Widget> above;

  @override
  State<GateReady> createState() => _GateReadyState();
}

class _GateReadyState extends State<GateReady> {
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    () async {
      await refreshGate(widget.campus);
      await recoverMyReviews(widget.campus);
    }().whenComplete(() {
      if (mounted) setState(() => _tried = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final waiting = !_tried && gateStore?.peekOf(widget.campus) == null;
    if (!waiting) return widget.builder(context);
    return PageFrame(
      header: widget.header,
      children: [
        ...widget.above,
        const Padding(
          padding: EdgeInsets.all(Space.xxl),
          child: Center(child: CircularProgressIndicator()),
        ),
      ],
    );
  }
}
