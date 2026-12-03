import 'package:bref/bref.dart';
import 'package:bref/src/render.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';

import 'editor_test.dart' show Keyboard;

void main() {
  late FakeHub hub;
  late DocSession mine;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(hub.settle);
    await tester.pump();
  }

  Future<void> pumpEditor(WidgetTester tester, String text, {BrefComments? Function(DocSession)? comments}) async {
    hub = FakeHub(text);
    mine = DocSession(hub.connect)..start();
    addTearDown(mine.dispose);
    final c = comments?.call(mine);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrefEditor(session: mine, comments: c, autofocus: true),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  }

  NoteMarks marks(WidgetTester tester) => tester.widget<NoteViewport>(find.byType(NoteViewport)).marks;

  Future<void> key(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    bool control = false,
    bool shift = false,
    bool meta = false,
  }) async {
    if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (meta) await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (meta) await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  testWidgets('Left and Right collapse a selection to its ends instead of moving from its extent', (tester) async {
    await pumpEditor(tester, 'hello world');
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    for (var i = 0; i < 3; i++) {
      await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    }
    expect((marks(tester).start, marks(tester).end), (2, 5));

    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect((marks(tester).base, marks(tester).extent), (2, 2));

    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect((marks(tester).base, marks(tester).extent), (4, 4));
    await finish(tester);
  });

  testWidgets('PageDown and PageUp move the caret by about a screen', (tester) async {
    await pumpEditor(tester, [for (var i = 0; i < 120; i++) 'Line $i'].join('\n'));
    await key(tester, LogicalKeyboardKey.pageDown);
    final first = marks(tester).extent;
    expect(first, greaterThan('Line 0\n'.length * 5));
    await key(tester, LogicalKeyboardKey.pageDown);
    expect(marks(tester).extent, greaterThan(first));

    await key(tester, LogicalKeyboardKey.pageDown, shift: true);
    expect(marks(tester).base, isNot(marks(tester).extent), reason: 'Shift extends the selection');

    await key(tester, LogicalKeyboardKey.pageUp);
    await key(tester, LogicalKeyboardKey.pageUp);
    await key(tester, LogicalKeyboardKey.pageUp);
    await key(tester, LogicalKeyboardKey.pageUp);
    expect(marks(tester).extent, 0);
    await finish(tester);
  });

  testWidgets('Ctrl+Y redoes what Ctrl+Z undid', (tester) async {
    await pumpEditor(tester, 'ab');
    final keyboard = Keyboard(tester);
    await key(tester, LogicalKeyboardKey.end);
    await keyboard.type('c');
    await tester.pump();
    expect(mine.text, 'abc');

    await key(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(mine.text, 'ab');
    await key(tester, LogicalKeyboardKey.keyY, control: true);
    expect(mine.text, 'abc');
    await finish(tester);
  });

  testWidgets('on Apple, Command moves to the row and note ends, and Command+Backspace deletes to the row start', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await pumpEditor(tester, 'first row\nsecond row');
    final keyboard = Keyboard(tester);
    await key(tester, LogicalKeyboardKey.arrowDown, meta: true);
    expect(marks(tester).extent, 20);
    await key(tester, LogicalKeyboardKey.arrowLeft, meta: true);
    expect(marks(tester).extent, 10, reason: 'start of the second row');
    await key(tester, LogicalKeyboardKey.arrowRight, meta: true);
    expect(marks(tester).extent, 20);
    await key(tester, LogicalKeyboardKey.arrowLeft, meta: true, shift: true);
    expect((marks(tester).start, marks(tester).end), (10, 20));

    await key(tester, LogicalKeyboardKey.backspace, meta: true);
    expect(mine.text, 'first row\n');
    await key(tester, LogicalKeyboardKey.arrowUp, meta: true, shift: true);
    expect((marks(tester).start, marks(tester).end), (0, 10));
    await keyboard.type('x');
    await tester.pump();
    expect(mine.text, 'x');
    await finish(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a click on a commented passage opens its thread', (tester) async {
    late BrefComments comments;
    await pumpEditor(tester, 'hello world', comments: (s) => comments = BrefComments(s));
    addTearDown(comments.dispose);
    comments.startDraft(const TextRange(start: 0, end: 5));
    await tester.pump();
    expect(comments.post('nice'), isTrue);
    await settle(tester);
    expect(comments.threads, hasLength(1));
    comments.select(null);
    expect(comments.selected, isNull);

    final render = tester.renderObject<RenderNote>(find.byType(NoteViewport));
    await tester.tapAt(render.localToGlobal(render.caretRect(2).center));
    await tester.pump(const Duration(milliseconds: 500));
    expect(comments.selected, comments.threads.single.id);
    await finish(tester);
  });
}
