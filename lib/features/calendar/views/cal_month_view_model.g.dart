// GENERATED from tools/figma/design/screens/cal_month.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 126:3609.

import 'package:flutter/widgets.dart';

sealed class CalMonthState {
  const CalMonthState();
}

/// The Next up heading over the month's list: the heading, then Show all when a day is picked or the remaining count. The header, tabs, notices, filter, month grid, rows, week and day views and every sheet stay in calendar_page.dart.
final class CalMonthData extends CalMonthState {
  const CalMonthData({
    required this.heading,
    required this.remaining,
    required this.showRemaining,
    required this.showClear,
    required this.clear,
  });
  final String heading;
  final String remaining;
  final bool showRemaining;
  final bool showClear;
  final Widget clear;
}

class CalMonthActions {
  const CalMonthActions();
}
