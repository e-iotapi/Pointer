// Walks the settled widget tree of a pumped Flutter test and writes one JSON
// tree (frames, text, icons, images) that a script rebuilds in Figma. Components
// listed in design/components.json are marked `comp`; the content passed into
// them is marked `slot`, found by object identity (docs: bugs/agent_specs/task_figma_2_emitter.md).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'component_fields.g.dart';

typedef Node = Map<String, Object?>;

/// Writes `$outDir/trees/$stem.json` and `$outDir/assets/$stem-cp<i>.png`.
Future<void> emitFigmaTree(
  WidgetTester t, {
  required String outDir,
  required String stem,
}) async {
  final tree = await figmaTree(t, outDir: outDir, stem: stem);
  Directory('$outDir/trees').createSync(recursive: true);
  File('$outDir/trees/$stem.json').writeAsStringSync(jsonEncode(tree));
}

/// The tree as a map. CustomPaint pictures are written only when [outDir] and
/// [stem] are both given.
Future<Map<String, Object?>> figmaTree(
  WidgetTester t, {
  String? outDir,
  String? stem,
}) async {
  final comps = _loadComps();
  final dpr = t.view.devicePixelRatio;
  final size = t.view.physicalSize / dpr;
  final screen = Offset.zero & size;

  // Painter pictures: each painter paints alone, on a transparent ground.
  final jobs = <(String, Object, Size)>[]; // a CustomPainter or a leaf RenderBox
  String? paintFor(Object p, Size s) {
    if (outDir == null || stem == null || s.width < 2 || s.height < 2) {
      return null;
    }
    final name = '$stem-cp${jobs.length}.png';
    jobs.add((name, p, s));
    return 'assets/$name';
  }

  final ix = _Index(comps, _loadProps(), _loadTexts());
  final root = t.binding.rootElement;
  if (root != null) ix.visit(root, const [], null);

  final em = _Emitter(ix, screen, paintFor);
  final kids = <Node>[];
  for (final v in t.binding.renderViews) {
    kids.addAll(em.emit(v, Offset.zero));
  }

  if (jobs.isNotEmpty) {
    final dir = Directory('$outDir/assets')..createSync(recursive: true);
    await t.runAsync(() async {
      for (final (name, who, size) in jobs) {
        // Painted on their own, so at 3x; a box too big for 4096 px gets a lower ratio, same proportions.
        final pixelRatio = math.min(3.0, 4096 / math.max(size.width, size.height));
        final pw = (size.width * pixelRatio).round().clamp(1, 4096);
        final ph = (size.height * pixelRatio).round().clamp(1, 4096);
        try {
          final ui.Image out;
          if (who is CustomPainter) {
            final rec = ui.PictureRecorder();
            final canvas = ui.Canvas(rec)..scale(pixelRatio);
            who.paint(canvas, size);
            out = await rec.endRecording().toImage(pw, ph);
          } else {
            // A leaf that paints itself: its own paint, alone, in a fresh layer.
            final box = Offset.zero & size;
            final layer = OffsetLayer();
            final ctx = PaintingContext(layer, box);
            (who as RenderBox).paint(ctx, Offset.zero);
            // ignore: invalid_use_of_protected_member, no public call ends the recording before the layer is read
            ctx.stopRecordingIfNeeded();
            out = await layer.toImage(box, pixelRatio: pixelRatio);
          }
          final bytes = await out.toByteData(format: ui.ImageByteFormat.png);
          out.dispose();
          if (bytes != null) {
            File('${dir.path}/$name').writeAsBytesSync(bytes.buffer.asUint8List());
          }
        } catch (e) {
          stderr.writeln('figma: ${who.runtimeType} not drawn: $e');
        }
      }
    });
  }

  return {
    't': 'frame',
    'w': 'RenderView',
    'x': 0,
    'y': 0,
    'w_': _n(size.width),
    'h': _n(size.height),
    if (kids.isNotEmpty) 'c': kids,
  };
}

/// Class name -> union of slot field names, from design/components.json.
Map<String, dynamic> _json() =>
    jsonDecode(File('tools/figma/design/components.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, List<String>> _loadComps() => {
  for (final e in _json().entries)
    e.key:
        {
          for (final d in (e.value as List))
            ...(d['slots'] as List).cast<String>(),
        }.toList(),
};

/// Class -> String fields, to name the text that shows them.
Map<String, List<String>> _loadTexts() => {
  for (final e in _json().entries)
    e.key:
        {
          for (final d in (e.value as List))
            ...((d['texts'] as List?) ?? const []).cast<String>(),
        }.toList(),
};

/// Class -> option fields (name, kind), the union over same-named classes.
Map<String, List<(String, String)>> _loadProps() => {
  for (final e in _json().entries)
    e.key:
        {
          for (final d in (e.value as List))
            for (final p in (d['props'] as List? ?? const []))
              p['name'] as String:
                  p['kind'] == 'pick' || p['kind'] == 'index'
                  ? '${p['kind']}:${(p['from'] as List).join(',')}'
                  : p['kind'] as String,
        }.entries.map((p) => (p.key, p.value)).toList(),
};

String _name(Object o) => o.runtimeType.toString().split('<').first;

num _n(num v) {
  final r = (v * 100).round() / 100;
  return r == r.roundToDouble() ? r.round() : r;
}

String _hex(Color c) {
  String h(double v) => (v * 255).round().toRadixString(16).padLeft(2, '0');
  return '#${h(c.r)}${h(c.g)}${h(c.b)}${h(c.a)}'.toUpperCase();
}

String? _loc(Element e) {
  try {
    final j = e.widget.toDiagnosticsNode().toJsonMap(
      InspectorSerializationDelegate(service: WidgetInspectorService.instance),
    );
    final c = j['creationLocation'] as Map?;
    if (c == null) return null;
    var f = c['file'] as String;
    if (f.startsWith('file:')) f = Uri.parse(f).toFilePath();
    final root = '${Directory.current.path}/';
    if (f.startsWith(root)) f = f.substring(root.length);
    return '$f:${c['line']}';
  } catch (_) {
    return null;
  }
}

final _srcLines = <String, List<String>>{};

bool _isLiteral(String? src, String s) {
  if (src == null) return false;
  final i = src.lastIndexOf(':');
  final file = src.substring(0, i);
  final line = int.parse(src.substring(i + 1));
  final lines = _srcLines.putIfAbsent(
    file,
    () => File(file).existsSync() ? File(file).readAsLinesSync() : const [],
  );
  for (var k = line - 1; k < line + 2 && k < lines.length; k++) {
    if (lines[k].contains("'$s'") || lines[k].contains('"$s"')) return true;
  }
  return false;
}

class _Comp {
  _Comp(this.cls, this.widget, this.src, this.depth);
  final String cls;
  final Widget widget;
  final String? src;
  final int depth;
}

/// Element-tree facts, keyed by render object: owning component, slots, text source.
class _Index {
  _Index(this.comps, this.props, this.texts);
  final Map<String, List<String>> texts;
  final textOwner = <RenderObject, (String, Widget)>{};
  final Map<String, List<String>> comps;
  final Map<String, List<(String, String)>> props;

  /// Every component whose top render object this is, outermost first.
  final compsAt = <RenderObject, List<_Comp>>{};

  /// Slot marks with the depth of the passed-in element, to pick the level.
  final slotAt = <RenderObject, List<(Map<String, String>, int)>>{};
  final classAt = <RenderObject, String>{};

  /// The decoration an InputDecorator paints itself (fill, border), by render object.
  final decoAt = <RenderObject, InputDecoration>{};
  final textSrcAt = <RenderObject, String?>{};

  void visit(
    Element e,
    List<String> stack,
    String? textSrc, [
    (String, Widget)? own,
  ]) {
    final name = _name(e.widget);
    var ts = textSrc;
    if (name == 'Text') ts = _loc(e);
    var st = stack;
    if (e.widget is InputDecorator) {
      final ro = e.renderObject;
      if (ro != null) decoAt[ro] = (e.widget as InputDecorator).decoration;
    }
    if (comps.containsKey(name)) {
      final ro = e.renderObject;
      if (ro != null) {
        compsAt
            .putIfAbsent(ro, () => [])
            .add(_Comp(name, e.widget, _loc(e), e.depth));
      }
      _markSlots(e, name);
      st = [...stack, name];
      own = (name, e.widget);
    }
    if (e is RenderObjectElement) {
      final ro = e.renderObject;
      classAt.putIfAbsent(ro, () => st.isEmpty ? name : st.last);
      if (ro is RenderParagraph) {
        textSrcAt[ro] = ts;
        if (own != null) textOwner[ro] = own;
      }
    }
    final o = own;
    e.visitChildren((c) => visit(c, st, ts, o));
  }

  void _addSlot(Element e, String of, String f) {
    final ro = e.renderObject;
    if (ro == null) return;
    final l = slotAt.putIfAbsent(ro, () => []);
    if (!l.any((s) => s.$1['of'] == of && s.$1['f'] == f)) {
      l.add(({'of': of, 'f': f}, e.depth));
    }
  }

  void _markSlots(Element c, String cls) {
    if (cls == 'SliverRowGroup') {
      // The one exception to identity: its rows come from a builder, so the
      // child of each per-item transparent Material is the row.
      void dfs(Element x) => x.visitChildren((k) {
        final w = k.widget;
        if (w is Material && w.type == MaterialType.transparency) {
          void find(Element y) => y.visitChildren((z) {
            if (identical(z.widget, w.child)) {
              _addSlot(z, cls, 'row');
            } else {
              find(z);
            }
          });
          find(k);
        } else {
          dfs(k);
        }
      });
      dfs(c);
      return;
    }
    final targets = Map<Object, List<String>>.identity();
    for (final f in comps[cls]!) {
      final v = componentField(c.widget, f);
      if (v is Widget) targets.putIfAbsent(v, () => []).add(f);
      if (v is List) {
        for (final i in v) {
          if (i is Widget) targets.putIfAbsent(i, () => []).add(f);
        }
      }
    }
    if (targets.isEmpty) return;
    // First match on a path is the content root; its subtree is not searched.
    final matches = <(Element, Object)>[];
    void dfs(Element x) => x.visitChildren((k) {
      if (targets.containsKey(k.widget)) {
        matches.add((k, k.widget));
      } else {
        dfs(k);
      }
    });
    dfs(c);
    // A shared const object held k times but found n > k times: the last k are content.
    for (final obj in targets.keys) {
      final mine = matches.where((m) => identical(m.$2, obj)).toList();
      final fs = targets[obj]!;
      final kept =
          mine.length > fs.length
              ? mine.sublist(mine.length - fs.length)
              : mine;
      for (var j = 0; j < kept.length; j++) {
        _addSlot(kept[j].$1, cls, fs[j]);
      }
    }
  }
}

class _Emitter {
  _Emitter(this.ix, this.screen, this.paintFor);
  final _Index ix;
  final Rect screen;
  final String? Function(Object, Size) paintFor;
  final _usedProps = Map<Object, Set<String>>.identity();

  Rect? _rect(RenderObject o) {
    if (!o.attached) return null;
    if (o is RenderBox) {
      if (!o.hasSize) return null;
      return MatrixUtils.transformRect(
        o.getTransformTo(null),
        Offset.zero & o.size,
      );
    }
    if (o is RenderSliver) {
      final g = o.geometry;
      if (g == null) return null;
      final c = o.constraints;
      final v = axisDirectionToAxis(c.axisDirection) == Axis.vertical;
      final s =
          v
              ? Size(c.crossAxisExtent, g.paintExtent)
              : Size(g.paintExtent, c.crossAxisExtent);
      return MatrixUtils.transformRect(o.getTransformTo(null), Offset.zero & s);
    }
    return null;
  }

  List<RenderObject> _kids(RenderObject o) {
    final out = <RenderObject>[];
    o.visitChildren(out.add);
    return out;
  }

  Node _base(RenderObject o, Rect r, Offset origin, String t) => {
    't': t,
    'w': ix.classAt[o] ?? _name(o),
    'x': _n(r.left - origin.dx),
    'y': _n(r.top - origin.dy),
    'w_': _n(r.width),
    'h': _n(r.height),
  };

  /// The options the caller chose, read from the widget's own fields.
  Map<String, Object?> _props(String cls, Widget? w) {
    final out = <String, Object?>{};
    if (w == null) return out;
    for (final (name, kind) in ix.props[cls] ?? const <(String, String)>[]) {
      final v = componentField(w, name);
      switch (kind) {
        case 'enum':
          if (v is Enum) out[name] = v.name;
        case 'bool':
          if (v is bool) out[name] = v;
        case 'set':
          out[name] = v == null ? 'no' : 'yes';
        case 'enabled':
          out['enabled'] = (out['enabled'] as bool? ?? false) || v != null;
        case 'int':
          if (v is int) out[name] = v;
        default:
          if (kind.startsWith('pick:') || kind.startsWith('index:')) {
            // The position, from 1, of the selected item among the choices, and how many there are.
            final from = kind.substring(kind.indexOf(':') + 1).split(',');
            final items = from.length == 1
                ? (componentField(w, from[0]) as List? ?? const [])
                : [
                    for (final f in from)
                      if (componentField(w, f) case final x?) x,
                  ];
            final i = kind.startsWith('index:')
                ? (v is int ? v : -1)
                : items.indexWhere((e) => (e is (Object?, Object?) ? e.$1 : e) == v);
            out['selected'] = v == null || i < 0 ? 'none' : i + 1;
            out['choices'] = items.length;
          }
      }
    }
    return out;
  }

  /// The chain level a slot mark belongs on: the outermost component at or
  /// below the passed-in widget, else the innermost node.
  int _slotLevel(RenderObject o, int depth) {
    final ch = ix.compsAt[o] ?? const <_Comp>[];
    if (ch.isEmpty) return 0;
    final i = ch.indexWhere((c) => c.depth >= depth);
    return i < 0 ? ch.length - 1 : i;
  }

  void _setComp(Node n, _Comp c) {
    n['comp'] = c.cls;
    final pr = _props(c.cls, c.widget);
    if (pr.isNotEmpty) n['props'] = pr;
    if (c.src != null) n.putIfAbsent('src', () => c.src);
  }

  void _setSlot(RenderObject o, Node n, int level) {
    final sl = [
      for (final (s, d) in ix.slotAt[o] ?? const <(Map<String, String>, int)>[])
        if (_slotLevel(o, d) == level) s,
    ];
    if (sl.isNotEmpty) n['slot'] = sl;
  }

  void _setFlex(RenderObject o, Node n) {
    final pd = o.parentData;
    if (pd is FlexParentData && (pd.flex ?? 0) > 0) {
      n['flex'] = pd.flex;
      if (pd.fit == FlexFit.loose) n['fit'] = 'loose';
    }
  }

  /// Marks the node that carries this render object's paint: the innermost component.
  void _mark(RenderObject o, Node n) {
    final ch = ix.compsAt[o] ?? const <_Comp>[];
    if (ch.isNotEmpty) _setComp(n, ch.last);
    _setSlot(o, n, ch.isEmpty ? 0 : ch.length - 1);
    if (ch.length <= 1) _setFlex(o, n);
  }

  /// `hug`: the axes on which the content may decide the size: not tight
  /// (min = max) and under the maximum. `min`: a minimum that applies, on an
  /// axis that keeps its `hug`. The constraints are read down through the
  /// boxes that pass them on (a ConstrainedBox inside a Semantics). A size box
  /// with no child is content, not a limit.
  void _hug(RenderObject o, Node n) {
    if (o is! RenderBox || !o.hasSize) {
      return;
    }
    var c = o.constraints;
    RenderObject x = o;
    // A Padding of 0 passes the constraints on unchanged (Container adds one around its child).
    while ((x is RenderProxyBox && x.child != null) ||
        (x is RenderPadding &&
            x.child != null &&
            x.padding == EdgeInsets.zero)) {
      if (x is RenderConstrainedBox) c = x.additionalConstraints.enforce(c);
      x = x is RenderPadding ? x.child! : (x as RenderProxyBox).child!;
    }
    final w = c.maxWidth - c.minWidth > 0.5 && o.size.width < c.maxWidth - 0.5;
    final h =
        c.maxHeight - c.minHeight > 0.5 && o.size.height < c.maxHeight - 0.5;
    if (w || h) n['hug'] = '${w ? 'w' : ''}${h ? 'h' : ''}';
    final mw = c.maxWidth - c.minWidth > 0.5 && c.minWidth > 0.5;
    final mh = c.maxHeight - c.minHeight > 0.5 && c.minHeight > 0.5;
    if (mw || mh) n['min'] = [mw ? _n(c.minWidth) : 0, mh ? _n(c.minHeight) : 0];
  }

  /// `maxW`: a ConstrainedBox with a maximum width that its content fills up
  /// to that width (PageFrame's column). The box itself paints nothing, so the
  /// mark goes on the one node that comes out of it.
  void _maxW(RenderObject o, List<Node> res) {
    if (o is! RenderConstrainedBox || !o.hasSize || res.length != 1) return;
    final mw = o.additionalConstraints.maxWidth;
    final avail = o.constraints.maxWidth;
    if (!mw.isFinite || !avail.isFinite || o.size.width < math.min(mw, avail) - 0.5) return;
    if (((res.first['w_'] as num) - o.size.width).abs() < 0.5) {
      res.first['maxW'] = _n(mw);
    }
  }

  /// One node per component sharing [o], outermost first, each the only child
  /// of the one before, at 0,0; [base] is the innermost.
  Node _wrap(RenderObject o, Node base) {
    final ch = ix.compsAt[o]!;
    var cur = base;
    for (var i = ch.length - 2; i >= 0; i--) {
      final w = <String, Object?>{
        't': 'frame',
        'w': ch[i].cls,
        'x': cur['x'],
        'y': cur['y'],
        'w_': cur['w_'],
        'h': cur['h'],
        'c': [cur],
        if (cur['hug'] != null) 'hug': cur['hug'],
        if (cur['min'] != null) 'min': cur['min'],
      };
      cur['x'] = 0;
      cur['y'] = 0;
      _setComp(w, ch[i]);
      _setSlot(o, w, i);
      cur = w;
    }
    _setFlex(o, cur);
    return cur;
  }

  List<Node> emit(RenderObject o, Offset origin) {
    final res = _emit(o, origin);
    _maxW(o, res);
    final ch = ix.compsAt[o];
    if (ch != null &&
        ch.length > 1 &&
        res.length == 1 &&
        res.first['comp'] != null) {
      return [_wrap(o, res.first)];
    }
    return res;
  }

  /// Off screen, but inside a component that is itself partly on screen and
  /// no taller than the screen: the component stays whole (the "CRED" line of a
  /// credit badge at the bottom edge). Bigger ones (a list) are cut as before.
  bool _insideCutComponent(RenderObject o) {
    for (RenderObject? a = o.parent; a != null; a = a.parent) {
      if (!ix.compsAt.containsKey(a)) continue;
      final r = _rect(a);
      if (r != null && r.overlaps(screen.inflate(4)) && r.height <= screen.height) return true;
    }
    return false;
  }

  List<Node> _emit(RenderObject o, Offset origin) {
    if (o is RenderOffstage && o.offstage) return [];
    if (o is RenderOpacity && o.opacity <= 0.001) return [];
    if (o is RenderAnimatedOpacity && o.opacity.value <= 0.001) return [];
    if (o is RenderIndexedStack) {
      var k = 0;
      final out = <Node>[];
      o.visitChildren((c) {
        if (k++ == o.index) out.addAll(emit(c, origin));
      });
      return out;
    }
    final r = _rect(o);
    // A flex child that takes room stays, even empty: dropping it moves its neighbours (an empty first cell of a calendar row).
    final pdf = o.parentData;
    final room = pdf is FlexParentData && (pdf.flex ?? 0) > 0 && r != null && (r.width > 0.1 || r.height > 0.1);
    if (r != null &&
        ((r.width <= 0.1 || r.height <= 0.1) && !room ||
            !r.overlaps(screen.inflate(4)) && !_insideCutComponent(o))) {
      return [];
    }
    if (o is RenderParagraph && r != null) return _paragraph(o, r, origin);
    if (o is RenderEditable && r != null) return _editable(o, r, origin);

    final kids = _kids(o);
    if (o is RenderViewportBase &&
        r != null &&
        o.offset.hasPixels &&
        o.offset.pixels.abs() > 0.5) {
      return _scrolled(o, r, origin, kids);
    }
    final paint = r == null ? <String, Object?>{} : _paint(o, r);
    final padding =
        o is RenderPadding ? o.padding.resolve(TextDirection.ltr) : null;
    final pad =
        padding == null || padding == EdgeInsets.zero
            ? null
            : [
              padding.top,
              padding.right,
              padding.bottom,
              padding.left,
            ].map(_n).toList();
    final deco = ix.decoAt[o];
    final pd = o.parentData;
    final hasMark =
        ix.compsAt.containsKey(o) ||
        ix.slotAt.containsKey(o) ||
        (pd is FlexParentData && (pd.flex ?? 0) > 0);
    final back =
        o is RenderCustomPaint && !_skipPainter(o.painter) ? o.painter : null;
    final front =
        o is RenderCustomPaint && !_skipPainter(o.foregroundPainter)
            ? o.foregroundPainter
            : null;
    final cp = back != null || front != null;
    final isFlex = o is RenderFlex || o is RenderWrap;
    if (r == null ||
        !(paint.isNotEmpty || pad != null || hasMark || isFlex || cp)) {
      if (r != null && kids.isEmpty && _paintsAlone(o)) {
        final img = paintFor(o, (o as RenderBox).size);
        if (img != null) {
          final im = _base(o, r, origin, 'image')..['image'] = img;
          _mark(o, im);
          return [im];
        }
      }
      return [for (final c in kids) ...emit(c, origin)];
    }

    final node = _base(o, r, origin, 'frame')..addAll(paint);
    _mark(o, node);
    _hug(o, node);
    final c = <Node>[];
    Node? picture(CustomPainter? p) {
      final img = p == null ? null : paintFor(p, (o as RenderBox).size);
      if (img == null) return null;
      return {
        't': 'image',
        'w': 'CustomPaint',
        'x': 0,
        'y': 0,
        'w_': _n(r.width),
        'h': _n(r.height),
        'image': img,
      };
    }

        final behind = picture(back), ahead = picture(front);
    final one = (behind == null) != (ahead == null) ? (behind ?? ahead) : null;
    if (one != null && kids.isEmpty && paint.isEmpty && !hasMark && pad == null) {
      final im = _base(o, r, origin, 'image')..['image'] = one['image'];
      _mark(o, im);
      return [im];
    }
    if (behind != null) c.add(behind);
    for (final k in kids) {
      c.addAll(emit(k, r.topLeft));
    }
    if (ahead != null) c.add(ahead);
    final layout = <String, Object?>{};
    if (o is RenderFlex) layout.addAll(_flex(o, c) ?? {});
    if (o is RenderWrap) {
      final gap = o.spacing > 0.01 ? o.spacing : _wrapGap(o, c);
      layout.addAll({
        'dir': o.direction == Axis.horizontal ? 'row' : 'col',
        'wrap': true,
        if (gap > 0.01) 'gap': _n(gap),
        if (o.runSpacing > 0.01) 'rowGap': _n(o.runSpacing),
        if (o.alignment != WrapAlignment.start) 'main': o.alignment.name,
      });
    }
    if (pad != null) layout['pad'] = pad;
    final dpad = deco?.contentPadding?.resolve(TextDirection.ltr);
    if (dpad != null && dpad != EdgeInsets.zero && pad == null) {
      layout['pad'] = [dpad.top, dpad.right, dpad.bottom, dpad.left].map(_n).toList();
    }
    if (layout.isNotEmpty) node['layout'] = layout;
    if (c.isNotEmpty) node['c'] = c;
    _absorb(node);
    return _drop(node);
  }

  /// The distance between neighbours of a Wrap with no spacing of its own: a
  /// SizedBox between its children is dropped, but the gap it made stays.
  /// Not for a spread (spaceBetween and the like): there it is not a choice.
  static double _wrapGap(RenderWrap o, List<Node> c) {
    if (o.direction != Axis.horizontal ||
        o.alignment == WrapAlignment.spaceBetween ||
        o.alignment == WrapAlignment.spaceAround ||
        o.alignment == WrapAlignment.spaceEvenly) {
      return 0;
    }
    double? m;
    for (var i = 1; i < c.length; i++) {
      if (((c[i]['y'] as num) - (c[i - 1]['y'] as num)).abs() > 6) continue;
      final d = ((c[i]['x'] as num) - (c[i - 1]['x'] as num) - (c[i - 1]['w_'] as num)).toDouble();
      if (d > 0.5) m = m == null ? d : math.min(m, d);
    }
    return m ?? 0;
  }

  /// A leaf box that paints itself (a slider, an image): not a wrapper, not
  /// text, and not the helpers that only draw a cursor, a selection or a hint.
  static bool _paintsAlone(RenderObject o) =>
      o is RenderBox &&
      o is! RenderProxyBox &&
      o is! RenderShiftedBox &&
      o is! RenderLimitedBox &&
      o is! RenderParagraph &&
      o is! RenderFlex &&
      !const ['_RenderEditableCustomPaint', '_RenderValueIndicator']
          .contains(o.runtimeType.toString());

  /// A scroll area that does not start at 0: a clipped frame with `scroll`,
  /// and inside it ONE frame holding the content (its row or column, with the
  /// gaps) at its true, negative position. The two are never folded together.
  List<Node> _scrolled(RenderViewportBase o, Rect r, Offset origin, List<RenderObject> kids) {
    final horiz = o.axis == Axis.horizontal;
    final px = o.offset.pixels;
    final node = _base(o, r, origin, 'frame')
      ..['clip'] = true
      ..['scroll'] = [horiz ? _n(px) : 0, horiz ? 0 : _n(px)];
    _mark(o, node);
    final c = <Node>[
      for (final k in kids) ...emit(k, r.topLeft),
    ];
    if (c.isEmpty) return [node];
    num lo(String k, String _) => c.map((n) => n[k] as num).reduce(math.min);
    final x0 = lo('x', 'w_'), y0 = lo('y', 'h');
    final x1 = c.map((n) => (n['x'] as num) + (n['w_'] as num)).reduce(math.max);
    final y1 = c.map((n) => (n['y'] as num) + (n['h'] as num)).reduce(math.max);
    for (final n in c) {
      n['x'] = _n((n['x'] as num) - x0);
      n['y'] = _n((n['y'] as num) - y0);
    }
    final fl = _flexOf(horiz, MainAxisAlignment.start, CrossAxisAlignment.start, c);
    node['c'] = [
      {
        't': 'frame',
        'w': 'ScrollContent',
        'x': _n(x0),
        'y': _n(y0),
        'w_': _n(x1 - x0),
        'h': _n(y1 - y0),
        if (fl != null) 'layout': fl,
        'c': c,
      },
    ];
    return [node];
  }

  static bool _skipPainter(CustomPainter? p) {
    if (p == null) return true;
    final n = p.runtimeType.toString();
    return const [
      '_Ink',
      '_Highlight',
      '_Splash',
      '_Scrollbar',
      '_Cupertino',
      '_Underline',
      '_InputBorder',
      '_Material',
      '_BoxDecoration',
      '_ShapeBorder',
    ].any(n.startsWith);
  }

  Node? _flex(RenderFlex o, List<Node> k) => _flexOf(
    o.direction == Axis.horizontal,
    o.mainAxisAlignment,
    o.crossAxisAlignment,
    k,
  );

  Node? _flexOf(
    bool row,
    MainAxisAlignment main,
    CrossAxisAlignment cross,
    List<Node> k,
  ) {
    num s(Node n) => (row ? n['x'] : n['y']) as num;
    num e(Node n) => s(n) + ((row ? n['w_'] : n['h']) as num);
    final gaps = <num>[];
    for (var i = 1; i < k.length; i++) {
      final d = s(k[i]) - e(k[i - 1]);
      if (d < -1.5) return null; // overlapping: a Stack
      gaps.add(d <= 0.5 ? 0 : d);
    }
    final spread =
        main == MainAxisAlignment.spaceBetween ||
        main == MainAxisAlignment.spaceAround ||
        main == MainAxisAlignment.spaceEvenly;
    final even =
        gaps.isEmpty || gaps.reduce(math.max) - gaps.reduce(math.min) <= 2.5;
    final gap = gaps.isEmpty ? 0 : gaps.reduce((a, b) => a + b) / gaps.length;
    return {
      'dir': row ? 'row' : 'col',
      if (!spread && even && gap > 0.01) 'gap': _n(gap),
      if (!spread && !even) 'gaps': gaps.map(_n).toList(),
      if (main != MainAxisAlignment.start) 'main': main.name,
      if (cross != CrossAxisAlignment.start) 'cross': cross.name,
    };
  }

  static const _paintKeys = [
    'fill',
    'gradient',
    'stroke',
    'shadow',
    'clip',
    'opacity',
    'radius',
    'comp',
    'slot',
    'src',
  ];

  /// A padding or paint frame with one plain frame inside takes over its layout and children.
  void _absorb(Node f) {
    final c = f['c'] as List<Node>?;
    if (c == null || c.length != 1 || f.containsKey('scroll')) return;
    final ch = c.first;
    final fl = (f['layout'] as Map<String, Object?>?) ?? {};
    if (ch['t'] != 'frame' || fl.containsKey('dir')) return;
    if (_paintKeys.any(ch.containsKey)) return;
    final cl = (ch['layout'] as Map<String, Object?>?) ?? {};
    if (cl.containsKey('pad') && fl.containsKey('pad')) return;
    final p = (fl['pad'] as List?)?.cast<num>() ?? [0, 0, 0, 0];
    bool near(Object? a, num b) => ((a as num) - b).abs() < 0.5;
    if (!near(ch['x'], p[3]) || !near(ch['y'], p[0])) return;
    if (!near(ch['w_'], (f['w_'] as num) - p[1] - p[3]) ||
        !near(ch['h'], (f['h'] as num) - p[0] - p[2])) {
      return;
    }
    final merged = {...cl, ...fl};
    if (merged.isNotEmpty) f['layout'] = merged;
    // The absorbed box's minimum and hug stay on the node that remains.
    final cm = (ch['min'] as List?)?.cast<num>();
    if (cm != null && f['min'] == null) {
      f['min'] = [
        cm[0] > 0 ? _n(cm[0] + p[1] + p[3]) : 0,
        cm[1] > 0 ? _n(cm[1] + p[0] + p[2]) : 0,
      ];
    }
    final gc = (ch['c'] as List<Node>?) ?? [];
    for (final g in gc) {
      g['x'] = _n((g['x'] as num) + (ch['x'] as num));
      g['y'] = _n((g['y'] as num) + (ch['y'] as num));
    }
    if (gc.isEmpty) {
      f.remove('c');
    } else {
      f['c'] = gc;
    }
  }

  /// Frames that add nothing are replaced by their children.
  List<Node> _drop(Node f) {
    final c = (f['c'] as List<Node>?) ?? [];
    if (c.isEmpty && f.containsKey('flex')) return [f];
    final plain =
        !f.containsKey('min') &&
        !f.containsKey('scroll') &&
            (!_paintKeys.any(f.containsKey) && f['layout'] == null ||
        c.isEmpty && !_paintKeys.any(f.containsKey));
    final layout = f['layout'] as Map<String, Object?>?;
    final noPad = layout == null || !layout.containsKey('pad');
    if (!(c.isEmpty || c.length == 1) || !plain || !noPad) return [f];
    for (final g in c) {
      g['x'] = _n((g['x'] as num) + (f['x'] as num));
      g['y'] = _n((g['y'] as num) + (f['y'] as num));
    }
    return c;
  }

  Node _paint(RenderObject o, Rect r) {
    final n = <String, Object?>{};
    void shadows(List<BoxShadow> l) {
      if (l.isNotEmpty) {
        n['shadow'] = [
          for (final s in l)
            {
              'c': _hex(s.color),
              'x': _n(s.offset.dx),
              'y': _n(s.offset.dy),
              'blur': _n(s.blurRadius),
              'spread': _n(s.spreadRadius),
            },
        ];
      }
    }

    List<num> rad(BorderRadius b) =>
        [
          b.topLeft.x,
          b.topRight.x,
          b.bottomRight.x,
          b.bottomLeft.x,
        ].map(_n).toList();
    List<num> circ() => List.filled(4, _n(math.min(r.width, r.height) / 2));

    void deco(BoxDecoration d) {
      final g = d.gradient;
      if (g is LinearGradient) {
        final b = g.begin.resolve(TextDirection.ltr),
            e = g.end.resolve(TextDirection.ltr);
        final stops =
            g.stops ??
            [
              for (var i = 0; i < g.colors.length; i++)
                i / math.max(1, g.colors.length - 1),
            ];
        n['gradient'] = {
          'stops': [
            for (var i = 0; i < g.colors.length; i++)
              [_n(stops[i]), _hex(g.colors[i])],
          ],
          'angle': _n(math.atan2(e.x - b.x, -(e.y - b.y)) * 180 / math.pi),
          // -1..1 on each axis, as Flutter's Alignment: (0, -1) is top centre.
          'begin': [_n(b.x), _n(b.y)],
          'end': [_n(e.x), _n(e.y)],
        };
      } else if (d.color != null && d.color!.a > 0.001) {
        n['fill'] = _hex(d.color!);
      }
      if (d.shape == BoxShape.circle) {
        n['radius'] = circ();
      } else if (d.borderRadius != null) {
        n['radius'] = rad(d.borderRadius!.resolve(TextDirection.ltr));
      }
      final b = d.border;
      if (b is Border &&
          b.isUniform &&
          b.top.style == BorderStyle.solid &&
          b.top.width > 0) {
        n['stroke'] = {'c': _hex(b.top.color), 'w': _n(b.top.width)};
      }
      if (b is Border && !b.isUniform && n['fill'] == null) {
        // A hairline is one border side as thick as the box: it is the box's colour.
        for (final (side, extent) in [
          (b.top, r.height),
          (b.bottom, r.height),
          (b.left, r.width),
          (b.right, r.width),
        ]) {
          final others = [b.top, b.right, b.bottom, b.left].where(
            (x) => x.style == BorderStyle.solid && x.width > 0,
          );
          if (others.length == 1 &&
              side.style == BorderStyle.solid &&
              side.width > 0 &&
              extent <= side.width + 0.5) {
            n['fill'] = _hex(side.color);
          }
        }
      }
      shadows(d.boxShadow ?? const []);
    }

    if (o is RenderDecoratedBox && o.decoration is BoxDecoration) {
      deco(o.decoration as BoxDecoration);
    } else if (o is RenderDecoratedSliver && o.decoration is BoxDecoration) {
      deco(o.decoration as BoxDecoration);
    } else if (o is RenderPhysicalModel) {
      if (o.color.a > 0.001) n['fill'] = _hex(o.color);
      if (o.shape == BoxShape.circle) {
        n['radius'] = circ();
      } else if (o.borderRadius != null) {
        n['radius'] = rad(o.borderRadius!.resolve(TextDirection.ltr));
      }
      if (o.elevation > 0) {
        shadows([
          BoxShadow(
            color: o.shadowColor.withValues(alpha: 0.14),
            offset: Offset(0, o.elevation),
            blurRadius: o.elevation * 2.5,
          ),
        ]);
      }
    } else if (o is RenderPhysicalShape) {
      if (o.color.a > 0.001) n['fill'] = _hex(o.color);
      final cl = o.clipper;
      final sh = cl is ShapeBorderClipper ? cl.shape : null;
      if (sh is OutlinedBorder &&
          sh.side.style != BorderStyle.none &&
          sh.side.width > 0) {
        n['stroke'] = {'c': _hex(sh.side.color), 'w': _n(sh.side.width)};
      }
      if (sh is RoundedRectangleBorder) {
        n['radius'] = rad(sh.borderRadius.resolve(TextDirection.ltr));
      } else if (sh is StadiumBorder || sh is CircleBorder) {
        n['radius'] = circ();
      }
      if (o.elevation > 0) {
        shadows([
          BoxShadow(
            color: o.shadowColor.withValues(alpha: 0.14),
            offset: Offset(0, o.elevation),
            blurRadius: o.elevation * 2.5,
          ),
        ]);
      }
    } else if (o.runtimeType.toString() == '_RenderColoredBox') {
      try {
        final c = (o as dynamic).color as Color;
        if (c.a > 0.001) n['fill'] = _hex(c);
      } catch (_) {}
    }
    // A shape that is not a BoxDecoration: a ShapeDecoration, or the border a
    // transparent Material paints over its child (a ring around an icon).
    void shape(ShapeBorder? sh) {
      if (sh is OutlinedBorder &&
          sh.side.style != BorderStyle.none &&
          sh.side.width > 0) {
        n['stroke'] = {'c': _hex(sh.side.color), 'w': _n(sh.side.width)};
      }
      if (sh is RoundedRectangleBorder) {
        n['radius'] = rad(sh.borderRadius.resolve(TextDirection.ltr));
      } else if (sh is StadiumBorder || sh is CircleBorder) {
        n['radius'] = circ();
      }
    }

    if (o is RenderDecoratedBox && o.decoration is ShapeDecoration) {
      final sd = o.decoration as ShapeDecoration;
      if (sd.color != null && sd.color!.a > 0.001) n['fill'] = _hex(sd.color!);
      shape(sd.shape);
      shadows(sd.shadows ?? const []);
    } else if (o is RenderCustomPaint) {
      final pt = o.foregroundPainter ?? o.painter;
      if (pt != null && pt.runtimeType.toString() == '_ShapeBorderPainter') {
        try {
          final sh = (pt as dynamic).border as ShapeBorder;
          // Only a visible line: a borderless one is just the Material's own clip.
          if (sh is OutlinedBorder && sh.side.style != BorderStyle.none && sh.side.width > 0) shape(sh);
        } catch (_) {}
      }
    }
    final d = ix.decoAt[o];
    if (d != null) {
      // A text field has no box widget: the InputDecorator paints its own fill and border.
      if (d.filled == true && d.fillColor != null && d.fillColor!.a > 0.001) {
        n['fill'] = _hex(d.fillColor!);
      }
      final b = d.enabledBorder ?? d.border;
      if (b is OutlineInputBorder) {
        n['radius'] = rad(b.borderRadius.resolve(TextDirection.ltr));
        if (b.borderSide.style == BorderStyle.solid && b.borderSide.width > 0) {
          n['stroke'] = {'c': _hex(b.borderSide.color), 'w': _n(b.borderSide.width)};
        }
      }
    }
    if (o is RenderClipRRect) {
      n['clip'] = true;
      n['radius'] = rad(o.borderRadius.resolve(TextDirection.ltr));
    } else if (o is RenderClipOval) {
      n['clip'] = true;
      n['radius'] = circ();
    } else if (o is RenderClipRect) {
      n['clip'] = true;
    }
    if (o is RenderOpacity && o.opacity < 0.999) n['opacity'] = _n(o.opacity);
    return n;
  }

  /// How many lines the app drew: the distinct tops of the line-tall boxes.
  int _lines(RenderParagraph p) {
    final len = p.text.toPlainText().length;
    final boxes = p.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: len),
      boxHeightStyle: ui.BoxHeightStyle.max,
    );
    return math.max(1, {for (final b in boxes) b.top.round()}.length);
  }

  /// What a person typed: the field paints it itself, so it is a text node here.
  /// Hidden (obscured) text and empty fields give nothing.
  List<Node> _editable(RenderEditable e, Rect r, Offset origin) {
    final plain = e.text?.toPlainText() ?? '';
    if (plain.isEmpty || e.obscureText) return [];
    final st = e.text?.style;
    final boxes = e.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: plain.length),
    );
    return [
      _base(e, r, origin, 'text')
        ..['text'] = {
          's': plain,
          if (st?.fontFamily != null) 'family': st!.fontFamily,
          if (st?.fontSize != null) 'size': _n(st!.fontSize!),
          if (st?.fontWeight != null) 'weight': st!.fontWeight!.value,
          if (st?.letterSpacing != null && st!.letterSpacing != 0)
            'ls': _n(st.letterSpacing!),
          if (st?.height != null) 'lh': _n(st!.height!),
          if (st?.color != null) 'color': _hex(st!.color!),
          if (e.textAlign != TextAlign.left && e.textAlign != TextAlign.start)
            'align': e.textAlign.name,
          'lines': math.max(1, {for (final b in boxes) b.top.round()}.length),
        },
    ];
  }

  /// One entry per run of the text, only what differs from the text's own
  /// style; null when every run looks alike. A WidgetSpan is one character.
  List<Node>? _spans(RenderParagraph p) {
    final base = p.text.style;
    final out = <Node>[];
    var differs = false;
    void go(InlineSpan sp, TextStyle? inherited) {
      final st = inherited == null ? sp.style : inherited.merge(sp.style);
      if (sp is TextSpan) {
        final t = sp.text;
        if (t != null && t.isNotEmpty) {
          final d = <String, Object?>{'s': t};
          if (st?.fontWeight != null && st!.fontWeight != base?.fontWeight) {
            d['weight'] = st.fontWeight!.value;
          }
          if (st?.color != null && st!.color != base?.color) {
            d['color'] = _hex(st.color!);
          }
          if (st?.fontSize != null && st!.fontSize != base?.fontSize) {
            d['size'] = _n(st.fontSize!);
          }
          if (st?.fontFamily != null && st!.fontFamily != base?.fontFamily) {
            d['family'] = st.fontFamily;
          }
          if (d.length > 1) differs = true;
          out.add(d);
        }
        for (final c in sp.children ?? const <InlineSpan>[]) {
          go(c, st);
        }
      } else if (sp is PlaceholderSpan) {
        out.add({'s': '\uFFFC'});
      }
    }

    go(p.text, null);
    return differs ? out : null;
  }

  List<Node> _paragraph(RenderParagraph p, Rect r, Offset origin) {
    final plain = p.text.toPlainText();
    if (plain.isEmpty) return [];
    final st = p.text.style;
    if (st?.fontFamily == 'MaterialIcons') {
      final n = _base(p, r, origin, 'icon')
        ..['icon'] = {
          'cp': plain.runes.first,
          'size': _n(st?.fontSize ?? 24),
          'color': _hex(st?.color ?? Colors.black),
        };
      _mark(p, n);
      return [n];
    }
    final src = ix.textSrcAt[p];
    final n = _base(p, r, origin, 'text');
    if (src != null) n['src'] = src;
    final own = ix.textOwner[p];
    if (own != null) {
      for (final f in ix.texts[own.$1] ?? const <String>[]) {
        final v = componentField(own.$2, f);
        // Two texts equal by chance (title and subtitle both _long) never share one field.
        final used = _usedProps.putIfAbsent(own.$2, () => <String>{});
        if (v is String && v.toLowerCase() == plain.toLowerCase() && used.add(f)) {
          n['prop'] = f;
          break;
        }
      }
    }
    n['text'] = {
      's': plain,
      if (st?.fontFamily != null) 'family': st!.fontFamily,
      if (st?.fontSize != null) 'size': _n(st!.fontSize!),
      if (st?.fontWeight != null) 'weight': st!.fontWeight!.value,
      if (st?.letterSpacing != null && st!.letterSpacing != 0)
        'ls': _n(st.letterSpacing!),
      if (st?.height != null) 'lh': _n(st!.height!),
      if (st?.color != null) 'color': _hex(st!.color!),
      if (st?.decoration?.contains(TextDecoration.lineThrough) ?? false) 'strike': true,
      if (st?.decoration?.contains(TextDecoration.underline) ?? false) ...{
        'underline': true,
        if (st!.decorationColor != null) 'underlineColor': _hex(st.decorationColor!),
      },
      if (p.textAlign != TextAlign.left && p.textAlign != TextAlign.start)
        'align': p.textAlign.name,
      // A right or centred text in a box wider than itself: the width is the box's, not the text's.
      if ((p.textAlign == TextAlign.right ||
              p.textAlign == TextAlign.end ||
              p.textAlign == TextAlign.center) &&
          p.size.width > p.getMaxIntrinsicWidth(double.infinity) + 1)
        'fixedW': true,
      if (_isLiteral(src, plain)) 'lit': true,
      'lines': _lines(p),
      if (p.maxLines != null) 'maxLines': p.maxLines,
      if (p.overflow == TextOverflow.ellipsis && (p.maxLines != null || !p.softWrap)) ...{
        if (p.maxLines == null) 'maxLines': 1,
        'ellipsis': true,
      },
      if (p.maxLines != null && p.didExceedMaxLines) 'cut': true,
      if (_spans(p) case final sp?) 'spans': sp,
    };
    _mark(p, n);
    return [n];
  }
}
