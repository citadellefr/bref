import 'package:bref/src/layout.dart';
import 'package:bref/src/note_syntax.dart';
import 'package:bref/src/note_text.dart';
import 'package:bref/src/render.dart';
import 'package:bref/src/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _theme = BrefTheme(
  text: TextStyle(fontSize: 16, color: Color(0xFF000000)),
  monospace: TextStyle(fontFamily: 'monospace'),
  markup: Color(0xFF888888),
  accent: Color(0xFF0000FF),
  muted: Color(0xFF666666),
  codeBackground: Color(0xFFEEEEEE),
  highlight: Color(0xFFFFFF00),
  selection: Color(0x440000FF),
  caret: Color(0xFF000000),
  peers: [Color(0xFFFF0000), Color(0xFF00AA00)],
  tokens: [Color(0xFF000000), Color(0xFF000000), Color(0xFF000000), Color(0xFF000000), Color(0xFF000000)],
  callouts: [Color(0xFF0000FF), Color(0xFF008888), Color(0xFFFF8800), Color(0xFFFF0000), Color(0xFF888888)],
);

/// A canvas that keeps the rectangles and lines it is asked to draw, with the
/// color (as ARGB) they had at the time; everything else is ignored.
class _Drawn implements Canvas {
  final rects = <(Rect, int)>[];
  final rrects = <(RRect, int)>[];
  final lines = <(Offset, Offset, int)>[];

  @override
  void drawRect(Rect rect, Paint paint) => rects.add((rect, paint.color.toARGB32()));

  @override
  void drawRRect(RRect rrect, Paint paint) => rrects.add((rrect, paint.color.toARGB32()));

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) => lines.add((p1, p2, paint.color.toARGB32()));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _DrawnContext extends PaintingContext {
  _DrawnContext(this._drawn) : super(ContainerLayer(), Rect.largest);

  final _Drawn _drawn;

  @override
  Canvas get canvas => _drawn;
}

void main() {
  final layouts = <NoteLayout>[];

  NoteLayout layoutOf(String source) {
    final text = NoteText(source);
    final layout = NoteLayout(text, NoteSyntax(text), theme: _theme, scaler: TextScaler.noScaling, preview: true);
    layouts.add(layout);
    return layout;
  }

  tearDown(() {
    for (final layout in layouts) {
      layout.dispose();
    }
    layouts.clear();
  });

  Widget viewport(NoteLayout layout, NoteMarks marks, {ViewportOffset? offset, EdgeInsets padding = EdgeInsets.zero}) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 200,
            child: NoteViewport(
              offset: offset ?? ViewportOffset.zero(),
              layout: layout,
              marks: marks,
              padding: padding,
            ),
          ),
        ),
      );

  RenderNote renderNote(WidgetTester tester) => tester.renderObject<RenderNote>(find.byType(NoteViewport));

  _Drawn paint(WidgetTester tester) {
    final drawn = _Drawn();
    renderNote(tester).paint(_DrawnContext(drawn), Offset.zero);
    return drawn;
  }

  testWidgets('the padding and the scroll offset move the text in the box', (tester) async {
    final layout = layoutOf('un deux trois');
    final marks = NoteMarks();
    await tester.pumpWidget(viewport(layout, marks, padding: const EdgeInsets.all(8)));
    final plain = renderNote(tester).caretRect(3);
    expect(layout.width, 284);

    await tester.pumpWidget(viewport(layout, marks, padding: const EdgeInsets.fromLTRB(20, 4, 0, 0)));
    final padded = renderNote(tester).caretRect(3);
    expect(renderNote(tester).padding, const EdgeInsets.fromLTRB(20, 4, 0, 0));
    expect(layout.width, 280);
    expect(padded.left - plain.left, 12);
    expect(padded.top - plain.top, -4);

    await tester.pumpWidget(
      viewport(layout, marks, offset: ViewportOffset.fixed(30), padding: const EdgeInsets.fromLTRB(20, 4, 0, 0)),
    );
    expect(renderNote(tester).caretRect(3).top - padded.top, -30);
    expect(renderNote(tester).contentCaretRect(3).top - renderNote(tester).caretRect(3).top, 30);
  });

  testWidgets('the note shows the layout it is given and forgets the one it had', (tester) async {
    final first = layoutOf('un');
    final second = layoutOf('deux\ntrois');
    final marks = NoteMarks();
    await tester.pumpWidget(viewport(first, marks));
    expect(renderNote(tester).offsetAt(const Offset(1000, 2)), lessThan(3));

    await tester.pumpWidget(viewport(second, marks));
    expect(renderNote(tester).offsetAt(const Offset(1000, 2)), 4);
    expect(renderNote(tester).debugNeedsLayout, isFalse);

    first.scaler = const TextScaler.linear(2);
    expect(renderNote(tester).debugNeedsLayout, isFalse);
    second.scaler = const TextScaler.linear(2);
    expect(renderNote(tester).debugNeedsLayout, isTrue);
  });

  testWidgets('only the marks it is given repaint the note', (tester) async {
    final layout = layoutOf('un deux trois');
    final first = NoteMarks();
    final second = NoteMarks()
      ..base = 0
      ..extent = 2;
    await tester.pumpWidget(viewport(layout, first));
    expect(paint(tester).rects, isEmpty);

    await tester.pumpWidget(viewport(layout, second));
    expect(paint(tester).rects.map((r) => r.$2), [_theme.selection.toARGB32()]);

    first.changed();
    expect(renderNote(tester).debugNeedsPaint, isFalse);
    second.changed();
    expect(renderNote(tester).debugNeedsPaint, isTrue);
  });

  testWidgets('a passage with nothing in it colors nothing', (tester) async {
    final layout = layoutOf('un deux trois');
    const empty = Color(0xFFFF00FF);
    final marks = NoteMarks()..passages = const [(from: 3, to: 3, color: empty), (from: 5, to: 4, color: empty)];
    await tester.pumpWidget(viewport(layout, marks));
    expect(paint(tester).rects, isEmpty);

    const filled = Color(0xFF00FFFF);
    marks.passages = const [(from: 3, to: 3, color: empty), (from: 3, to: 5, color: filled)];
    expect(paint(tester).rects.map((r) => r.$2), [filled.toARGB32()]);
  });

  testWidgets('the text being composed is underlined along its boxes', (tester) async {
    final layout = layoutOf('un deux trois\nfin');
    final marks = NoteMarks()..composing = const TextRange(start: 3, end: 7);
    await tester.pumpWidget(viewport(layout, marks));
    final boxes = layout.boxes(0, 3, 7);
    final lines = paint(tester).lines;
    expect(lines, hasLength(boxes.length));
    expect(lines.first.$1, boxes.first.bottomLeft.translate(0, -1));
    expect(lines.first.$2, boxes.first.bottomRight.translate(0, -1));
    expect(lines.first.$3, 0xFF000000);

    marks.composing = const TextRange(start: 14, end: 17);
    final second = paint(tester).lines;
    expect(second, hasLength(layout.boxes(1, 0, 3).length));
    expect(second.first.$1.dy, greaterThan(layout.lineHeight(0)));

    marks.composing = TextRange.empty;
    expect(paint(tester).lines, isEmpty);
  });

  testWidgets('a thematic break is a rule the width of the line, in the color of the markup', (tester) async {
    final layout = layoutOf('un\n\n---\n\nfin');
    await tester.pumpWidget(viewport(layout, NoteMarks()));
    final ornament = layout.view(2).ornaments.single;
    final rules = paint(tester).rects.where((r) => r.$2 == _theme.markup.toARGB32()).toList();
    expect(rules, hasLength(1));
    final (rule, _) = rules.single;
    expect(rule.height, 1);
    expect(rule.width, ornament.rect.width);
    expect(rule.left, ornament.rect.left);
    expect(rule.center.dy, moreOrLessEquals(layout.top(2) + ornament.rect.center.dy, epsilon: 0.01));
  });

  testWidgets('the name over the caret of someone follows the scale of the text', (tester) async {
    final layout = layoutOf('un deux trois');
    final marks = NoteMarks()
      ..peers = const [(sid: 1, name: 'Zoé', base: 3, extent: 3), (sid: 1, name: '', base: 7, extent: 7)];
    await tester.pumpWidget(viewport(layout, marks));
    final color = _theme.peer(1).toARGB32();
    List<RRect> tags() => paint(tester).rrects.where((r) => r.$2 == color).map((r) => r.$1).toList();

    final small = tags();
    expect(small, hasLength(1));
    expect(small.single.left, layout.caretRect(3).left);
    expect(small.single.bottom, lessThanOrEqualTo(layout.caretRect(3).top));
    final carets = paint(tester).rects.where((r) => r.$2 == color).map((r) => r.$1.left);
    expect(carets, [layout.caretRect(3).left, layout.caretRect(7).left]);

    layout.scaler = const TextScaler.linear(2);
    await tester.pump();
    final big = tags();
    expect(big, hasLength(1));
    expect(big.single.width, greaterThan(small.single.width));
    expect(big.single.height, greaterThan(small.single.height));
  });
}
