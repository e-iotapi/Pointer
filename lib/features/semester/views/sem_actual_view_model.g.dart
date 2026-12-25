// GENERATED from tools/figma/design/screens/sem_actual.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 126:3030.

import 'package:flutter/widgets.dart';

sealed class SemActualState {
  const SemActualState();
}

/// The strip that sticks over the course list: the SGPA and CGPA cards (phone only) and the semester pills. The greeting, the scrolling list, pull to clear and the drag handles stay in semester_page.dart.
final class SemActualData extends SemActualState {
  const SemActualData({
    required this.showSummary,
    required this.summary,
    required this.pills,
  });
  final bool showSummary;
  final Widget summary;
  final Widget pills;
}

class SemActualActions {
  const SemActualActions();
}
