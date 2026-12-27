// GENERATED from tools/figma/design/screens/contrib_home.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12241.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'contrib_home_view_model.g.dart';

class ContribHomeView extends StatelessWidget {
  const ContribHomeView({
    super.key,
    required this.state,
    required this.actions,
  });
  final ContribHomeState state;
  final ContribHomeActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final ContribHomeData v => _data(context, v),
      final ContribHomeBare v => _bare(context, v),
    };
  }

  Widget _data(BuildContext context, ContribHomeData v) {
    return PageHeader(
      eyebrow: 'CONTRIBUTE',
      title: 'Your links',
      actions: [v.actions],
    );
  }

  Widget _bare(BuildContext context, ContribHomeBare v) {
    return PageHeader(eyebrow: 'CONTRIBUTE', title: 'Your links');
  }
}
