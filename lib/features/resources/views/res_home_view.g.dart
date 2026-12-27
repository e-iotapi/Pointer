// GENERATED from tools/figma/design/screens/res_home.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12184.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'res_home_view_model.g.dart';

class ResHomeView extends StatelessWidget {
  const ResHomeView({super.key, required this.state, required this.actions});
  final ResHomeState state;
  final ResHomeActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final ResHomeData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, ResHomeData v) {
    return PageHeader(eyebrow: v.eyebrow, title: 'Resources');
  }
}
