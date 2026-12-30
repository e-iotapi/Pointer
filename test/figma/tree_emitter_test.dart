@Tags(['figma_export'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/features/resources/bookmarks_page.dart';
import 'package:cgpa_calculator/features/semester/widgets/semester_pills.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_nav.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/shared/widgets/segmented.dart';
import 'package:cgpa_calculator/shared/widgets/stars.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/widgets/ink_card.dart';
import 'package:cgpa_calculator/shared/widgets/nav_row.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/row_group.dart';
import 'package:cgpa_calculator/shared/widgets/sliver_row_group.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tools/figma/tree_emitter.dart';
import '../helpers/fake_data.dart' show framesFor;
import '../helpers/figma_frames.dart';

Future<Map<String, Object?>> _tree(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(800, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(theme: AppPalette.light.materialTheme, home: Scaffold(body: w)),
  );
  return figmaTree(t);
}

Iterable<Map<String, Object?>> _all(Map<String, Object?> n) sync* {
  yield n;
  for (final c in (n['c'] as List?) ?? const []) {
    yield* _all(c as Map<String, Object?>);
  }
}

Map<String, Object?> _text(Map<String, Object?> tree, String s) =>
    _all(tree).firstWhere((n) => (n['text'] as Map?)?['s'] == s);

List<Object?>? _slot(Map<String, Object?> tree, String s) =>
    _text(tree, s)['slot'] as List<Object?>?;

Map<String, Object?> _slotRoot(
  Map<String, Object?> tree,
  String of,
  String f,
) => _all(tree).firstWhere(
  (n) => ((n['slot'] as List?) ?? const []).any(
    (s) => (s as Map)['of'] == of && s['f'] == f,
  ),
);

List<Object?> _s(String of, String f) => [
  {'of': of, 'f': f},
];

Widget _helper() => const Row(children: [Text('h1'), Text('h2')]);

class _Dots extends CustomPainter {
  _Dots(this.c);
  final Color c;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width / 2, size.height), Paint()..color = c);
  }

  @override
  bool shouldRepaint(_Dots o) => false;
}

void main() {
  testWidgets('hairline_and_gradient_direction', (t) async {
    final tree = await _tree(
      t,
      Column(
        children: [
          const Divider(height: 1, indent: 13, endIndent: 13, color: Color(0xFFCC0000)),
          Container(
            height: 40,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00FFFFFF), Color(0xFFFFFFFF)],
              ),
            ),
          ),
        ],
      ),
    );
    final h = _all(tree).firstWhere((n) => n['fill'] == '#CC0000FF');
    expect(h['h'], 1);
    final g = _all(tree).firstWhere((n) => n['gradient'] != null)['gradient'] as Map;
    expect(g['begin'], [0, -1]);
    expect(g['end'], [0, 1]);
  });

  testWidgets('text_field_frame_gets_fill_border_and_padding', (t) async {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFAA0000), width: 2),
    );
    final tree = await _tree(
      t,
      TextField(
        decoration: InputDecoration(
          hintText: 'hint here',
          filled: true,
          fillColor: const Color(0xFF123456),
          enabledBorder: border,
          border: border,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
    );
    final f = _all(tree).firstWhere((n) => n['fill'] == '#123456FF');
    expect(f['radius'], [12, 12, 12, 12]);
    expect(f['stroke'], {'c': '#AA0000FF', 'w': 2});
    expect((f['layout'] as Map)['pad'], [10, 14, 10, 14]);
    expect(_all(f).any((n) => (n['text'] as Map?)?['s'] == 'hint here'), isTrue);
  });

  testWidgets('hug_marks_axes_the_box_chose_itself', (t) async {
    final tree = await _tree(
      t,
      Align(
        alignment: Alignment.topLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              color: const Color(0xFF112233),
              child: const SizedBox(width: 40, height: 20),
            ),
            Container(
              color: const Color(0xFF445566),
              child: const SizedBox(width: 60, height: 20),
            ),
            const SizedBox(
              width: 100,
              height: 50,
              child: ColoredBox(color: Color(0xFF778899)),
            ),
          ],
        ),
      ),
    );
    final a = _all(tree).firstWhere((n) => n['fill'] == '#112233FF');
    expect(a['hug'], 'wh');
    final fixed = _all(tree).firstWhere((n) => n['fill'] == '#778899FF');
    expect(fixed.containsKey('hug'), isFalse);
  });

  testWidgets('hug_is_honest_about_tight_and_minimum_sizes', (t) async {
    Future<Map<String, Object?>> boxed(Widget w) => _tree(
      t,
      Align(alignment: Alignment.topLeft, child: w),
    );
    Map<String, Object?> byFill(Map<String, Object?> tr, String f) =>
        _all(tr).firstWhere((n) => n['fill'] == f);
    // A tight box inside a marked node: no hug on either axis.
    var tree = await boxed(
      CircleIconButton(icon: Icons.add, tooltip: 'x', onPressed: () {}),
    );
    final b = _all(tree).firstWhere((n) => n['comp'] == 'CircleIconButton');
    expect(b['w_'], 46);
    expect(b.containsKey('hug'), isFalse);
    // Container(height) with content: height tight, width free.
    tree = await boxed(
      Container(
        height: 66,
        color: const Color(0xFF112233),
        child: const SizedBox(width: 30),
      ),
    );
    var n = byFill(tree, '#112233FF');
    expect(n['hug'], 'w');
    expect(n['h'], 66);
    // Minimum with short text: hug stays, min recorded.
    tree = await boxed(
      Container(
        constraints: const BoxConstraints(minHeight: 36),
        color: const Color(0xFF112233),
        child: const Text('short'),
      ),
    );
    n = byFill(tree, '#112233FF');
    expect(n['h'], 36);
    expect(n['hug'], 'wh');
    expect(n['min'], [0, 36]);
    // Minimum with tall text: grown, same marks.
    tree = await boxed(
      Container(
        constraints: const BoxConstraints(minHeight: 36),
        color: const Color(0xFF112233),
        child: const SizedBox(width: 20, height: 80),
      ),
    );
    n = byFill(tree, '#112233FF');
    expect(n['h'], 80);
    expect(n['hug'], 'wh');
    expect(n['min'], [0, 36]);
    // A plain column and a minimal row hug; no minimum.
    tree = await boxed(
      DecoratedBox(
        decoration: const BoxDecoration(color: Color(0xFF112233)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: const [SizedBox(width: 20, height: 10), SizedBox(width: 30, height: 10)],
        ),
      ),
    );
    n = byFill(tree, '#112233FF');
    expect(n['hug'], 'wh');
    expect(n.containsKey('min'), isFalse);
    tree = await boxed(
      DecoratedBox(
        decoration: const BoxDecoration(color: Color(0xFF445566)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: const [SizedBox(width: 20, height: 10), SizedBox(width: 30, height: 10)],
        ),
      ),
    );
    n = byFill(tree, '#445566FF');
    expect(n['hug'], 'wh');
  });

  testWidgets('pill_nav_is_not_sized_by_its_content', (t) async {
    final tree = await _tree(
      t,
      Align(
        alignment: Alignment.topLeft,
        child: AppNav.pill(
          destinations: const [
            NavDestination(icon: Icons.home, label: 'Home'),
            NavDestination(icon: Icons.person, label: 'Me'),
            NavDestination(icon: Icons.add, label: 'Add'),
          ],
          selectedIndex: 0,
          onSelected: (_) {},
        ),
      ),
    );
    final n = _all(tree).firstWhere((n) => n['comp'] == 'AppNav');
    expect([n['w_'], n['h']], [420, 66]);
    expect(n.containsKey('hug'), isFalse);
  });

  testWidgets('a component cut by the screen edge keeps all its insides', (t) async {
    // The screen is 1600 high; the row starts 20 px above the edge, its subtitle lies below it.
    final tree = await _tree(
      t,
      Stack(children: [
        Positioned(
          top: 1580,
          left: 0,
          right: 0,
          child: CardRow(title: 'Top', subtitle: 'Below the edge'),
        ),
        const Positioned(top: 1700, left: 0, child: Text('far away')),
      ]),
    );
    expect(_text(tree, 'Top'), isNotNull);
    expect(_text(tree, 'Below the edge'), isNotNull);
    expect(_all(tree).where((n) => (n['text'] as Map?)?['s'] == 'far away'), isEmpty);
  });

  testWidgets('flex_always_has_a_direction_and_the_true_gaps', (t) async {
    Widget box(double w, [Color c = const Color(0xFF112233)]) =>
        SizedBox(width: w, height: 10, child: ColoredBox(color: c));
    Future<Map<String, Object?>> frame(Widget w) async {
      final tree = await _tree(
        t,
        Align(
          alignment: Alignment.topLeft,
          child: DecoratedBox(
            decoration: const BoxDecoration(color: Color(0xFFAABBCC)),
            child: w,
          ),
        ),
      );
      return _all(tree).firstWhere((n) => n['fill'] == '#AABBCCFF');
    }

    // Equal gaps: gap. Different gaps: gaps, no gap, still a direction.
    var f = await frame(
      Row(mainAxisSize: MainAxisSize.min, children: [box(10), const SizedBox(width: 8), box(10), const SizedBox(width: 8), box(10)]),
    );
    expect((f['layout'] as Map)['gap'], 8);
    f = await frame(
      Row(mainAxisSize: MainAxisSize.min, children: [box(10), const SizedBox(width: 8), box(10), const SizedBox(width: 20), box(10)]),
    );
    var l = f['layout'] as Map;
    expect(l['dir'], 'row');
    expect(l['gaps'], [8, 20]);
    expect(l.containsKey('gap'), isFalse);
    // Space distribution grows with the width: no gaps at all.
    f = await frame(
      SizedBox(
        width: 300,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [box(10), box(20), box(30)],
        ),
      ),
    );
    l = f['layout'] as Map;
    expect(l['dir'], 'col');
    expect(l['main'], 'spaceBetween');
    expect(l.containsKey('gaps') || l.containsKey('gap'), isFalse);
    // A Stack is no flex.
    f = await frame(
      SizedBox(
        width: 40,
        height: 40,
        child: Stack(children: [box(40), box(20, const Color(0xFF445566))]),
      ),
    );
    expect(f['layout'] == null || !(f['layout'] as Map).containsKey('dir'), isTrue);
  });

  testWidgets('text_records_lines_truncation_and_spans', (t) async {
    final tree = await _tree(
      t,
      const Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 120,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('one', style: TextStyle(fontSize: 14)),
              Text(
                'Modelling for Derivative Markets today',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14),
              ),
              Text(
                'wrapping words wrapping words wrapping words',
                style: TextStyle(fontSize: 14),
              ),
              Text.rich(
                TextSpan(
                  style: TextStyle(fontSize: 14),
                  children: [
                    TextSpan(text: 'a '),
                    TextSpan(
                      text: '10',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFFF0000),
                      ),
                    ),
                    WidgetSpan(child: SizedBox(width: 4, height: 4)),
                    TextSpan(text: 'z'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    Map text(String start) => _all(tree).firstWhere(
      (n) => ((n['text'] as Map?)?['s'] as String?)?.startsWith(start) ?? false,
    )['text'] as Map;
    expect(text('one')['lines'], 1);
    expect(text('one').containsKey('maxLines'), isFalse);
    final m = text('Modelling');
    expect([m['lines'], m['maxLines'], m['ellipsis'], m['cut']], [1, 1, true, true]);
    expect(text('one').containsKey('cut'), isFalse);
    expect(text('wrapping')['lines'], 6);
    final r = text('a ');
    expect(r['s'], 'a 10\uFFFCz');
    expect(r['spans'], [
      {'s': 'a '},
      {'s': '10', 'weight': 700, 'color': '#FF0000FF'},
      {'s': '\uFFFC'},
      {'s': 'z'},
    ]);
    expect(text('one').containsKey('spans'), isFalse);
  });

  testWidgets('painter_picture_holds_only_the_painter', (t) async {
    t.view.physicalSize = const Size(200, 200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Align(
          alignment: Alignment.topLeft,
          child: CustomPaint(
            size: const Size(40, 20),
            painter: _Dots(const Color(0xFFFF0000)),
            foregroundPainter: _Dots(const Color(0xFF0000FF)),
            child: const SizedBox(width: 40, height: 20, child: ColoredBox(color: Color(0xFF00FF00))),
          ),
        ),
      ),
    );
    final dir = Directory.systemTemp.createTempSync('fig');
    addTearDown(() => dir.deleteSync(recursive: true));
    final tree = await figmaTree(t, outDir: dir.path, stem: 'pp');
    final imgs = _all(tree).where((n) => n['t'] == 'image').toList();
    expect(imgs.length, 2);
    // Order: painter, then the child's green fill, then the foreground painter.
    final order = [
      for (final n in _all(tree))
        if (n['t'] == 'image') 'img' else if (n['fill'] == '#00FF00FF') 'green',
    ];
    expect(order, ['img', 'green', 'img']);
    Future<List<int>> px(String asset, int x, int y) async {
      final bytes = File('${dir.path}/$asset').readAsBytesSync();
      return (await t.runAsync(() async {
        final f = await (await ui.instantiateImageCodec(bytes)).getNextFrame();
        expect([f.image.width, f.image.height], [120, 60]);
        final bd = (await f.image.toByteData())!;
        final i = (y * f.image.width + x) * 4;
        return [for (var k = 0; k < 4; k++) bd.getUint8(i + k)];
      }))!;
    }
    // Painted half is the painter's colour, the other half is transparent: no green, no ground.
    expect(await px(imgs[0]['image'] as String, 15, 15), [255, 0, 0, 255]);
    expect((await px(imgs[0]['image'] as String, 90, 15))[3], 0);
    expect(await px(imgs[1]['image'] as String, 15, 15), [0, 0, 255, 255]);
  });

  testWidgets('self_painting_leaf_becomes_a_picture', (t) async {
    t.view.physicalSize = const Size(300, 200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              child: Slider(value: 0.5, onChanged: (_) {}),
            ),
          ),
        ),
      ),
    );
    final dir = Directory.systemTemp.createTempSync('fig');
    addTearDown(() => dir.deleteSync(recursive: true));
    final tree = await figmaTree(t, outDir: dir.path, stem: 'sl');
    final im = _all(tree).where((n) => n['t'] == 'image').toList();
    expect(im.length, 1);
    expect(im.single['w_'], greaterThan(150));
    final bytes = File('${dir.path}/${im.single['image']}').readAsBytesSync();
    final painted = await t.runAsync(() async {
      final f = await (await ui.instantiateImageCodec(bytes)).getNextFrame();
      final bd = (await f.image.toByteData())!;
      return [for (var i = 3; i < bd.lengthInBytes; i += 4) bd.getUint8(i)].any((a) => a > 0);
    });
    expect(painted, isTrue);
  });

  testWidgets('scrolled_strip_keeps_its_row_as_a_frame_at_the_true_offset', (t) async {
    await _tree(
      t,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          child: SemesterPills(
            semesters: const ['1-1', '1-2', 'ST 1', '2-1', '2-2', 'ST 2'],
            selected: 'ST 2',
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump();
    final tree = await figmaTree(t);
    final sc = _all(tree).firstWhere((n) => n['scroll'] != null);
    final dx = (sc['scroll'] as List)[0] as num;
    expect(dx, greaterThan(10));
    expect((sc['scroll'] as List)[1], 0);
    expect(sc['clip'], true);
    final kids = sc['c'] as List;
    expect(kids.length, 1, reason: 'the row is not folded into the scroll frame');
    final row = kids.single as Map<String, Object?>;
    expect(row['t'], 'frame');
    expect((row['layout'] as Map)['dir'], 'row');
    expect((row['layout'] as Map)['gap'], 7);
    // Pills left of the screen edge are cut like everywhere else; the row starts at the first one drawn.
    expect(row['x'], lessThan(0));
    expect(row['x'], greaterThanOrEqualTo(-dx));
    expect((row['c'] as List).length, greaterThanOrEqualTo(4));
    expect(((row['c'] as List).first as Map)['x'], 0);
  });

  testWidgets('typed_text_of_a_text_field_is_a_text_node', (t) async {
    final tree = await _tree(
      t,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 200,
          child: TextField(
            controller: TextEditingController(text: 'typed value'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
    final n = _text(tree, 'typed value');
    final tx = n['text'] as Map;
    expect([tx['size'], tx['weight'], tx['lines']], [15, 600, 1]);
    expect(n['t'], 'text');
  });

  testWidgets('max_width_box_marks_maxW', (t) async {
    final tree = await _tree(
      t,
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: const ColoredBox(
            color: Color(0xFF112233),
            child: SizedBox(width: double.infinity, height: 50),
          ),
        ),
      ),
    );
    final n = _all(tree).firstWhere((n) => n['fill'] == '#112233FF');
    expect(n['maxW'], 300);
    expect(n['w_'], 300);
  });

  testWidgets('emits_layout_text_icon_and_component', (t) async {
    final tree = await _tree(
      t,
      Column(
        children: [
          PillButton(label: 'Add', onPressed: () {}),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF112233),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              children: [Icon(Icons.home), SizedBox(width: 8), Text('Hi')],
            ),
          ),
        ],
      ),
    );
    final line =
        File(
          'test/figma/tree_emitter_test.dart',
        ).readAsLinesSync().indexWhere((l) => l.contains("Text('Hi')")) +
        1;
    expect(_all(tree).any((n) => n['comp'] == 'PillButton'), isTrue);
    final box = _all(tree).firstWhere((n) => n['fill'] == '#112233FF');
    expect(box['radius'], [12, 12, 12, 12]);
    final layout = box['layout'] as Map;
    expect(layout['pad'], [16, 16, 16, 16]);
    expect(layout['dir'], 'row');
    expect(layout['gap'], 8);
    final kids = _all(box).toList();
    expect(
      kids.any(
        (n) =>
            n['t'] == 'icon' &&
            (n['icon'] as Map)['cp'] == Icons.home.codePoint,
      ),
      isTrue,
    );
    final hi = _text(box, 'Hi');
    expect((hi['text'] as Map)['lit'], true);
    expect(hi['src'], 'test/figma/tree_emitter_test.dart:$line');
  });

  testWidgets('marks_slots', (t) async {
    final tree = await _tree(
      t,
      SingleChildScrollView(
        child: Column(
          children: [
            AppCard(child: _helper()),
            CardRow(
              title: 'T',
              leading: const Text('lead'),
              trailing: const Text('trail'),
              titleBadge: const Text('badge'),
            ),
            RowGroup(children: const [Text('r1'), Text('r2')]),
            const InkCard(eyebrow: 'eb', children: [Text('ink')]),
          ],
        ),
      ),
    );
    final h = _all(tree).firstWhere(
      (n) =>
          n['t'] == 'frame' &&
          _all(n).any((m) => (m['text'] as Map?)?['s'] == 'h1') &&
          ((n['slot'] as List?) ?? []).isNotEmpty,
    );
    expect(h['slot'], _s('AppCard', 'child'));
    expect(_slot(tree, 'lead'), _s('CardRow', 'leading'));
    expect(_slot(tree, 'trail'), _s('CardRow', 'trailing'));
    expect(_slot(tree, 'badge'), _s('CardRow', 'titleBadge'));
    expect(_slot(tree, 'r1'), _s('RowGroup', 'children'));
    expect(_slot(tree, 'r2'), _s('RowGroup', 'children'));
    expect(_slot(tree, 'ink'), _s('InkCard', 'children'));
    // The component's own decoration nodes carry no slot.
    final card = _all(tree).firstWhere((n) => n['comp'] == 'AppCard');
    expect(card['slot'], isNull);
    // RowGroup's internal AppCard holds an internal column; neither swallows the other.
    final group = _all(tree).firstWhere((n) => n['comp'] == 'RowGroup');
    expect(
      _slotRoot(group, 'AppCard', 'child')['slot'],
      _s('AppCard', 'child'),
    );
  });

  testWidgets('shared_const_spacer_is_one_slot_after_internal', (t) async {
    final tree = await _framed(t, [
      const SizedBox(height: Space.md),
      const Text('after'),
    ]);
    final spacers =
        _all(tree)
            .where(
              (n) =>
                  n['h'] == Space.md &&
                  ((n['slot'] as List?) ?? []).any(
                    (s) => (s as Map)['of'] == 'PageFrame',
                  ),
            )
            .toList();
    expect(spacers, hasLength(1));
    final texts = _all(tree).where((n) => n['t'] == 'text').toList();
    final after = _text(tree, 'after');
    final header = _text(tree, 'ti');
    final y = spacers.single['y'] as num;
    expect(y, greaterThan(header['y'] as num));
    expect(y, lessThan(after['y'] as num));
    expect(texts, isNotEmpty);
  });

  testWidgets('page_frame_orders_children_around_sliver_group', (t) async {
    final tree = await _framed(t, [
      const Text('before'),
      SliverRowGroup(count: 2, row: (_, i) => Text('row$i')),
      const Text('after'),
    ]);
    final texts =
        _all(tree)
            .where((n) => n['t'] == 'text')
            .map((n) => (n['text'] as Map)['s'])
            .toList();
    final order =
        ['before', 'row0', 'row1', 'after'].map(texts.indexOf).toList();
    expect(order, [...order]..sort());
    expect(order.every((i) => i >= 0), isTrue);
    expect(_all(tree).any((n) => n['comp'] == 'SliverRowGroup'), isTrue);
    expect(_slot(tree, 'row0'), _s('SliverRowGroup', 'row'));
    expect(_slot(tree, 'row1'), _s('SliverRowGroup', 'row'));
    expect(_slot(tree, 'before'), _s('PageFrame', 'children'));
    expect(_slot(tree, 'after'), _s('PageFrame', 'children'));
  });

  testWidgets('page_frame_slots_header_children_bottom', (t) async {
    final tree = await _framed(t, [
      const Text('a'),
      if (DateTime.now().year > 2000) const Text('b'),
    ], bottom: const Text('bot'));
    expect(_slot(tree, 'a'), _s('PageFrame', 'children'));
    expect(_slot(tree, 'b'), _s('PageFrame', 'children'));
    expect(_slot(tree, 'bot'), _s('PageFrame', 'bottom'));
    expect(_slotRoot(tree, 'PageFrame', 'header')['comp'], 'PageHeader');
  });

  testWidgets('nested_component_owns_its_insides', (t) async {
    final tree = await _tree(
      t,
      PageHeader(
        eyebrow: 'e',
        title: 'ti',
        back: false,
        actions: [
          CircleIconButton(
            icon: Icons.settings,
            tooltip: 'x',
            onPressed: () {},
          ),
        ],
      ),
    );
    final btn = _all(tree).firstWhere((n) => n['comp'] == 'CircleIconButton');
    expect(btn['slot'], _s('PageHeader', 'actions'));
    expect(_all(btn).toList().sublist(1).where((n) => n['slot'] != null), isEmpty);
  });

  testWidgets('one_object_held_by_two_components', (t) async {
    final tree = await _tree(
      t,
      NavRow(
        icon: Icons.home,
        title: 'n',
        trailing: const Text('tr'),
        onTap: () {},
      ),
    );
    expect(_slot(tree, 'tr'), [
      {'of': 'NavRow', 'f': 'trailing'},
      {'of': 'CardRow', 'f': 'trailing'},
    ]);
  });

  testWidgets('outlined_shape_side_becomes_stroke', (t) async {
    final tree = await _tree(
      t,
      Column(
        children: [
          PillButton(label: 'Plain', onPressed: () {}),
          PillButton(label: 'Sel', selected: true, onPressed: () {}),
        ],
      ),
    );
    final plain = _all(tree).firstWhere((n) => n['comp'] == 'PillButton');
    final strokes = _all(plain).where((n) => n['stroke'] != null);
    expect(strokes, isNotEmpty);
    expect((strokes.first['stroke'] as Map)['w'], 1);
  });

  testWidgets('expanded_and_flexible_record_flex', (t) async {
    final tree = await _tree(
      t,
      const SizedBox(
        width: 300,
        child: Row(
          children: [
            Expanded(child: Text('ex')),
            Flexible(flex: 2, child: Text('fl')),
            Expanded(
              flex: 3,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Color(0xFF010203)),
                child: SizedBox(height: 10),
              ),
            ),
          ],
        ),
      ),
    );
    expect(_text(tree, 'ex')['flex'], 1);
    expect(_text(tree, 'ex')['fit'], isNull);
    expect(_text(tree, 'fl')['flex'], 2);
    expect(_text(tree, 'fl')['fit'], 'loose');
    final box = _all(tree).firstWhere((n) => n['fill'] == '#010203FF');
    expect(box['flex'], 3);
  });

  testWidgets('empty_flex_child_stays_as_an_empty_frame', (t) async {
    final tree = await _tree(
      t,
      const SizedBox(
        width: 210,
        child: Row(
          children: [
            Expanded(child: SizedBox.shrink()),
            Expanded(child: Text('b')),
            Expanded(child: Text('c')),
          ],
        ),
      ),
    );
    final row = _all(tree).firstWhere((n) => (n['c'] as List?)?.length == 3);
    final kids = (row['c'] as List).cast<Map<String, Object?>>();
    expect(kids.first['flex'], 1);
    expect(kids.first['c'], isNull);
    expect(kids.first['w_'], 70);
    expect(kids[1]['x'], 70, reason: 'the empty cell keeps the first column free');
    expect((row['layout'] as Map)['gap'], isNull);
  });

  testWidgets('wrap_records_row_wrap_and_both_gaps', (t) async {
    Widget box() => const SizedBox(
      width: 40,
      height: 10,
      child: ColoredBox(color: Color(0xFF112233)),
    );
    final tree = await _tree(
      t,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 100,
          child: Wrap(spacing: 8, runSpacing: 4, children: [box(), box(), box()]),
        ),
      ),
    );
    final w = _all(tree).firstWhere((n) => (n['layout'] as Map?)?['wrap'] == true);
    final l = w['layout'] as Map;
    expect([l['dir'], l['gap'], l['rowGap']], ['row', 8, 4]);
    expect((w['c'] as List).length, 3);
  });

  testWidgets('wrap_end_keeps_the_gap_of_sized_boxes_between_children', (t) async {
    Widget box() => const SizedBox(
      width: 40,
      height: 10,
      child: ColoredBox(color: Color(0xFF112233)),
    );
    final tree = await _tree(
      t,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 200,
          child: Wrap(
            alignment: WrapAlignment.end,
            runSpacing: 4,
            children: [box(), const SizedBox(width: 8), box()],
          ),
        ),
      ),
    );
    final w = _all(tree).firstWhere((n) => (n['layout'] as Map?)?['wrap'] == true);
    final l = w['layout'] as Map;
    expect([l['gap'], l['rowGap'], l['main']], [8, 4, 'end']);
  });

  testWidgets('right_text_in_a_wider_box_says_fixed_width', (t) async {
    final tree = await _tree(
      t,
      const Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 80, child: Text('14.0', textAlign: TextAlign.right)),
      ),
    );
    final x = _all(tree).firstWhere((n) => n['text'] != null)['text'] as Map;
    expect([x['align'], x['fixedW']], ['right', true]);
  });

  testWidgets('shape_borders_and_shape_fills_are_emitted', (t) async {
    const o = Color(0xFF123456);
    final tree = await _tree(
      t,
      Align(
        alignment: Alignment.topLeft,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Material(
            type: MaterialType.transparency,
            shape: const CircleBorder(side: BorderSide(color: o)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: () {}, child: const SizedBox.square(dimension: 30, child: Icon(Icons.add))),
          ),
          Container(
            height: 32, width: 60,
            decoration: const ShapeDecoration(shape: StadiumBorder(side: BorderSide(color: o))),
          ),
          Material(
            color: const Color(0xFFEEEEEE),
            shape: const StadiumBorder(),
            child: InkWell(onTap: () {}, customBorder: const StadiumBorder(), child: const SizedBox(height: 36, width: 60)),
          ),
          Container(
            height: 32, width: 60,
            decoration: const ShapeDecoration(color: Color(0xFF111111), shape: StadiumBorder()),
          ),
        ]),
      ),
    );
    final all = _all(tree);
    expect(all.where((n) => n['stroke'] != null).length, 2, reason: 'a Material ring and a ShapeDecoration outline');
    expect(all.any((n) => n['fill'] == '#111111FF' && n['radius'] != null), isTrue);
    expect(all.where((n) => n['w'] == 'CustomPaint' && n['stroke'] == null && n['fill'] == null).isEmpty, isTrue);
  });

  testWidgets('underlined_text_says_underline', (t) async {
    final tree = await _tree(
      t,
      const Align(
        alignment: Alignment.topLeft,
        child: Text('Retry', style: TextStyle(decoration: TextDecoration.underline)),
      ),
    );
    expect((_all(tree).firstWhere((n) => n['text'] != null)['text'] as Map)['underline'], true);
  });

  testWidgets('struck_text_says_strike', (t) async {
    final tree = await _tree(
      t,
      const Align(
        alignment: Alignment.topLeft,
        child: Text('Old', style: TextStyle(decoration: TextDecoration.lineThrough)),
      ),
    );
    expect((_all(tree).firstWhere((n) => n['text'] != null)['text'] as Map)['strike'], true);
  });

  testWidgets('equal_texts_get_different_fields', (t) async {
    final tree = await _tree(
      t,
      const Align(
        alignment: Alignment.topLeft,
        child: CardRow(title: 'Same', subtitle: 'Same'),
      ),
    );
    final props = _all(tree).where((n) => n['text'] != null && n['prop'] != null).map((n) => n['prop']).toList();
    expect(props.toSet().length, props.length, reason: '$props');
  });

  testWidgets('single_child_flex_keeps_layout', (t) async {
    final tree = await _tree(
      t,
      Container(
        color: const Color(0xFF445566),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [Text('solo')],
        ),
      ),
    );
    final box = _all(tree).firstWhere((n) => n['fill'] == '#445566FF');
    final l = box['layout'] as Map;
    expect(l['dir'], 'col');
    expect(l['main'], 'center');
  });

  test('components_json_lists_scaffold_and_sliver_row', () {
    final j =
        jsonDecode(
              File('tools/figma/design/components.json').readAsStringSync(),
            )
            as Map;
    expect(
      ((j['ResponsiveScaffold'] as List).first as Map)['slots'],
      contains('body'),
    );
    expect(((j['SliverRowGroup'] as List).first as Map)['slots'], ['row']);
  });

  testWidgets('comp_records_its_options', (t) async {
    final tree = await _tree(
      t,
      Column(
        children: [
          PillButton(label: 'Add', onPressed: () {}),
          const PillButton.icon(
            icon: Icons.add,
            semanticLabel: 'add',
            onPressed: null,
            selected: true,
          ),
        ],
      ),
    );
    final pills = _all(tree).where((n) => n['comp'] == 'PillButton').toList();
    expect(pills, hasLength(2));
    expect(pills[0]['props'], {
      'label': 'yes',
      'icon': 'no',
      'semanticLabel': 'no',
      'selected': false,
      'expand': false,
      'enabled': true,
    });
    expect(pills[1]['props'], containsPair('icon', 'yes'));
    expect(pills[1]['props'], containsPair('label', 'no'));
    expect(pills[1]['props'], containsPair('selected', true));
    expect(pills[1]['props'], containsPair('enabled', false));
  });

  testWidgets('selected_item_is_an_option', (t) async {
    final tree = await _tree(
      t,
      Column(
        children: [
          const Stars(value: 3),
          ChoicePills<int>(
            values: const [10, 20, 30],
            selected: 20,
            label: (v) => '$v',
            onSelected: (_) {},
          ),
          ChoicePills<int>(
            values: const [10, 20],
            selected: null,
            label: (v) => '$v',
            onSelected: (_) {},
          ),
          SegmentedTrack<String>(
            tabs: const [('a', 'A'), ('b', 'B')],
            value: 'b',
            onChanged: (_) {},
          ),
          SegmentedPair<String>(
            a: const ('x', 'X'),
            b: const ('y', 'Y'),
            value: 'x',
            onChanged: (_) {},
          ),
          AppNav.pill(
            destinations: const [
              NavDestination(icon: Icons.home, label: 'H'),
              NavDestination(icon: Icons.add, label: 'A'),
            ],
            selectedIndex: 1,
            onSelected: (_) {},
          ),
        ],
      ),
    );
    Object? p(String c, [int i = 0]) =>
        _all(tree).where((n) => n['comp'] == c).toList()[i]['props'];
    expect(p('Stars'), containsPair('value', 3));
    expect(p('ChoicePills'), containsPair('selected', 2));
    expect(p('ChoicePills', 1), containsPair('selected', 'none'));
    expect(p('SegmentedTrack'), containsPair('selected', 2));
    expect(p('SegmentedPair'), containsPair('selected', 1));
    expect(p('AppNav'), containsPair('selected', 2));
    expect(p('AppNav'), containsPair('choices', 2));
    expect(p('ChoicePills'), containsPair('choices', 3));
    expect(p('SegmentedPair'), containsPair('choices', 2));
    expect(p('Stars'), containsPair('enabled', false));
  });

  testWidgets('text_takes_the_name_of_its_field', (t) async {
    final tree = await _tree(
      t,
      CardRow(
        title: 'Main title',
        subtitle: 'sub line',
        trailing: const Text('Elsewhere'),
      ),
    );
    expect(_text(tree, 'Main title')['prop'], 'title');
    expect(_text(tree, 'sub line')['prop'], 'subtitle');
    expect(_text(tree, 'Elsewhere').containsKey('prop'), isFalse);
  });

  testWidgets('wrapper_keeps_the_inner_component', (t) async {
    final tree = await _tree(
      t,
      const InkCard(eyebrow: 'eb', children: [Text('body')]),
    );
    final outer = _all(tree).firstWhere((n) => n['comp'] == 'InkCard');
    final kids = (outer['c'] as List).cast<Map<String, Object?>>();
    expect(kids, hasLength(1));
    final inner = kids.single;
    expect(inner['comp'], 'AppCard');
    expect(inner['x'], 0);
    expect(inner['y'], 0);
    expect(inner['w_'], outer['w_']);
    expect(inner['fill'], isNotNull);
    expect(outer['fill'], isNull);
    expect(outer['src'], isNotNull);
    expect(inner['src'], isNotNull);
    expect(_all(inner).any((n) => (n['text'] as Map?)?['s'] == 'body'), isTrue);
  });

  testWidgets('page_contains_its_page_frame', (t) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home: const BookmarksPage(),
      ),
    );
    final tree = await figmaTree(t);
    final page = _all(tree).firstWhere((n) => n['comp'] == 'BookmarksPage');
    final frame = _all(page).firstWhere((n) => n['comp'] == 'PageFrame');
    expect(
      _all(
        frame,
      ).any((n) => n['t'] == 'text' && (n['text'] as Map)['s'] == 'Bookmarked'),
      isTrue,
    );
    final note = _all(frame).firstWhere((n) => n['comp'] == 'Note');
    expect(note['slot'], _s('PageFrame', 'children'));
    expect(_slotRoot(frame, 'PageFrame', 'header')['comp'], 'PageHeader');
  });

  testWidgets('slot_mark_lands_on_the_right_level', (t) async {
    final tree = await _tree(
      t,
      const AppCard(child: InkCard(eyebrow: 'eb', children: [Text('x')])),
    );
    final ink = _all(tree).firstWhere((n) => n['comp'] == 'InkCard');
    expect(ink['slot'], _s('AppCard', 'child'));
    final inner = (ink['c'] as List).cast<Map<String, Object?>>().single;
    expect(inner['comp'], 'AppCard');
    expect(inner['slot'], isNull);
  });

  test('figma_frames_follow_env', () {
    addTearDown(() => debugFigmaOut = null);
    debugFigmaOut = '';
    expect(figmaOut, isNull);
    expect(figmaFrames(844), isNull);
    expect(framesFor(844).map((f) => f.$1), ['390', '320', '320x1.5']);
    debugFigmaOut = 'build/x';
    expect(figmaOut, 'build/x');
    final f = figmaFrames(1500)!;
    expect(f.map((e) => e.$1), ['390', '768', '1440']);
    expect(f.map((e) => e.$2), [
      const Size(390, 1500),
      const Size(768, 1500),
      const Size(1440, 1500),
    ]);
    expect(figmaFrames(600)!.map((e) => e.$2.height), [600, 1024, 900]);
    expect(f.every((e) => e.$3 == 1), isTrue);
    expect(framesFor(1500).map((e) => e.$1), ['390', '768', '1440']);
  });

  test('components_json_is_fresh', () {
    final dir = Directory.systemTemp.createTempSync('figma_comp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final r = Process.runSync('node', [
      'tools/figma/export_components.mjs',
      '--out',
      dir.path,
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    for (final f in ['design/components.json', 'component_fields.g.dart']) {
      expect(
        File('${dir.path}/$f').readAsStringSync(),
        File('tools/figma/$f').readAsStringSync(),
        reason: f,
      );
    }
  });

  testWidgets(
    'fullScroll captures below-the-fold CustomScrollView items and preserves bottom bar and viewport height',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverList.builder(
                  itemCount: 25,
                  itemBuilder:
                      (_, i) => SizedBox(height: 60, child: Text('Row $i')),
                ),
              ],
            ),
            bottomNavigationBar: const SizedBox(
              height: 66,
              child: ColoredBox(color: Colors.black, child: Text('NavBar')),
            ),
          ),
        ),
      );

      final tree = await figmaTree(t, fullScroll: true);

      expect(tree['h'], 844);
      expect(t.view.physicalSize, const Size(390, 844));
      for (final n in _all(tree)) {
        expect(n.containsKey('__sv'), isFalse);
        expect(n.containsKey('__bp'), isFalse);
        expect(n.containsKey('__origH'), isFalse);
      }

      final scroller = _all(tree).firstWhere(
        (n) =>
            n['overflow'] == 'vertical' &&
            ((n['c'] as List?) ?? const []).any(
              (c) => (c as Map)['w'] == 'ScrollContent',
            ),
      );
      expect(scroller['clip'], true);
      expect(scroller['overflow'], 'vertical');
      expect(scroller['scroll'], [0, 0]);

      final scrollContent = (scroller['c'] as List)
          .cast<Map<String, Object?>>()
          .singleWhere((c) => c['w'] == 'ScrollContent');
      expect(
        _all(scrollContent).any((n) => (n['text'] as Map?)?['s'] == 'Row 24'),
        isTrue,
      );
      expect(
        _all(scrollContent).any((n) => (n['text'] as Map?)?['s'] == 'NavBar'),
        isFalse,
      );

      double? findAbsY(Map<String, Object?> n, String text, double parentY) {
        final y = parentY + ((n['y'] as num?) ?? 0).toDouble();
        if ((n['text'] as Map?)?['s'] == text) return y;
        for (final c in (n['c'] as List?) ?? const []) {
          final found = findAbsY(c as Map<String, Object?>, text, y);
          if (found != null) return found;
        }
        return null;
      }

      final navBarAbsY = findAbsY(tree, 'NavBar', 0);
      expect(navBarAbsY, isNotNull);
      expect(navBarAbsY!, lessThan(844));
    },
  );

  testWidgets(
    'fullScroll on short viewport (<600) captures below-the-fold SingleChildScrollView without resizing physicalSize',
    (t) async {
      t.view.physicalSize = const Size(390, 560);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  for (var i = 0; i < 16; i++)
                    SizedBox(height: 50, child: Text('ShortItem $i')),
                ],
              ),
            ),
          ),
        ),
      );

      final tree = await figmaTree(t, fullScroll: true);

      expect(tree['h'], 560);
      expect(t.view.physicalSize, const Size(390, 560));
      for (final n in _all(tree)) {
        expect(n.containsKey('__sv'), isFalse);
        expect(n.containsKey('__bp'), isFalse);
        expect(n.containsKey('__origH'), isFalse);
      }

      final scroller = _all(tree).firstWhere(
        (n) =>
            n['overflow'] == 'vertical' &&
            ((n['c'] as List?) ?? const []).any(
              (c) => (c as Map)['w'] == 'ScrollContent',
            ),
      );
      expect(scroller['clip'], true);
      expect(scroller['overflow'], 'vertical');

      final scrollContent = (scroller['c'] as List)
          .cast<Map<String, Object?>>()
          .singleWhere((c) => c['w'] == 'ScrollContent');
      expect(
        _all(
          scrollContent,
        ).any((n) => (n['text'] as Map?)?['s'] == 'ShortItem 15'),
        isTrue,
      );
    },
  );
}

Future<Map<String, Object?>> _framed(
  WidgetTester t,
  List<Widget> children, {
  Widget? bottom,
}) async {
  t.view.physicalSize = const Size(800, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppPalette.light.materialTheme,
      home: PageFrame(
        header: const PageHeader(eyebrow: 'e', title: 'ti', back: false),
        bottom: bottom,
        children: children,
      ),
    ),
  );
  return figmaTree(t);
}
