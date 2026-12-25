import 'dart:convert';
import 'dart:io';

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/amber_pill.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/category_dropdown.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/widgets/code_badge.dart';
import 'package:cgpa_calculator/shared/widgets/count_badge.dart';
import 'package:cgpa_calculator/shared/widgets/count_pill.dart';
import 'package:cgpa_calculator/shared/widgets/grade_chip.dart';
import 'package:cgpa_calculator/shared/widgets/mini_chip.dart';
import 'package:cgpa_calculator/shared/widgets/outlined_pill.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/stat_card.dart';
import 'package:cgpa_calculator/shared/widgets/tag_badge.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/dashed_outline.dart';
import 'package:cgpa_calculator/shared/widgets/icon_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/icon_tile.dart';
import 'package:cgpa_calculator/shared/widgets/ink_card.dart';
import 'package:cgpa_calculator/shared/widgets/label_row.dart';
import 'package:cgpa_calculator/shared/widgets/nav_row.dart';
import 'package:cgpa_calculator/shared/widgets/no_connection.dart';
import 'package:cgpa_calculator/shared/widgets/not_found_page.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/offline_strip.dart';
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
import 'package:cgpa_calculator/shared/widgets/text_link.dart';
import 'package:cgpa_calculator/shared/widgets/tier_tag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// The looks in tools/figma/design/kit_styles.json against the compiled
// <Widget>Style members the kit widgets read.

typedef _Read = Object Function(AppPalette p, AppStyle s, String variant);

final _compiled = <String, Map<String, _Read>>{
  'amber_pill': {
    'height': (p, s, v) => AmberPillStyle.height,
    'padding': (p, s, v) => AmberPillStyle.padding,
    'strokeWidth': (p, s, v) => AmberPillStyle.strokeWidth,
    'ink': (p, s, v) => AmberPillStyle.ink(p),
    'label': (p, s, v) => AmberPillStyle.label(s),
  },
  'app_card': {
    'padding': (p, s, v) => AppCardStyle.padding,
    'radius': (p, s, v) => AppCardStyle.radius(s),
    'fill': (p, s, v) => AppCardStyle.fill(p),
  },
  'card_row': {
    'dividerHeight': (p, s, v) => CardRowStyle.dividerHeight,
    'dividerInset': (p, s, v) => CardRowStyle.dividerInset,
    'dividerColor': (p, s, v) => CardRowStyle.dividerColor(p),
    'minHeight': (p, s, v) => CardRowStyle.minHeight,
    'padding': (p, s, v) => CardRowStyle.padding,
    'leadingGap': (p, s, v) => CardRowStyle.leadingGap,
    'badgeGap': (p, s, v) => CardRowStyle.badgeGap,
    'trailingGap': (p, s, v) => CardRowStyle.trailingGap,
    'title': (p, s, v) => CardRowStyle.title(s),
    'subtitle': (p, s, v) => CardRowStyle.subtitle(s),
    'mutedInk': (p, s, v) => CardRowStyle.mutedInk(p),
  },
  'category_dropdown': {
    'height': (p, s, v) => CategoryDropdownStyle.height,
    'radius': (p, s, v) => CategoryDropdownStyle.radius,
    'padding': (p, s, v) => CategoryDropdownStyle.padding,
    'gap': (p, s, v) => CategoryDropdownStyle.gap,
    'iconSize': (p, s, v) => CategoryDropdownStyle.iconSize,
    'fill': (p, s, v) => CategoryDropdownStyle.fill(p),
    'stroke': (p, s, v) => CategoryDropdownStyle.stroke(p),
    'ink': (p, s, v) => CategoryDropdownStyle.ink(p),
    'iconInk': (p, s, v) => CategoryDropdownStyle.iconInk(p),
    'label': (p, s, v) => CategoryDropdownStyle.label(s),
    'sheetRadius': (p, s, v) => CategoryDropdownStyle.sheetRadius,
    'sheetMaxWidth': (p, s, v) => CategoryDropdownStyle.sheetMaxWidth,
    'sheetPadding': (p, s, v) => CategoryDropdownStyle.sheetPadding,
    'headingPadding': (p, s, v) => CategoryDropdownStyle.headingPadding,
    'heading': (p, s, v) => CategoryDropdownStyle.heading(s),
    'headingInk': (p, s, v) => CategoryDropdownStyle.headingInk(p),
    'rowHeight': (p, s, v) => CategoryDropdownStyle.rowHeight,
  },
  'choice_pills': {
    'label': (p, s, v) => ChoicePillsStyle.label(s, v == 'true'),
    'fontSize': (p, s, v) => ChoicePillsStyle.fontSize(v == 'true'),
    'fill': (p, s, v) => ChoicePillsStyle.fill(p, v == 'true'),
    'ink': (p, s, v) => ChoicePillsStyle.ink(p, v == 'true'),
    'stroke': (p, s, v) => ChoicePillsStyle.stroke(p, v == 'true'),
    'minWidth': (p, s, v) => ChoicePillsStyle.minWidth,
    'minHeight': (p, s, v) => ChoicePillsStyle.minHeight(v == 'true'),
    'padX': (p, s, v) => ChoicePillsStyle.padX(v == 'true'),
    'equalPadX': (p, s, v) => ChoicePillsStyle.equalPadX,
    'padY': (p, s, v) => ChoicePillsStyle.padY,
    'gap': (p, s, v) => ChoicePillsStyle.gap,
  },
  'circle_icon_button': {
    'size': (p, s, v) => CircleIconButtonStyle.size,
    'iconSize': (p, s, v) => CircleIconButtonStyle.iconSize,
    'fill': (p, s, v) => CircleIconButtonStyle.fill(p, v == 'true'),
    'ink': (p, s, v) => CircleIconButtonStyle.ink(p, v == 'true'),
  },
  'code_badge': {
    'width': (p, s, v) => CodeBadgeStyle.width,
    'height': (p, s, v) => CodeBadgeStyle.height,
    'radius': (p, s, v) => CodeBadgeStyle.radius,
    'emptyStrokeWidth': (p, s, v) => CodeBadgeStyle.emptyStrokeWidth,
    'emptyStroke': (p, s, v) => CodeBadgeStyle.emptyStroke(p),
    'fill': (p, s, v) => CodeBadgeStyle.fill(p, CodeTone.values.byName(v)),
    'ink': (p, s, v) => CodeBadgeStyle.ink(p, CodeTone.values.byName(v)),
    'label': (p, s, v) => CodeBadgeStyle.label(s),
  },
  'count_badge': {
    'height': (p, s, v) => CountBadgeStyle.height(v == 'true'),
    'padding': (p, s, v) => CountBadgeStyle.padding(v == 'true'),
    'radius': (p, s, v) => CountBadgeStyle.radius(v == 'true'),
    'fill': (p, s, v) => CountBadgeStyle.fill(p, CountTone.values.byName(v)),
    'ink': (p, s, v) => CountBadgeStyle.ink(p, CountTone.values.byName(v)),
    'label': (p, s, v) => CountBadgeStyle.label(s, v == 'true'),
  },
  'count_pill': {
    'height': (p, s, v) => CountPillStyle.height,
    'padding': (p, s, v) => CountPillStyle.padding,
    'fill': (p, s, v) => CountPillStyle.fill(p, v == 'true'),
    'stroke': (p, s, v) => CountPillStyle.stroke(p, v == 'true'),
    'ink': (p, s, v) => CountPillStyle.ink(p, v == 'true'),
    'label': (p, s, v) => CountPillStyle.label(s),
  },
  'grade_chip': {
    'minWidth': (p, s, v) => GradeChipStyle.minWidth,
    'minHeight': (p, s, v) => GradeChipStyle.minHeight,
    'padding': (p, s, v) => GradeChipStyle.padding,
    'radius': (p, s, v) => GradeChipStyle.radius(s),
    'label': (p, s, v) => GradeChipStyle.label(s),
  },
  'mini_chip': {
    'minHeight': (p, s, v) => MiniChipStyle.minHeight,
    'padding': (p, s, v) => MiniChipStyle.padding,
    'radius': (p, s, v) => MiniChipStyle.radius,
    'fill': (p, s, v) => MiniChipStyle.fill(p),
    'stroke': (p, s, v) => MiniChipStyle.stroke(p),
    'ink': (p, s, v) => MiniChipStyle.ink(p),
    'label': (p, s, v) => MiniChipStyle.label(s),
  },
  'outlined_pill': {
    'height': (p, s, v) => OutlinedPillStyle.height,
    'padding': (p, s, v) => OutlinedPillStyle.padding,
    'strokeWidth': (p, s, v) => OutlinedPillStyle.strokeWidth,
    'iconGap': (p, s, v) => OutlinedPillStyle.iconGap,
    'iconSize': (p, s, v) => OutlinedPillStyle.iconSize,
    'ink': (p, s, v) => OutlinedPillStyle.ink(p),
    'label': (p, s, v) => OutlinedPillStyle.label(s),
  },
  'page_header': {
    'buttonSize': (p, s, v) => PageHeaderStyle.buttonSize,
    'leadingGap': (p, s, v) => PageHeaderStyle.leadingGap,
    'actionGap': (p, s, v) => PageHeaderStyle.actionGap,
    'titleGap': (p, s, v) => PageHeaderStyle.titleGap,
    'eyebrowGap': (p, s, v) => PageHeaderStyle.eyebrowGap,
    'eyebrow': (p, s, v) => PageHeaderStyle.eyebrow(s),
    'eyebrowInk': (p, s, v) => PageHeaderStyle.eyebrowInk(p),
    'title': (p, s, v) => PageHeaderStyle.title(s, v == 'true'),
    'titleInk': (p, s, v) => PageHeaderStyle.titleInk(p),
    'bodyInset': (p, s, v) => PageHeaderStyle.bodyInset,
  },
  'pill_button': {
    'height': (p, s, v) => PillButtonStyle.height,
    'iconOnlyHeight': (p, s, v) => PillButtonStyle.iconOnlyHeight,
    'paddingX': (p, s, v) => PillButtonStyle.paddingX,
    'iconOnlySize': (p, s, v) => PillButtonStyle.iconOnlySize,
    'iconSize': (p, s, v) => PillButtonStyle.iconSize,
    'iconGap': (p, s, v) => PillButtonStyle.iconGap,
    'fill': (p, s, v) => PillButtonStyle.fill(p, v == 'true'),
    'ink': (p, s, v) => PillButtonStyle.ink(p, v == 'true'),
    'stroke': (p, s, v) => PillButtonStyle.stroke(p),
    'label': (p, s, v) => PillButtonStyle.label(s, v == 'true'),
  },
  'stat_card': {
    'padding': (p, s, v) => StatCardStyle.padding,
    'radius': (p, s, v) => StatCardStyle.radius(s),
    'labelIconSize': (p, s, v) => StatCardStyle.labelIconSize,
    'valueGap': (p, s, v) => StatCardStyle.valueGap,
    'captionGap': (p, s, v) => StatCardStyle.captionGap,
    'fill': (p, s, v) => StatCardStyle.fill(p, v == 'true'),
    'ink': (p, s, v) => StatCardStyle.ink(p, v == 'true'),
    'mutedInk': (p, s, v) => StatCardStyle.mutedInk(p, v == 'true'),
    'label': (p, s, v) => StatCardStyle.label(s),
    'value': (p, s, v) => StatCardStyle.value(s, v == 'true'),
    'caption': (p, s, v) => StatCardStyle.caption(s),
  },
  'tag_badge': {
    'height': (p, s, v) => TagBadgeStyle.height,
    'padding': (p, s, v) => TagBadgeStyle.padding,
    'radius': (p, s, v) => TagBadgeStyle.radius,
    'fill': (p, s, v) => TagBadgeStyle.fill(p, TagTone.values.byName(v)),
    'ink': (p, s, v) => TagBadgeStyle.ink(p, TagTone.values.byName(v)),
    'label': (p, s, v) => TagBadgeStyle.label(s),
  },
  'bottom_action': {
    'fade': (p, s, v) => BottomActionStyle.fade,
    'barHeight': (p, s, v) => BottomActionStyle.barHeight,
    'captionHeight': (p, s, v) => BottomActionStyle.captionHeight,
    'padding': (p, s, v) => BottomActionStyle.padding,
    'captionGap': (p, s, v) => BottomActionStyle.captionGap,
    'caption': (p, s, v) => BottomActionStyle.caption(s),
    'captionInk': (p, s, v) => BottomActionStyle.captionInk(p),
  },
  'confirm_dialog': {
    'maxWidth': (p, s, v) => ConfirmDialogStyle.maxWidth,
    'radius': (p, s, v) => ConfirmDialogStyle.radius,
    'padding': (p, s, v) => ConfirmDialogStyle.padding,
    'fill': (p, s, v) => ConfirmDialogStyle.fill(p),
    'titleText': (p, s, v) => ConfirmDialogStyle.titleText(s),
    'titleInk': (p, s, v) => ConfirmDialogStyle.titleInk(p),
    'bodyText': (p, s, v) => ConfirmDialogStyle.bodyText(s),
    'bodyInk': (p, s, v) => ConfirmDialogStyle.bodyInk(p),
    'bodyGap': (p, s, v) => ConfirmDialogStyle.bodyGap,
    'contentGap': (p, s, v) => ConfirmDialogStyle.contentGap,
    'actionsGap': (p, s, v) => ConfirmDialogStyle.actionsGap,
    'pillGap': (p, s, v) => ConfirmDialogStyle.pillGap,
    'pillMinHeight': (p, s, v) => ConfirmDialogStyle.pillMinHeight,
    'pillPadding': (p, s, v) => ConfirmDialogStyle.pillPadding,
    'pillLabel': (p, s, v) => ConfirmDialogStyle.pillLabel(s),
    'pillStroke': (p, s, v) => ConfirmDialogStyle.pillStroke(p),
  },
  'dashed_outline': {
    'width': (p, s, v) => DashedOutlineStyle.width,
    'dash': (p, s, v) => DashedOutlineStyle.dash,
    'gap': (p, s, v) => DashedOutlineStyle.gap,
  },
  'icon_dialog': {
    'fill': (p, s, v) => IconDialogStyle.fill(p),
    'radius': (p, s, v) => IconDialogStyle.radius,
    'insetPadding': (p, s, v) => IconDialogStyle.insetPadding,
    'padding': (p, s, v) => IconDialogStyle.padding,
    'gap': (p, s, v) => IconDialogStyle.gap,
    'tileSize': (p, s, v) => IconDialogStyle.tileSize,
    'tileRadius': (p, s, v) => IconDialogStyle.tileRadius,
    'iconSize': (p, s, v) => IconDialogStyle.iconSize,
    'titleText': (p, s, v) => IconDialogStyle.titleText(s),
    'bodyText': (p, s, v) => IconDialogStyle.bodyText(s),
    'buttonGap': (p, s, v) => IconDialogStyle.buttonGap,
    'buttonHeight': (p, s, v) => IconDialogStyle.buttonHeight,
    'buttonLabel': (p, s, v) => IconDialogStyle.buttonLabel(s),
  },
  'icon_tile': {
    'size': (p, s, v) => IconTileStyle.size,
    'radius': (p, s, v) => IconTileStyle.radius,
    'iconSize': (p, s, v) => IconTileStyle.iconSize,
    'fill': (p, s, v) => IconTileStyle.fill(p),
    'ink': (p, s, v) => IconTileStyle.ink(p),
    'amberFill': (p, s, v) => IconTileStyle.amberFill(p),
    'amberInk': (p, s, v) => IconTileStyle.amberInk(p),
    'mintFill': (p, s, v) => IconTileStyle.mintFill(p),
    'mintInk': (p, s, v) => IconTileStyle.mintInk(p),
  },
  'ink_card': {
    'fill': (p, s, v) => InkCardStyle.fill(p),
    'darkStroke': (p, s, v) => InkCardStyle.darkStroke(p),
    'eyebrow': (p, s, v) => InkCardStyle.eyebrow(s),
    'eyebrowInk': (p, s, v) => InkCardStyle.eyebrowInk(p),
    'eyebrowGap': (p, s, v) => InkCardStyle.eyebrowGap,
    'text': (p, s, v) => InkCardStyle.text(s),
    'textInk': (p, s, v) => InkCardStyle.textInk(p),
  },
  'label_row': {
    'minSpare': (p, s, v) => LabelRowStyle.minSpare,
    'stackGap': (p, s, v) => LabelRowStyle.stackGap,
    'gap': (p, s, v) => LabelRowStyle.gap,
  },
  'nav_row': {
    'tileSize': (p, s, v) => NavRowStyle.tileSize,
    'tileRadius': (p, s, v) => NavRowStyle.tileRadius,
    'iconSize': (p, s, v) => NavRowStyle.iconSize,
    'fill': (p, s, v) => NavRowStyle.fill(p, v == 'true'),
    'ink': (p, s, v) => NavRowStyle.ink(p, v == 'true'),
  },
  'no_connection': {
    'padding': (p, s, v) => NoConnectionStyle.padding,
    'iconGap': (p, s, v) => NoConnectionStyle.iconGap,
    'titleGap': (p, s, v) => NoConnectionStyle.titleGap,
    'buttonGap': (p, s, v) => NoConnectionStyle.buttonGap,
    'title': (p, s, v) => NoConnectionStyle.title(s),
    'titleInk': (p, s, v) => NoConnectionStyle.titleInk(p),
    'body': (p, s, v) => NoConnectionStyle.body(s),
    'bodyInk': (p, s, v) => NoConnectionStyle.bodyInk(p),
  },
  'not_found_page': {
    'padding': (p, s, v) => NotFoundPageStyle.padding,
    'buttonGap': (p, s, v) => NotFoundPageStyle.buttonGap,
    'body': (p, s, v) => NotFoundPageStyle.body(s),
    'ink': (p, s, v) => NotFoundPageStyle.ink(p),
  },
  'note': {
    'padding': (p, s, v) => NoteStyle.padding,
    'text': (p, s, v) => NoteStyle.text(s),
    'ink': (p, s, v) => NoteStyle.ink(p),
  },
  'notice': {
    'padding': (p, s, v) => NoticeStyle.padding,
    'radius': (p, s, v) => NoticeStyle.radius,
    'iconSize': (p, s, v) => NoticeStyle.iconSize,
    'gap': (p, s, v) => NoticeStyle.gap,
    'text': (p, s, v) => NoticeStyle.text(s),
  },
  'offline_strip': {
    'padding': (p, s, v) => OfflineStripStyle.padding,
    'radius': (p, s, v) => OfflineStripStyle.radius,
    'fill': (p, s, v) => OfflineStripStyle.fill(p),
    'stroke': (p, s, v) => OfflineStripStyle.stroke(p),
    'iconTileSize': (p, s, v) => OfflineStripStyle.iconTileSize,
    'iconSize': (p, s, v) => OfflineStripStyle.iconSize,
    'gap': (p, s, v) => OfflineStripStyle.gap,
    'title': (p, s, v) => OfflineStripStyle.title(s),
    'titleInk': (p, s, v) => OfflineStripStyle.titleInk(p),
    'subtitle': (p, s, v) => OfflineStripStyle.subtitle(s),
    'subtitleInk': (p, s, v) => OfflineStripStyle.subtitleInk(p),
  },
  'pointer_mark': {'size': (p, s, v) => PointerMarkStyle.size},
  'retired_tag': {
    'padding': (p, s, v) => RetiredTagStyle.padding,
    'radius': (p, s, v) => RetiredTagStyle.radius(s),
    'fill': (p, s, v) => RetiredTagStyle.fill(p),
    'stroke': (p, s, v) => RetiredTagStyle.stroke(p),
    'label': (p, s, v) => RetiredTagStyle.label(s),
    'ink': (p, s, v) => RetiredTagStyle.ink(p),
  },
  'row_group': {
    'dividerHeight': (p, s, v) => RowGroupStyle.dividerHeight,
    'dividerInset': (p, s, v) => RowGroupStyle.dividerInset,
    'dividerColor': (p, s, v) => RowGroupStyle.dividerColor(p),
  },
  'scope_chip': {
    'height': (p, s, v) => ScopeChipStyle.height,
    'padding': (p, s, v) => ScopeChipStyle.padding,
    'radius': (p, s, v) => ScopeChipStyle.radius,
    'iconSize': (p, s, v) => ScopeChipStyle.iconSize,
    'iconGap': (p, s, v) => ScopeChipStyle.iconGap,
    'fill': (p, s, v) => ScopeChipStyle.fill(p, v == 'true'),
    'ink': (p, s, v) => ScopeChipStyle.ink(p, v == 'true'),
    'label': (p, s, v) => ScopeChipStyle.label(s),
  },
  'search_box': {
    'height': (p, s, v) => SearchBoxStyle.height,
    'padding': (p, s, v) => SearchBoxStyle.padding,
    'radius': (p, s, v) => SearchBoxStyle.radius,
    'fill': (p, s, v) => SearchBoxStyle.fill(p),
    'iconSize': (p, s, v) => SearchBoxStyle.iconSize,
    'gap': (p, s, v) => SearchBoxStyle.gap,
    'input': (p, s, v) => SearchBoxStyle.input(s),
    'ink': (p, s, v) => SearchBoxStyle.ink(p),
    'hint': (p, s, v) => SearchBoxStyle.hint(s),
    'hintInk': (p, s, v) => SearchBoxStyle.hintInk(p),
  },
  'section_label': {
    'padding': (p, s, v) => SectionLabelStyle.padding,
    'label': (p, s, v) => SectionLabelStyle.label(s),
    'ink': (p, s, v) => SectionLabelStyle.ink(p),
  },
  'segmented': {
    'pairHeight': (p, s, v) => SegmentedStyle.pairHeight,
    'pairRadius': (p, s, v) => SegmentedStyle.pairRadius,
    'pairGap': (p, s, v) => SegmentedStyle.pairGap,
    'stroke': (p, s, v) => SegmentedStyle.stroke(p),
    'label': (p, s, v) => SegmentedStyle.label(s),
    'fill': (p, s, v) => SegmentedStyle.fill(p, v == 'true'),
    'pairInk': (p, s, v) => SegmentedStyle.pairInk(p, v == 'true'),
    'trackHeight': (p, s, v) => SegmentedStyle.trackHeight,
    'trackInset': (p, s, v) => SegmentedStyle.trackInset,
    'trackFill': (p, s, v) => SegmentedStyle.trackFill(p),
    'trackInk': (p, s, v) => SegmentedStyle.trackInk(p, v == 'true'),
  },
  'select_row': {
    'radius': (p, s, v) => SelectRowStyle.radius,
    'minHeight': (p, s, v) => SelectRowStyle.minHeight,
    'padding': (p, s, v) => SelectRowStyle.padding,
    'fill': (p, s, v) => SelectRowStyle.fill(p),
    'stroke': (p, s, v) => SelectRowStyle.stroke(p),
    'label': (p, s, v) => SelectRowStyle.label(s),
    'ink': (p, s, v) => SelectRowStyle.ink(p, v == 'true'),
    'chevronInk': (p, s, v) => SelectRowStyle.chevronInk(p),
  },
  'sliver_row_group': {
    'inset': (p, s, v) => SliverRowGroupStyle.inset,
    'radius': (p, s, v) => SliverRowGroupStyle.radius(s),
    'fill': (p, s, v) => SliverRowGroupStyle.fill(p),
    'dividerHeight': (p, s, v) => SliverRowGroupStyle.dividerHeight,
    'dividerColor': (p, s, v) => SliverRowGroupStyle.dividerColor(p),
  },
  'stars': {
    'size': (p, s, v) => StarsStyle.size,
    'tapPadding': (p, s, v) => StarsStyle.tapPadding,
    'ink': (p, s, v) => StarsStyle.ink(p, v == 'true'),
  },
  'text_link': {
    'minSize': (p, s, v) => TextLinkStyle.minSize,
    'label': (p, s, v) => TextLinkStyle.label(s),
    'ink': (p, s, v) => TextLinkStyle.ink(p),
  },
  'tier_tag': {
    'height': (p, s, v) => TierTagStyle.height,
    'padding': (p, s, v) => TierTagStyle.padding,
    'radius': (p, s, v) => TierTagStyle.radius,
    'fill': (p, s, v) => TierTagStyle.fill(p),
    'ink': (p, s, v) => TierTagStyle.ink(p),
    'strongFill': (p, s, v) => TierTagStyle.strongFill(p),
    'strongInk': (p, s, v) => TierTagStyle.strongInk(p),
    'plainFill': (p, s, v) => TierTagStyle.plainFill(p),
    'plainInk': (p, s, v) => TierTagStyle.plainInk(p),
    'darkStroke': (p, s, v) => TierTagStyle.darkStroke(p),
    'label': (p, s, v) => TierTagStyle.label(s),
  },
};

/// The values of each axis a look varies by.
final _axes = <String, List<String>>{
  'bool': ['true', 'false'],
  'CodeTone': [for (final v in CodeTone.values) v.name],
  'CountTone': [for (final v in CountTone.values) v.name],
  'TagTone': [for (final v in TagTone.values) v.name],
};

const _loud = AppStyle(
  id: 'loud',
  label: 'Loud',
  shape: StyleShape(
    check: 101,
    chip: 102,
    badge: 103,
    row: 104,
    card: 105,
    hero: 106,
    nav: 107,
  ),
  text: StyleType(
    family: 'Loud',
    display: TextStyle(fontFamily: 'Loud', fontSize: 31),
    title: TextStyle(fontFamily: 'Loud', fontSize: 32),
    sheetTitle: TextStyle(fontFamily: 'Loud', fontSize: 33),
    editorial: TextStyle(fontFamily: 'Loud', fontSize: 34),
    section: TextStyle(fontFamily: 'Loud', fontSize: 35),
    body: TextStyle(fontFamily: 'Loud', fontSize: 36),
    button: TextStyle(fontFamily: 'Loud', fontSize: 37),
    gradeChip: TextStyle(fontFamily: 'Loud', fontSize: 38),
    label: TextStyle(fontFamily: 'Loud', fontSize: 39),
    caption: TextStyle(fontFamily: 'Loud', fontSize: 40),
  ),
);

double _number(Object v) => switch (v) {
  num n => n.toDouble(),
  'Space.xs' => Space.xs,
  'Space.sm' => Space.sm,
  'Space.md' => Space.md,
  'Space.lg' => Space.lg,
  'Space.xxl' => Space.xxl,
  'Space.gutter' => Space.gutter,
  'Sizes.minTouch' => Sizes.minTouch,
  'Sizes.iconButton' => Sizes.iconButton,
  'Sizes.pill' => Sizes.pill,
  'Sizes.pillSmall' => Sizes.pillSmall,
  'Sizes.gradeChipHeight' => Sizes.gradeChipHeight,
  'Sizes.gradeChipMinWidth' => Sizes.gradeChipMinWidth,
  _ => throw ArgumentError('add $v here'),
};

double _radius(Object v, StyleShape s) => switch (v) {
  num n => n.toDouble(),
  'check' => s.check,
  'chip' => s.chip,
  'row' => s.row,
  'card' => s.card,
  _ => throw ArgumentError('add $v here'),
};

Color _color(Object v, AppPalette p) => switch (v) {
  {'mix': [Object a, Object b, num t]} =>
    Color.lerp(_color(a, p), _color(b, p), t.toDouble())!,
  {'light': Object light, 'dark': Object dark} => _color(
    p.isDark ? dark : light,
    p,
  ),
  'transparent' => Colors.transparent,
  String hex when hex.startsWith('#') => Color(
    int.parse(hex.substring(1), radix: 16),
  ),
  'surface' => p.surface,
  'surfaceSunken' => p.surfaceSunken,
  'background' => p.background,
  'text' => p.text,
  'textMuted' => p.textMuted,
  'divider' => p.divider,
  'border' => p.border,
  'outline' => p.outline,
  'accent' => p.accent,
  'icon' => p.icon,
  'inverse' => p.inverse,
  'onInverse' => p.onInverse,
  'hero' => p.hero,
  'onHero' => p.onHero,
  'onHeroMuted' => p.onHeroMuted,
  'navBackground' => p.navBackground,
  'navIcon' => p.navIcon,
  'noticeTone.fill' => p.noticeTone.fill,
  'noticeTone.text' => p.noticeTone.text,
  'mutedTone.fill' => p.mutedTone.fill,
  'mutedTone.text' => p.mutedTone.text,
  _ => throw ArgumentError('add $v here'),
};

TextStyle _text(Map<String, dynamic> v, StyleType t) {
  final base = switch (v['style']) {
    'display' => t.display,
    'body' => t.body,
    'button' => t.button,
    'section' => t.section,
    'title' => t.title,
    'gradeChip' => t.gradeChip,
    'label' => t.label,
    'caption' => t.caption,
    final other => throw ArgumentError('add $other here'),
  };
  final weight = v['fontWeight'] as int?;
  return base.copyWith(
    fontSize: (v['fontSize'] as num?)?.toDouble(),
    fontWeight: weight == null ? null : FontWeight.values[weight ~/ 100 - 1],
    letterSpacing: (v['letterSpacing'] as num?)?.toDouble(),
  );
}

EdgeInsets _insets(Map<String, dynamic> v) {
  double side(String k, String axis) =>
      _number((v[k] ?? v[axis] ?? 0) as Object);
  return EdgeInsets.fromLTRB(
    side('left', 'horizontal'),
    side('top', 'vertical'),
    side('right', 'horizontal'),
    side('bottom', 'vertical'),
  );
}

Object _want(String type, dynamic v, AppPalette p, AppStyle s) =>
    switch (type) {
      'number' => _number(v as Object),
      'radius' => _radius(v as Object, s.shape),
      'color' => _color(v as Object, p),
      'text' => _text(v as Map<String, dynamic>, s.text),
      'insets' => _insets(v as Map<String, dynamic>),
      _ => throw ArgumentError('add $type here'),
    };

void main() {
  final json = jsonDecode(
    File('tools/figma/design/kit_styles.json').readAsStringSync(),
  );
  final spec = json['widgets'] as Map<String, dynamic>;

  group('kit look specs', () {
    test('the generated files are current', () {
      final r = Process.runSync('node', [
        'tools/figma/codegen_kit_styles.mjs',
        '--check',
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    });

    test('every widget in the spec is compared below', () {
      expect(_compiled.keys.toSet(), spec.keys.toSet());
    });

    for (final MapEntry(key: name, value: look) in spec.entries) {
      test('$name: compiled look equals the spec, and the widget reads it', () {
        final tokens = look['tokens'] as Map<String, dynamic>;
        final variants = look['variants'] as Map<String, dynamic>?;
        final read = _compiled[name]!;
        expect(read.keys.toSet(), tokens.keys.toSet());
        final source = File('lib/shared/widgets/$name.dart').readAsStringSync();
        tokens.forEach((token, t) {
          expect(
            source,
            matches(RegExp('Style\\s*\\.$token\\b')),
            reason: '$name.dart does not read $token',
          );
          final by = t['by'] as String?;
          final values =
              by == null
                  ? <String, dynamic>{'': t['value']}
                  : t['values'] as Map<String, dynamic>;
          if (by != null) {
            expect(values.keys.toSet(), _axes[variants![by]]!.toSet());
          }
          for (final p in [AppPalette.light, AppPalette.dark]) {
            for (final s in [AppStyle.standard, _loud]) {
              values.forEach((v, raw) {
                expect(
                  read[token]!(p, s, v),
                  _want(t['type'] as String, raw, p, s),
                  reason: '$name.$token $v, ${p.name}, ${s.id}',
                );
              });
            }
          }
        });
      });
    }
  });
}
