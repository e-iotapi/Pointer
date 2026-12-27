// GENERATED from tools/figma/design/screens/m_admin_scheme_editor.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12527.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_scheme_editor_view_model.g.dart';

class AdminSchemeEditorView extends StatelessWidget {
  const AdminSchemeEditorView({
    super.key,
    required this.state,
    required this.actions,
  });
  final AdminSchemeEditorState state;
  final AdminSchemeEditorActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminSchemeEditorData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminSchemeEditorData v) {
    return PageHeader(eyebrow: v.eyebrow, title: 'Evaluation scheme');
  }
}
