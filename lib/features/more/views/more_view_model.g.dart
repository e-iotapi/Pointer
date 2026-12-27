// GENERATED from tools/figma/design/screens/s_more.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 126:4213.

import 'package:flutter/widgets.dart';

sealed class MoreState {
  const MoreState();
}

/// The More hub: campus line, Representatives, the module cards and the campus footer.
final class MoreData extends MoreState {
  const MoreData({
    required this.eyebrow,
    required this.campus,
    required this.showBack,
    required this.showCampus,
  });
  final String eyebrow;
  final String campus;
  final bool showBack;
  final bool showCampus;
}

class MoreActions {
  const MoreActions({
    required this.onBack,
    required this.onOpenRepresentatives,
  });
  final VoidCallback onBack;
  final VoidCallback onOpenRepresentatives;
}
