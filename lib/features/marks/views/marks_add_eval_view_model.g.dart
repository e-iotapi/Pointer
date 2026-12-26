// GENERATED from tools/figma/design/screens/marks_add_eval.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12078.

import 'package:flutter/widgets.dart';

sealed class MarksAddEvalState {
  const MarksAddEvalState();
}

/// The new or edit component header with Close and, when editing, Delete. The fields, parts and Save stay in add_evaluative_page.dart.
final class MarksAddEvalData extends MarksAddEvalState {
  const MarksAddEvalData({
    required this.eyebrow,
    required this.title,
    required this.canDelete,
  });
  final String eyebrow;
  final String title;
  final bool canDelete;
}

class MarksAddEvalActions {
  const MarksAddEvalActions({required this.onClose, required this.onDelete});
  final VoidCallback onClose;
  final VoidCallback onDelete;
}
