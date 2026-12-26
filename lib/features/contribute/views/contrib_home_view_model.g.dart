// GENERATED from tools/figma/design/screens/contrib_home.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12241.

import 'package:flutter/widgets.dart';

sealed class ContribHomeState {
  const ContribHomeState();
}

/// The Your links header with the Add a link button, a Widget field built in contribute_page.dart. Lists, notes and dialogs stay in contribute_page.dart.
final class ContribHomeData extends ContribHomeState {
  const ContribHomeData({required this.actions});
  final Widget actions;
}

/// The Your links header without Add, before sign-in or before the first application.
final class ContribHomeBare extends ContribHomeState {
  const ContribHomeBare();
}

class ContribHomeActions {
  const ContribHomeActions();
}
