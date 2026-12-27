// GENERATED from tools/figma/design/screens/contrib_board.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12297.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'contrib_board_view_model.g.dart';

class ContribBoardView extends StatelessWidget {
  const ContribBoardView({
    super.key,
    required this.state,
    required this.actions,
  });
  final ContribBoardState state;
  final ContribBoardActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final ContribBoardData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, ContribBoardData v) {
    return PageHeader(eyebrow: 'CONTRIBUTE', title: 'Leaderboard');
  }
}
