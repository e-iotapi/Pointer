// One entry per file in lib/shared/widgets: the widget in each state that
// changes how it is drawn, for the gallery (test/ui/gallery_test.dart).
// A new shared widget needs an entry here (gallery_complete_test.dart).
import 'package:cgpa_calculator/shared/widgets/amber_pill.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_nav.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/category_dropdown.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/widgets/code_badge.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/count_badge.dart';
import 'package:cgpa_calculator/shared/widgets/count_pill.dart';
import 'package:cgpa_calculator/shared/widgets/dashed_outline.dart';
import 'package:cgpa_calculator/shared/widgets/grade_chip.dart';
import 'package:cgpa_calculator/shared/widgets/icon_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/icon_tile.dart';
import 'package:cgpa_calculator/shared/widgets/ink_card.dart';
import 'package:cgpa_calculator/shared/widgets/label_row.dart';
import 'package:cgpa_calculator/shared/widgets/mini_chip.dart';
import 'package:cgpa_calculator/shared/widgets/nav_row.dart';
import 'package:cgpa_calculator/shared/widgets/no_connection.dart';
import 'package:cgpa_calculator/shared/widgets/not_found_page.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/notice_popup.dart';
import 'package:cgpa_calculator/shared/widgets/offline_strip.dart';
import 'package:cgpa_calculator/shared/widgets/outlined_pill.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/pointer_mark.dart';
import 'package:cgpa_calculator/shared/widgets/retired_tag.dart';
import 'package:cgpa_calculator/shared/widgets/row_group.dart';
import 'package:cgpa_calculator/shared/widgets/scope_chip.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/segmented.dart';
import 'package:cgpa_calculator/shared/widgets/select_row.dart';
import 'package:cgpa_calculator/shared/widgets/sliver_row_group.dart';
import 'package:cgpa_calculator/shared/widgets/stars.dart';
import 'package:cgpa_calculator/shared/widgets/stat_card.dart';
import 'package:cgpa_calculator/shared/widgets/tag_badge.dart';
import 'package:cgpa_calculator/shared/widgets/text_link.dart';
import 'package:cgpa_calculator/shared/widgets/tier_tag.dart';
import 'package:flutter/material.dart';

typedef GalleryEntry =
    ({String name, List<Widget> variants, Set<String> classes});

const _long = 'A label of twenty eight ch';
void _tap() {}
Widget _box(double h, Widget child) => SizedBox(height: h, child: child);
Widget _slivers(Widget sliver) =>
    _box(140, CustomScrollView(slivers: [sliver]));

final galleryEntries = <GalleryEntry>[
  (
    name: 'amber_pill',
    classes: {'AmberPill'},
    variants: [
      const AmberPill('Report a problem', onTap: _tap),
      const AmberPill(_long, onTap: _tap),
      const AmberPill('Disabled', onTap: null),
    ],
  ),
  (
    name: 'app_card',
    classes: {'AppCard'},
    variants: [
      const AppCard(child: Text('Default card')),
      const AppCard(radius: 8, child: Text('Radius 8')),
      const AppCard(onTap: _tap, child: Text('Tappable card')),
      const AppCard(padding: EdgeInsets.zero, child: Text(_long)),
    ],
  ),
  (
    name: 'app_nav',
    classes: {'AppNav'},
    variants: [
      _box(
        90,
        Align(
          alignment: Alignment.bottomCenter,
          child: AppNav.pill(
            destinations: _dests,
            selectedIndex: 0,
            onSelected: (_) {},
          ),
        ),
      ),
      _box(
        90,
        Align(
          alignment: Alignment.bottomCenter,
          child: AppNav.pill(
            destinations: _dests,
            selectedIndex: 2,
            onSelected: (_) {},
          ),
        ),
      ),
      _box(
        300,
        Align(
          alignment: Alignment.centerLeft,
          child: AppNav.rail(
            destinations: _dests,
            selectedIndex: 1,
            onSelected: (_) {},
          ),
        ),
      ),
    ],
  ),
  (
    name: 'app_text_field',
    classes: {
      'AppTextField',
      'BoxedField',
      'PillField',
      'CompactField',
      'FieldLabel',
      'PrimaryButton',
    },
    variants: [
      AppTextField(
        controller: TextEditingController(text: '8.5'),
        label: 'SGPA',
      ),
      AppTextField(
        controller: TextEditingController(),
        label: 'Name',
        hint: 'Your name',
      ),
      AppTextField(
        controller: TextEditingController(text: 'x'),
        label: 'Credits',
        number: true,
        suffix: 'cr',
      ),
      PillField(controller: TextEditingController(text: '12')),
      CompactField(c: TextEditingController(text: '7'), hint: 'Marks'),
      BoxedField(
        controller: TextEditingController(text: '90'),
        height: 44,
        radius: 14,
        label: 'Marks',
      ),
      const FieldLabel('A field label'),
      const PrimaryButton(label: 'Save', onPressed: _tap),
      const PrimaryButton(label: 'Save', onPressed: _tap, icon: Icons.check),
      const PrimaryButton(label: 'Disabled', onPressed: null),
    ],
  ),
  (
    name: 'bottom_action',
    classes: {'BottomAction'},
    variants: [
      _box(160, const Stack(children: [BottomAction(child: Text('Continue'))])),
      _box(
        160,
        const Stack(
          children: [
            BottomAction(
              caption: 'Saved on this device',
              child: Text('Continue'),
            ),
          ],
        ),
      ),
    ],
  ),
  (
    name: 'card_row',
    classes: {'CardDivider', 'CardRow'},
    variants: [
      const AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            CardRow(title: 'Plain row'),
            CardDivider(),
            CardRow(
              title: 'With subtitle',
              subtitle: 'Muted line',
              leading: Icon(Icons.school),
              trailing: Icon(Icons.chevron_right),
              onTap: _tap,
            ),
          ],
        ),
      ),
      // Stress: a long label and subtitle (see stressVariants).
      const AppCard(
        padding: EdgeInsets.zero,
        child: CardRow(
          title: _long,
          subtitle: _long,
          titleBadge: Text('NEW'),
          titleLines: 2,
        ),
      ),
    ],
  ),
  (
    name: 'choice_pills',
    classes: {'ChoicePills'},
    variants: [
      ChoicePills<String>(
        values: const ['A', 'B', 'C'],
        selected: 'B',
        label: (v) => v,
        onSelected: (_) {},
      ),
      ChoicePills<String>(
        values: const ['A', 'B', 'C'],
        selected: null,
        label: (v) => v,
        onSelected: (_) {},
        equal: true,
      ),
      ChoicePills<String>(
        values: const ['Goa', 'Pilani'],
        selected: 'Goa',
        label: (v) => v,
        onSelected: (_) {},
        count: (v) => '3',
        small: true,
      ),
      ChoicePills<String>(
        values: const [_long, 'B'],
        selected: _long,
        label: (v) => v,
        onSelected: (_) {},
      ),
    ],
  ),
  (
    name: 'circle_icon_button',
    classes: {'CircleIconButton'},
    variants: [
      const CircleIconButton(icon: Icons.add, tooltip: 'Add', onPressed: _tap),
      const CircleIconButton(icon: Icons.add, tooltip: 'Add', onPressed: null),
      const CircleIconButton(
        icon: Icons.add,
        tooltip: 'Add',
        onPressed: _tap,
        size: 34,
      ),
    ],
  ),
  (
    name: 'code_badge',
    classes: {'CodeBadge'},
    variants: [
      for (final t in CodeTone.values) CodeBadge('A7', tone: t),
      const CodeBadge('A-long-code-28-characters-xx'),
    ],
  ),
  (
    name: 'confirm_dialog',
    classes: {'ConfirmDialog', 'AppDialog'},
    variants: [
      const ConfirmDialog(
        title: 'Delete this course?',
        body: 'This cannot be undone.',
        action: 'Delete',
      ),
      const ConfirmDialog(
        title: 'Delete this course?',
        body: 'This cannot be undone.',
        action: 'Delete',
        danger: true,
      ),
      const AppDialog(
        title: 'Rename',
        body: 'Pick a name.',
        content: Text('field here'),
        actions: [
          DialogAction('Cancel', onTap: _tap),
          DialogAction('Save', onTap: _tap, ink: true),
        ],
      ),
      const AppDialog(
        title: 'Three actions',
        actions: [
          DialogAction('One', onTap: _tap),
          DialogAction('Two', onTap: _tap, danger: true),
          DialogAction('Disabled', onTap: null),
        ],
      ),
    ],
  ),
  (
    name: 'count_badge',
    classes: {'CountBadge'},
    variants: [
      for (final t in CountTone.values) CountBadge('3', tone: t),
      const CountBadge('99+ pending approvals now'),
      const CountBadge('NEW', tone: CountTone.on, small: true),
    ],
  ),
  (
    name: 'count_pill',
    classes: {'CountPill'},
    variants: [
      CountPill(label: 'All 12', selected: true, onTap: () {}),
      CountPill(label: 'Pending 3', selected: false, onTap: () {}),
      CountPill(label: _long, selected: false, onTap: () {}),
    ],
  ),
  (
    name: 'dashed_outline',
    classes: {'DashedOutline'},
    variants: [
      const DashedOutline(
        color: Color(0xFF888888),
        radius: 12,
        child: Padding(padding: EdgeInsets.all(12), child: Text('Dashed')),
      ),
      const DashedOutline(
        color: Color(0xFF888888),
        radius: 6,
        width: 2,
        dash: 8,
        gap: 6,
        child: Padding(padding: EdgeInsets.all(12), child: Text(_long)),
      ),
    ],
  ),
  (
    name: 'grade_chip',
    classes: {'GradeChip'},
    variants: [
      for (final g in ['A', 'A-', 'B', 'B-', 'C', 'D', 'E', 'NC']) GradeChip(g),
      const GradeChip('B-', muted: true),
    ],
  ),
  (
    name: 'icon_dialog',
    classes: {'SheetButton', 'IconDialog'},
    variants: [
      const IconDialog(
        icon: Icons.info_outline,
        title: 'Heads up',
        body: 'Something to read.',
        primary: 'Got it',
      ),
      const IconDialog(
        icon: Icons.warning_amber,
        title: 'Heads up',
        body: 'Something to read.',
        primary: 'Continue',
        secondary: 'Not now',
      ),
      const SheetButton('Save', onTap: _tap),
      const SheetButton('Save', onTap: _tap, ink: true),
    ],
  ),
  (
    name: 'icon_tile',
    classes: {'IconTile'},
    variants: [
      const IconTile(Icons.school),
      const IconTile(Icons.school, amber: true),
      const IconTile(Icons.school, mint: true),
    ],
  ),
  (
    name: 'ink_card',
    classes: {'InkCard'},
    variants: [
      const InkCard(eyebrow: 'TIP', text: 'A line of text on the ink card.'),
      const InkCard(eyebrow: 'TIP', children: [Text('Child one'), Text(_long)]),
    ],
  ),
  (
    name: 'label_row',
    classes: {'LabelRow'},
    variants: [
      const LabelRow(label: Text('Label'), trailing: Text('Trailing')),
      const LabelRow(
        label: Text(_long),
        trailing: Text('A long trailing action text'),
      ),
    ],
  ),
  (
    name: 'mini_chip',
    classes: {'MiniChip'},
    variants: [
      const MiniChip('No scheme yet'),
      const MiniChip('no avg', dashed: true),
      const MiniChip(_long),
    ],
  ),
  (
    name: 'nav_row',
    classes: {'NavRow'},
    variants: [
      const AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            NavRow(icon: Icons.person, title: 'Profile', onTap: _tap),
            NavRow(
              icon: Icons.person,
              title: 'Profile',
              subtitle: 'A muted line',
              onTap: _tap,
              accent: true,
            ),
          ],
        ),
      ),
      // Stress: a long title and subtitle (see stressVariants).
      const AppCard(
        padding: EdgeInsets.zero,
        child: NavRow(
          icon: Icons.person,
          title: _long,
          subtitle: _long,
          trailing: Text('3'),
          onTap: _tap,
        ),
      ),
    ],
  ),
  (
    name: 'no_connection',
    classes: {'NoConnection'},
    variants: [NoConnection(onRetry: _tap)],
  ),
  (
    name: 'not_found_page',
    classes: {'NotFoundPage'},
    variants: [_box(300, const NotFoundPage())],
  ),
  (
    name: 'note',
    classes: {'Note'},
    variants: [
      const Note('A small muted paragraph under a group.'),
      const Note(
        'A much longer note that will wrap over more than one line on a narrow phone screen, as notes do.',
      ),
    ],
  ),
  (
    name: 'notice',
    classes: {'Notice'},
    variants: [
      const Notice(text: TextSpan(text: 'A hint to read.')),
      const Notice(
        text: TextSpan(text: 'Something went wrong.'),
        warning: true,
        icon: Icons.error_outline,
      ),
      const Notice(
        text: TextSpan(
          text:
              'A long notice that wraps over more than one line on a narrow phone screen.',
        ),
      ),
    ],
  ),
  (
    name: 'notice_popup',
    classes: {'NoticePopup'},
    variants: [
      const NoticePopup(
        title: 'Maintenance window',
        body: 'Grades sync will pause briefly tonight.',
        tag: 'alert',
        tone: TagTone.yours,
      ),
      const NoticePopup(
        title: 'Contributor request approved',
        body: 'You can now add links for your department.',
        tag: 'request',
        tone: TagTone.confirm,
        buttons: [
          NoticeButton(label: 'Add a link', route: '/more/contribute/add'),
        ],
      ),
      const NoticePopup(
        title: _long,
        body: _long,
        tag: 'update',
        tone: TagTone.updated,
        buttons: [
          NoticeButton(label: 'Open app', route: '/more/resources'),
          NoticeButton(label: 'Details', url: 'https://example.com/update'),
        ],
      ),
    ],
  ),
  (
    name: 'offline_strip',
    classes: {'OfflineStrip'},
    variants: [
      const OfflineStrip(forceOffline: true),
      OfflineStrip(forceOffline: true, pending: () => true),
    ],
  ),
  (
    name: 'outlined_pill',
    classes: {'OutlinedPill'},
    variants: [
      const OutlinedPill(label: 'Share', onPressed: _tap),
      const OutlinedPill(
        label: 'More',
        onPressed: _tap,
        trailing: Icons.expand_more,
      ),
      const OutlinedPill(label: 'Disabled', onPressed: null),
    ],
  ),
  (
    name: 'page_header',
    classes: {'PageHeader', 'PageFrame'},
    variants: [
      const PageHeader(eyebrow: 'EYEBROW', title: 'Title'),
      PageHeader(
        eyebrow: 'EYEBROW',
        title: 'A long title that goes over the line',
        onBack: () {},
        actions: const [Icon(Icons.more_horiz)],
      ),
      const PageHeader(
        eyebrow: 'EYEBROW',
        title: 'Close',
        close: true,
        back: false,
      ),
      const PageHeader(eyebrow: 'EYEBROW', title: 'No leading', leading: false),
      _box(
        260,
        const PageFrame(
          header: PageHeader(eyebrow: 'FRAME', title: 'Frame'),
          bottom: Text('Bottom'),
          children: [Text('Child')],
        ),
      ),
    ],
  ),
  (
    name: 'pill_button',
    classes: {'PillButton'},
    variants: [
      const PillButton(label: 'Add', onPressed: _tap),
      const PillButton(label: 'Selected', onPressed: _tap, selected: true),
      const PillButton(label: 'Icon', onPressed: _tap, icon: Icons.add),
      const PillButton(label: 'Disabled', onPressed: null),
      const PillButton(label: _long, onPressed: _tap, expand: true),
    ],
  ),
  (
    name: 'pointer_mark',
    classes: {'PointerMark'},
    variants: [
      const PointerMark(color: Color(0xFF1F5C4D)),
      const PointerMark(color: Color(0xFF888888), size: 64),
    ],
  ),
  (
    name: 'retired_tag',
    classes: {'RetiredTag'},
    variants: [const RetiredTag()],
  ),
  (
    name: 'row_group',
    classes: {'RowGroup'},
    variants: [
      const RowGroup(children: [Text('One'), Text('Two'), Text(_long)]),
    ],
  ),
  (
    name: 'scope_chip',
    classes: {'ScopeChip'},
    variants: [
      const ScopeChip('Goa'),
      const ScopeChip('CS', muted: true),
      const ScopeChip('Hyderabad', icon: Icons.place),
      const ScopeChip(_long),
    ],
  ),
  (
    name: 'search_box',
    classes: {'SearchBox'},
    variants: [
      SearchBox(controller: TextEditingController(), hint: 'Search courses'),
      SearchBox(
        controller: TextEditingController(text: 'calc'),
        hint: 'Search',
        trailing: const Icon(Icons.tune),
      ),
    ],
  ),
  (
    name: 'section_label',
    classes: {'SectionLabel'},
    variants: [const SectionLabel('PEOPLE'), const SectionLabel(_long)],
  ),
  (
    name: 'segmented',
    classes: {'SegmentedPair', 'SegmentedTrack'},
    variants: [
      SegmentedPair<int>(
        a: (1, 'One'),
        b: (2, 'Two'),
        value: 1,
        onChanged: (_) {},
      ),
      SegmentedPair<int>(
        a: (1, 'One'),
        b: (2, 'Two'),
        c: (3, 'Three'),
        value: 3,
        onChanged: (_) {},
      ),
      SegmentedTrack<int>(
        tabs: const [(1, 'Plan'), (2, 'Progress'), (3, 'Stats')],
        value: 2,
        onChanged: (_) {},
      ),
    ],
  ),
  (
    name: 'category_dropdown',
    classes: {'CategoryDropdown'},
    variants: [
      CategoryDropdown(value: 'CDC1', discipline: 'B3A7', onChanged: (_) {}),
      CategoryDropdown(
        value: 'OPEL',
        discipline: 'B3A7',
        onChanged: (_) {},
        bordered: false,
      ),
      CategoryDropdown(value: '', discipline: 'B3--', onChanged: (_) {}),
    ],
  ),
  (
    name: 'select_row',
    classes: {'SelectRow'},
    variants: [
      SelectRow(text: 'Goa', onTap: () {}),
      const SelectRow(text: 'Goa', onTap: null),
      SelectRow(text: 'Pick a campus', onTap: () {}, placeholder: true),
      SelectRow(text: _long, onTap: () {}),
    ],
  ),
  (
    name: 'sliver_row_group',
    classes: {'SliverRowGroup'},
    variants: [
      _slivers(
        SliverRowGroup(
          count: 3,
          row: (c, i) => SizedBox(height: 44, child: Text('Row $i')),
        ),
      ),
      _slivers(
        SliverRowGroup(
          count: 2,
          radius: 6,
          inset: 0,
          row: (c, i) => SizedBox(height: 44, child: Text('Row $i')),
        ),
      ),
    ],
  ),
  (
    name: 'stars',
    classes: {'Stars'},
    variants: [
      const Stars(value: 3),
      Stars(value: 5, size: 24, onChanged: (_) {}),
      Stars(value: 0, onChanged: (_) {}),
    ],
  ),
  (
    name: 'stat_card',
    classes: {'StatCard'},
    variants: [
      const StatCard(label: 'SGPA', value: '8.40'),
      const StatCard(
        label: 'CGPA',
        value: '8.12',
        caption: 'of 10',
        hero: true,
      ),
      StatCard(
        label: 'CREDITS',
        value: '120',
        caption: _long,
        onTap: () {},
        tapHint: 'Open',
      ),
    ],
  ),
  (
    name: 'tag_badge',
    classes: {'TagBadge'},
    variants: [
      for (final t in TagTone.values) TagBadge(t.name, tone: t),
      const TagBadge(_long),
    ],
  ),
  (
    name: 'text_link',
    classes: {'TextLink'},
    variants: [
      const TextLink('Learn more', onTap: _tap),
      const TextLink(_long, onTap: null),
    ],
  ),
  (
    name: 'tier_tag',
    classes: {'TierTag'},
    variants: [
      const TierTag('ADMIN', strong: true),
      const TierTag('PRESIDENT'),
      const TierTag('Custom role', plain: true),
      const TierTag(_long),
    ],
  ),
];

const _dests = [
  NavDestination(icon: Icons.home, label: 'Home'),
  NavDestination(icon: Icons.calculate, label: 'Marks'),
  NavDestination(icon: Icons.person, label: 'A long profile name'),
];
