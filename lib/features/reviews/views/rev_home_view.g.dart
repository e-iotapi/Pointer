// GENERATED from tools/figma/design/screens/rev_home.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12111.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'rev_home_view_model.g.dart';

class RevHomeView extends StatelessWidget {
  const RevHomeView({super.key, required this.state, required this.actions});
  final RevHomeState state;
  final RevHomeActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final RevHomeData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, RevHomeData v) {
    return PageHeader(eyebrow: v.eyebrow, title: 'Course reviews');
  }
}
