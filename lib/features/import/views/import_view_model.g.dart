// GENERATED from tools/figma/design/screens/s_import.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12028.

import 'package:flutter/widgets.dart';

sealed class ImportState {
  const ImportState();
}

/// The Bring your grades in header with Back. The steps, paste box, preview and import button stay in erp_import_page.dart.
final class ImportData extends ImportState {
  const ImportData({required this.eyebrow});
  final String eyebrow;
}

class ImportActions {
  const ImportActions({required this.onBack});
  final VoidCallback onBack;
}
