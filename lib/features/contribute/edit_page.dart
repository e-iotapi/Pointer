import 'package:cgpa_calculator/core/contrib/contribute_state.dart';
import 'package:cgpa_calculator/features/contribute/edit_controller.dart';
import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/features/contribute/views/contrib_edit_view.g.dart';
import 'package:cgpa_calculator/features/contribute/views/contrib_edit_view_model.g.dart';
import 'package:flutter/material.dart';

/// Board `ContributeEdit`: change the name or the link of one of my links.
/// No delete: a president removes a link.
class EditPage extends StatefulWidget {
  const EditPage({super.key, required this.id});
  final String id;

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  final _c = EditController();

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save(Resource r) async {
    if (await _c.save(r) && mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final campus = viewCampus();
    // The header is generated (`contrib_edit`).
    const header = ContribEditView(
      state: ContribEditData(),
      actions: ContribEditActions(),
    );
    final store = resourceStore;
    if (store == null || campus == null) {
      return const PageFrame(header: header, children: [Note('Sign in to edit.')]);
    }
    return Loaded<List<Resource>>(
      cacheKey: mineKey(campus),
      load: () => store.mine(campus),
      peek: () => store.peekMine(campus),
      builder: (context, all, _) {
        final r = all.where((x) => x.id == widget.id).firstOrNull;
        if (r == null || r.removed) {
          return const PageFrame(
            header: header,
            children: [Note('This link is no longer yours to edit.')],
          );
        }
        _c.fill(r);
        return PageFrame(
          header: header,
          bottom: BottomAction(
            child: PrimaryButton(
              label: _c.busy ? 'Saving…' : 'Save',
              onPressed: _c.busy ? null : () => _save(r),
            ),
          ),
          children: [
            AppTextField(
              controller: _c.title,
              label: 'Title',
              labelAbove: true,
              fill: AppPalette.of(context).surface,
              error: _c.titleError,
            ),
            const SizedBox(height: Space.sm),
            AppTextField(
              controller: _c.url,
              label: 'URL',
              hint: 'https://',
              labelAbove: true,
              fill: AppPalette.of(context).surface,
              error: _c.urlError,
            ),
            if (_c.error != null) ...[
              const SizedBox(height: Space.sm),
              Notice(warning: true, text: TextSpan(text: _c.error)),
            ],
            const Note(
              'You can edit your links but not delete them. To remove one, '
              'ask an approver.',
            ),
          ],
        );
      },
    );
  }
}
