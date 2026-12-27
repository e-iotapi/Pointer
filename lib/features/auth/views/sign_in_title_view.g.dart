// GENERATED from tools/figma/design/screens/s_sign_in_title.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12006.

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:flutter/material.dart';
import 'sign_in_title_view_model.g.dart';

class SignInTitleView extends StatelessWidget {
  const SignInTitleView({
    super.key,
    required this.state,
    required this.actions,
  });
  final SignInTitleState state;
  final SignInTitleActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final SignInTitleData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, SignInTitleData v) {
    final p = AppPalette.of(context);
    final style = AppStyle.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Pointer',
            style: style.text.display.copyWith(color: p.text),
          ),
        ),
      ],
    );
  }
}
