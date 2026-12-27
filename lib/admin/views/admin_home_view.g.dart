// GENERATED from tools/figma/design/screens/m_admin_home.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 126:4361.

import 'package:cgpa_calculator/admin/admin_home_parts.dart';
import 'package:cgpa_calculator/admin/leaderboard_name.dart';
import 'package:cgpa_calculator/admin/widgets.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_home_view_model.g.dart';

class AdminHomeView extends StatelessWidget {
  const AdminHomeView({super.key, required this.state, required this.actions});
  final AdminHomeState state;
  final AdminHomeActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminHomeData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminHomeData v) {
    return PageFrame(
      header: ManagerHomeHeader(eyebrow: 'POINTER · ADMIN', title: 'Controls'),
      children: [
        AdminScopeCard(),
        LeaderboardNameCard(),
        AdminHomeTiles(),
        Note(
          'Grant terms moved into Roles: each role carries its own term. Merge professors is inside Course tools; Compulsory reviews is inside Reviews.',
        ),
      ],
    );
  }
}
