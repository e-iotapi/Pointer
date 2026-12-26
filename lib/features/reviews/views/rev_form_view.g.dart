// GENERATED from tools/figma/design/screens/rev_form.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12167.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'rev_form_view_model.g.dart';

class RevFormView extends StatelessWidget {
  const RevFormView({super.key, required this.state, required this.actions});
  final RevFormState state;
  final RevFormActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final RevFormData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, RevFormData v) {
    return PageHeader(eyebrow: v.eyebrow, title: v.title);
  }
}
