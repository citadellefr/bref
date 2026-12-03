import 'dart:async';
import 'dart:ui' as ui;

import 'package:bref/bref.dart';
import 'package:bref/src/blocks.dart';
import 'package:bref/src/handles.dart';
import 'package:bref/src/line_view.dart';
import 'package:bref/src/render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';
import 'package:trame/trame.dart';

/// The platform's keyboard: sends deltas over the text input channel, and
/// keeps the value the platform would hold.
class Keyboard {
  Keyboard(this.tester);

  final WidgetTester tester;
  Map<String, dynamic>? _seen;
  var _value = TextEditingValue.empty;

  TextEditingValue get value {
    final sent = tester.testTextInput.editingState;
    if (!identical(sent, _seen)) {
      _seen = sent;
      _value = TextEditingValue.fromJSON(sent!);
    }
    return _value;
  }

  int get _client {
    final call = tester.testTextInput.log.lastWhere((c) => c.method == 'TextInput.setClient');
    return (call.arguments as List<Object?>)[0]! as int;
  }

  Map<String, dynamic> _deltaJson(String oldText, int start, int end, String text, {int? base, int? extent}) {
    final caret = start + text.length;
    return {
      'oldText': oldText,
      'deltaText': text,
      'deltaStart': start,
      'deltaEnd': end,
      'selectionBase': base ?? caret,
      'selectionExtent': extent ?? caret,
      'selectionAffinity': 'TextAffinity.downstream',
      'selectionIsDirectional': false,
      'composingBase': -1,
      'composingEnd': -1,
    };
  }

  Future<void> sendDeltas(List<Map<String, dynamic>> deltas) async {
    var current = value;
    for (final json in deltas) {
      current = TextEditingDelta.fromJSON(json).apply(current);
    }
    _value = current;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.textInput.name,
      SystemChannels.textInput.codec.encodeMethodCall(
        MethodCall('TextInputClient.updateEditingStateWithDeltas', [
          _client,
          {'deltas': deltas},
        ]),
      ),
      (_) {},
    );
  }

  Future<void> sendValue(TextEditingValue next) async {
    _value = next;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.textInput.name,
      SystemChannels.textInput.codec.encodeMethodCall(
        MethodCall('TextInputClient.updateEditingState', [_client, next.toJSON()]),
      ),
      (_) {},
    );
  }

  Future<void> _send(int start, int end, String text) {
    final old = value;
    return sendDeltas([_deltaJson(old.text, start, end, text)]);
  }

  Future<void> type(String text) {
    final s = value.selection;
    return _send(s.start, s.end, text);
  }

  Future<void> backspace() {
    final s = value.selection;
    return _send(s.isCollapsed ? s.start - 1 : s.start, s.end, '');
  }
}

void main() {
  late FakeHub hub;
  late DocSession mine;
  late DocSession theirs;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(hub.settle);
    await tester.pump();
  }

  Future<void> pumpEditor(WidgetTester tester, String text, {BrefHost? host, Key? key}) async {
    hub = FakeHub(text);
    mine = DocSession(hub.connect)..start();
    theirs = DocSession(hub.connect)..start();
    addTearDown(mine.dispose);
    addTearDown(theirs.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrefEditor(key: key, session: mine, host: host, autofocus: true),
        ),
      ),
    );
    await settle(tester);
    await tester.pump();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  }

  NoteMarks marks(WidgetTester tester) => tester.widget<NoteViewport>(find.byType(NoteViewport)).marks;

  RenderNote note(WidgetTester tester) => tester.renderObject<RenderNote>(find.byType(NoteViewport));

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key, {bool control = false, bool shift = false}) async {
    if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  testWidgets('sends what is typed, and only the lines around the caret to the platform', (tester) async {
    await pumpEditor(tester, 'zero\none\ntwo\nthree');
    final keyboard = Keyboard(tester);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(keyboard.value.text, 'zero\none\ntwo');
    await keyboard.type('Hi ');
    await settle(tester);
    expect(hub.text, 'zero\nHi one\ntwo\nthree');
    expect(theirs.text, hub.text);
    expect(marks(tester).base, 8);
    await keyboard.backspace();
    await settle(tester);
    expect(hub.text, 'zero\nHi one\ntwo\nthree'.replaceFirst('Hi ', 'Hi'));
    await finish(tester);
  });

  testWidgets('signs what it writes', (tester) async {
    await pumpEditor(tester, 'one');
    final keyboard = Keyboard(tester);
    await keyboard.type('Hi\n');
    await settle(tester);
    expect(hub.text, 'Hi\none');
    expect(hub.doc['body']!.text!.ops.first, Op.insert('Hi\n', {'by': mine.id}));
    await finish(tester);
  });

  testWidgets('Enter goes on with a list, and ends it on an empty item', (tester) async {
    await pumpEditor(tester, '- un');
    final keyboard = Keyboard(tester);
    await key(tester, LogicalKeyboardKey.end);
    await keyboard.type('\n');
    await keyboard.type('deux');
    await key(tester, LogicalKeyboardKey.enter);
    await key(tester, LogicalKeyboardKey.enter);
    await settle(tester);
    expect(hub.text, '- un\n- deux\n');
    await finish(tester);
  });

  testWidgets('moves by characters, words and rows, and selects with Shift', (tester) async {
    await pumpEditor(tester, 'Le chat noir\nsuite');
    await key(tester, LogicalKeyboardKey.arrowRight, control: true);
    expect(marks(tester).extent, 2);
    await key(tester, LogicalKeyboardKey.arrowRight, control: true, shift: true);
    expect((marks(tester).base, marks(tester).extent), (2, 7));
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect((marks(tester).base, marks(tester).extent), (7, 7));
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(marks(tester).extent, 18);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(marks(tester).extent, 7);
    await key(tester, LogicalKeyboardKey.end, control: true);
    expect(marks(tester).extent, 18);
    await key(tester, LogicalKeyboardKey.backspace, control: true);
    await settle(tester);
    expect(hub.text, 'Le chat noir\n');
    await key(tester, LogicalKeyboardKey.backspace);
    await settle(tester);
    expect(hub.text, 'Le chat noir');
    await key(tester, LogicalKeyboardKey.keyZ, control: true);
    await settle(tester);
    expect(hub.text, 'Le chat noir\nsuite');
    expect(marks(tester).extent, 18);
    await finish(tester);
  });

  testWidgets('follows the edits of others, and shows where they are', (tester) async {
    await pumpEditor(tester, 'one\ntwo');
    await key(tester, LogicalKeyboardKey.arrowDown);
    theirs
      ..replace(0, 0, '>> ')
      ..select(DocSelection(noteBody, 1, 1));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await settle(tester);
    expect(marks(tester).extent, 7);
    expect(marks(tester).peers, [(sid: 2, name: 'Peer 2', base: 1, extent: 1)]);
    await finish(tester);
  });

  testWidgets('a long note: the caret is kept in view, lines inserted above leave the view still', (tester) async {
    await pumpEditor(
      tester,
      [for (var i = 0; i < 3000; i++) 'Ligne $i, assez longue pour être lue sans peine.'].join('\n'),
    );
    final viewHeight = note(tester).size.height;
    await key(tester, LogicalKeyboardKey.end, control: true);
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    expect(position.pixels, greaterThan(10000));
    var caret = note(tester).caretRect(marks(tester).extent);
    expect(caret.top, inInclusiveRange(0, viewHeight));

    position.jumpTo(position.pixels / 2);
    await tester.pump();
    final at = note(tester).offsetAt(const Offset(100, 200));
    final before = note(tester).caretRect(at).top;
    theirs.replace(0, 0, 'nouvelle\n' * 50);
    await settle(tester);
    caret = note(tester).caretRect(at + 9 * 50);
    expect(caret.top, moreOrLessEquals(before, epsilon: 0.5));
    await finish(tester);
  });

  testWidgets('a click places the caret, a double click selects a word, a drag extends', (tester) async {
    await pumpEditor(tester, 'Le chat noir');
    final render = note(tester);
    Offset at(int offset) => render.localToGlobal(render.caretRect(offset).center);
    final mouse = await tester.startGesture(at(5), kind: PointerDeviceKind.mouse);
    await mouse.up();
    await tester.pump();
    expect((marks(tester).base, marks(tester).extent), (5, 5));
    await mouse.down(at(5), timeStamp: const Duration(milliseconds: 150));
    await mouse.up(timeStamp: const Duration(milliseconds: 200));
    await tester.pump();
    expect((marks(tester).base, marks(tester).extent), (3, 7));
    await mouse.down(at(1), timeStamp: const Duration(seconds: 2));
    await mouse.moveTo(at(10), timeStamp: const Duration(milliseconds: 2100));
    await mouse.up(timeStamp: const Duration(milliseconds: 2200));
    await tester.pump();
    expect((marks(tester).base, marks(tester).extent), (1, 10));
    await finish(tester);
  });

  testWidgets('copies and pastes through the clipboard', (tester) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      if (call.method == 'Clipboard.getData') return {'text': clipboard};
      return null;
    });
    await pumpEditor(tester, 'abc\r');
    await key(tester, LogicalKeyboardKey.keyA, control: true);
    await key(tester, LogicalKeyboardKey.keyC, control: true);
    expect(clipboard, 'abc\r');
    clipboard = 'x\r\ny';
    await key(tester, LogicalKeyboardKey.end, control: true);
    await key(tester, LogicalKeyboardKey.keyV, control: true);
    await tester.pump();
    await settle(tester);
    expect(hub.text, 'abc\rx\ny');
    await finish(tester);
  });

  testWidgets('a long press selects a word, whose ends move with handles', (tester) async {
    await pumpEditor(tester, 'Le chat noir dort');
    final render = note(tester);
    Offset at(int offset) => render.localToGlobal(render.caretRect(offset).center);
    await tester.longPressAt(at(5));
    await tester.pumpAndSettle();
    expect((marks(tester).base, marks(tester).extent), (3, 7));
    final handles = find.descendant(of: find.byType(SelectionHandles), matching: find.byType(Positioned));
    expect(handles, findsNWidgets(2));
    await tester.drag(handles.last, at(15) - at(7));
    await tester.pump();
    expect((marks(tester).start, marks(tester).end), (3, 15));
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.byType(SelectionHandles), findsNothing);
    await finish(tester);
  });

  testWidgets('the lines being edited show their syntax, the others read as they render', (tester) async {
    await pumpEditor(tester, '**gras** fin\n**gras** fin');
    double end(int offset) => note(tester).caretRect(offset).left;
    expect(end(12), greaterThan(end(25)));
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(end(12), lessThan(end(25)));
    expect(end(25) - end(12), moreOrLessEquals(4 * 16, epsilon: 4));
    await finish(tester);
  });

  testWidgets('a callout loses its [!kind] once read as it renders, and code in color is painted', (tester) async {
    await pumpEditor(tester, '> [!tip] Astuce\n> corps\n\n```dart\nfinal a = 1; // x\n```\nfin');
    final written = note(tester).caretRect(15).left;
    await key(tester, LogicalKeyboardKey.end, control: true);
    expect(note(tester).caretRect(15).left, lessThan(written - 4 * 16));
    await finish(tester);
  });

  testWidgets('a table reads as a grid: columns line up, the delimiter row takes no room until the caret is on it', (
    tester,
  ) async {
    await pumpEditor(tester, '| a | bb |\n|---|:-:|\n| ccc | d |\n\nfin');
    await key(tester, LogicalKeyboardKey.end, control: true);
    final render = note(tester);
    final layout = tester.widget<NoteViewport>(find.byType(NoteViewport)).layout;
    double x(int offset) => render.caretRect(offset).left;
    expect(layout.view(2), isA<GridRowView>());
    expect(x(23), moreOrLessEquals(x(2)));
    expect(x(6), greaterThan(x(2) + 3 * 8));
    expect(layout.lineHeight(1), 0);
    expect(layout.lineHeight(0), greaterThan(layout.lineHeight(3)));
    await tester.tapAt(render.localToGlobal(render.caretRect(29).center));
    await tester.pump(kDoubleTapTimeout);
    expect(marks(tester).extent, inInclusiveRange(29, 30));
    expect(layout.view(2), isA<GridRowView>());
    await tester.tapAt(render.localToGlobal(render.caretRect(3).center));
    await tester.pump(kDoubleTapTimeout);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(marks(tester).extent, 12);
    expect(layout.view(1), isA<TextView>());
    expect(layout.lineHeight(1), greaterThan(10));
    await finish(tester);
  });

  testWidgets('Tab and Enter go from cell to cell, and add a row past the end of the table', (tester) async {
    await pumpEditor(tester, '| a | b |\n|---|---|\n| c | d |');
    (int, int) selection() => (marks(tester).start, marks(tester).end);
    await key(tester, LogicalKeyboardKey.tab);
    expect(selection(), (6, 7));
    await key(tester, LogicalKeyboardKey.tab);
    expect(selection(), (22, 23));
    await key(tester, LogicalKeyboardKey.tab);
    await key(tester, LogicalKeyboardKey.tab, shift: true);
    expect(selection(), (22, 23));
    await key(tester, LogicalKeyboardKey.tab, shift: true);
    expect(selection(), (6, 7));
    await key(tester, LogicalKeyboardKey.enter);
    expect(selection(), (26, 27));
    await key(tester, LogicalKeyboardKey.tab);
    await settle(tester);
    expect(hub.text, '| a | b |\n|---|---|\n| c | d |\n|   |   |');
    expect(selection(), (32, 32));
    await key(tester, LogicalKeyboardKey.tab, shift: true);
    expect(selection(), (26, 27));
    await key(tester, LogicalKeyboardKey.enter);
    await key(tester, LogicalKeyboardKey.enter);
    await settle(tester);
    expect(hub.text, '| a | b |\n|---|---|\n| c | d |\n|   |   |\n|   |   |');
    await finish(tester);
  });

  testWidgets('Tab outside a table indents, and Shift+Tab before its first cell stays', (tester) async {
    await pumpEditor(tester, 'texte\n\n| a |\n|---|');
    await key(tester, LogicalKeyboardKey.tab);
    await settle(tester);
    expect(hub.text, '\ttexte\n\n| a |\n|---|');
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.tab, shift: true);
    expect(marks(tester).extent, greaterThanOrEqualTo(8));
    await finish(tester);
  });

  testWidgets('a table wider than the note is narrowed to it, its cells going over lines', (tester) async {
    final wide = 'mot ' * 80;
    await pumpEditor(tester, '| a | b |\n|---|---|\n| $wide| c |\n\nfin');
    await key(tester, LogicalKeyboardKey.end, control: true);
    final layout = tester.widget<NoteViewport>(find.byType(NoteViewport)).layout;
    final row = layout.view(2) as GridRowView;
    expect(row.grid.width, lessThanOrEqualTo(layout.width));
    expect(row.height, greaterThan(layout.view(0).height * 3));
    await finish(tester);
  });

  testWidgets('a click in a line read as it renders lands where its text is written', (tester) async {
    await pumpEditor(tester, '**gras** fin\n[un lien](https://x.fr) ici');
    final render = note(tester);
    final row = render.caretRect(13);
    final left = render.caretRect(0).left;
    await tester.tapAt(render.localToGlobal(Offset(left + 8 * 16 + 4, row.center.dy)), kind: PointerDeviceKind.mouse);
    await tester.pump(kDoubleTapTimeout);
    expect(marks(tester).extent, 13 + 24);
    await finish(tester);
  });

  testWidgets('a click on the box of a task ticks it, and leaves the caret', (tester) async {
    await pumpEditor(tester, '- [ ] à faire\nsuite');
    await key(tester, LogicalKeyboardKey.arrowDown);
    final render = note(tester);
    final row = render.caretRect(0);
    final box = Offset(render.caretRect(0).left + 2 * 16 + 9, row.center.dy);
    await tester.tapAt(render.localToGlobal(box), kind: PointerDeviceKind.mouse);
    await settle(tester);
    expect(hub.text, '- [x] à faire\nsuite');
    expect(marks(tester).extent, 14);
    await tester.pump(kDoubleTapTimeout);
    await tester.tapAt(render.localToGlobal(box), kind: PointerDeviceKind.mouse);
    await settle(tester);
    expect(hub.text, '- [ ] à faire\nsuite');
    await finish(tester);
  });

  testWidgets('a click opens the links of lines read as they render, to where the host goes', (tester) async {
    const line = '[site](https://a.b) [x](javascript:alert(1)) [[Note#Part]] [@A](user:1) [@B](group:2)';
    final host = _Host();
    await pumpEditor(tester, 'first\n$line', host: host);
    final render = note(tester);
    Future<void> click(String text, {bool control = false}) async {
      final at = render.caretRect(6 + line.indexOf(text));
      if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(render.localToGlobal(at.centerLeft + const Offset(3, 0)), kind: PointerDeviceKind.mouse);
      if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump(kDoubleTapTimeout);
    }

    for (final text in ['site', 'Note', '@A']) {
      await click(text);
    }
    expect(host.opened, [Uri.parse('https://a.b'), Uri(path: 'Note', fragment: 'Part'), Uri.parse('user:1')]);
    expect(marks(tester).extent, 0);

    // a link to nowhere the host goes is text: the click places the caret,
    // and the line shows as written
    host.opened.clear();
    await click('@B');
    expect(marks(tester).extent, greaterThan(6));
    await click('x]');
    await click('site');
    expect(host.opened, isEmpty);
    await click('site', control: true);
    expect(host.opened, [Uri.parse('https://a.b')]);
    await finish(tester);
  });

  testWidgets('a trigger typed at the start of a word proposes what the host has', (tester) async {
    await pumpEditor(tester, 'Ask ', host: _Host());
    final keyboard = Keyboard(tester);
    await key(tester, LogicalKeyboardKey.end);
    await keyboard.type('a@');
    await tester.pump();
    expect(find.text('@Alice'), findsNothing);

    await keyboard.backspace();
    await keyboard.backspace();
    await keyboard.type('@');
    await tester.pump();
    expect(find.text('@Alice'), findsOneWidget);
    expect(find.text('@Bob'), findsOneWidget);
    await keyboard.type('b');
    await tester.pump();
    expect(find.text('@Alice'), findsNothing);
    await key(tester, LogicalKeyboardKey.enter);
    await settle(tester);
    expect(hub.text, 'Ask [@Bob](user:2) ');
    expect(find.text('@Bob'), findsNothing);

    await keyboard.type('[[');
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowDown);
    await keyboard.type('\n');
    await settle(tester);
    expect(hub.text, 'Ask [@Bob](user:2) [My \\[draft\\]](<note:draft(2)>) ');

    await keyboard.type('@');
    await tester.pump();
    await key(tester, LogicalKeyboardKey.escape);
    await keyboard.type('\n');
    await settle(tester);
    expect(hub.text, 'Ask [@Bob](user:2) [My \\[draft\\]](<note:draft(2)>) @\n');
    await finish(tester);
  });

  testWidgets('a keyword written after an @ searches what the host mentions under it', (tester) async {
    final host = _Host();
    await pumpEditor(tester, 'See ', host: host);
    final keyboard = Keyboard(tester);
    await key(tester, LogicalKeyboardKey.end);
    await keyboard.type('@');
    await tester.pump();
    expect(find.text('@tasks'), findsOneWidget);
    expect(find.text('@assistant'), findsOneWidget);
    expect(find.text('@Alice'), findsOneWidget);

    await keyboard.type('t');
    await tester.pump();
    expect(find.text('@assistant'), findsNothing);
    await key(tester, LogicalKeyboardKey.enter);
    await settle(tester);
    expect(hub.text, 'See @tasks ');
    expect(find.text('Search in tasks…'), findsOneWidget);
    expect(find.text('@Buy bread'), findsOneWidget);
    expect(find.text('@Call Bob'), findsOneWidget);

    await keyboard.type('zz');
    await tester.pump();
    expect(find.text('No result'), findsOneWidget);
    await keyboard.backspace();
    await keyboard.backspace();
    await keyboard.type('bob');
    await tester.pump();
    expect(find.text('@Buy bread'), findsNothing);
    await key(tester, LogicalKeyboardKey.enter);
    await settle(tester);
    expect(hub.text, 'See [@Call Bob](todo:2) ');
    expect(find.text('@Call Bob'), findsNothing);

    // typed as a keyboard with accents writes it
    await keyboard.type('@');
    await keyboard.type('tâsks ');
    await tester.pump();
    expect(find.text('@Buy bread'), findsOneWidget);
    host.failing = true;
    await keyboard.type('b');
    await tester.pump();
    expect(find.text('The search failed'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a keyword that answers takes the line as its question, and its answer takes its place', (tester) async {
    final host = _Host();
    await pumpEditor(tester, 'Before\n\nAfter', host: host);
    final keyboard = Keyboard(tester);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await keyboard.type('@');
    await keyboard.type('assistant ');
    await tester.pump();
    expect(find.text('Write your question, then Enter'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.enter);
    await settle(tester);
    expect(hub.text, 'Before\n@assistant \n\nAfter');

    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.end);
    await keyboard.type('s');
    await keyboard.type('um it up');
    await tester.pump();
    expect(find.text('Ask'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.enter);
    await tester.pump();
    expect(host.asked, [('sum it up', 'Before\n', '\n\nAfter')]);
    expect(find.text('Thinking…'), findsOneWidget);
    expect(tester.state<BrefEditorState>(find.byType(BrefEditor)).answering, isTrue);

    // the note is held meanwhile, but for the others
    await key(tester, LogicalKeyboardKey.backspace);
    await settle(tester);
    expect(hub.text, 'Before\n@assistant sum it up\n\nAfter');
    theirs.edit(Edit([Change.text('body', Delta()..insert('# '))]));
    await settle(tester);
    host.answers.add(const Answer.step('Reads the note'));
    await tester.pump();
    expect(find.text('Reads the note'), findsOneWidget);
    host.answers.add(const Answer.done('It is short.'));
    await tester.pump();
    await settle(tester);
    expect(hub.text, '# Before\nIt is short.\n\nAfter');
    expect(marks(tester).extent, 9 + 12);
    expect(find.text('Reads the note'), findsNothing);

    // giving up leaves the question as written
    await keyboard.type(' @');
    await keyboard.type('assistant why');
    await tester.pump();
    await key(tester, LogicalKeyboardKey.enter);
    await tester.pump();
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pump();
    expect(host.answers.hasListener, isFalse);
    await keyboard.type('?');
    await settle(tester);
    expect(hub.text, '# Before\nIt is short. @assistant why?\n\nAfter');
    await finish(tester);
  });

  testWidgets('a / proposes the blocks its text names, and writes the one chosen', (tester) async {
    await pumpEditor(tester, '');
    final keyboard = Keyboard(tester);
    await keyboard.type('/');
    await tester.pump();
    expect(find.text('Heading 1'), findsOneWidget);
    expect(find.text('Table'), findsOneWidget);
    await keyboard.type('tab');
    await tester.pump();
    expect(find.text('Heading 1'), findsNothing);
    await key(tester, LogicalKeyboardKey.enter);
    await settle(tester);
    expect(hub.text, '| Column 1 | Column 2 |\n| --- | --- |\n|  |  |');
    expect((marks(tester).start, marks(tester).end), (2, 10));
    expect(find.text('Table'), findsNothing);
    await finish(tester);
  });

  testWidgets('a block is written apart from the text around it, a line starts where it is asked', (tester) async {
    await pumpEditor(tester, 'Sales\nNext');
    final keyboard = Keyboard(tester);
    await key(tester, LogicalKeyboardKey.end);
    await keyboard.type(' ');
    await keyboard.type('/');
    await keyboard.type('pie ch');
    await tester.pump();
    expect(find.text('Pie chart'), findsOneWidget);
    expect(find.text('Bar chart'), findsNothing);
    await key(tester, LogicalKeyboardKey.enter);
    await settle(tester);
    const chart =
        '```chart\ntype: pie\ntitle: Title\n| Category | Series 1 |\n| --- | --- |\n| A | 3 |\n| B | 4 |\n| C | 6 |\n```';
    expect(hub.text, 'Sales \n\n$chart\n\nNext');
    expect((marks(tester).start, marks(tester).end), (34, 39));

    await key(tester, LogicalKeyboardKey.end, control: true);
    await keyboard.type(' ');
    await keyboard.type('/');
    await keyboard.type('head');
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.enter);
    await settle(tester);
    expect(hub.text, endsWith('```\n\nNext \n## '));
    await finish(tester);
  });

  testWidgets('a / inside a word, in code or that names no block stays a /', (tester) async {
    await pumpEditor(tester, 'and\n```\ncode\n```');
    final keyboard = Keyboard(tester);
    await key(tester, LogicalKeyboardKey.end);
    await keyboard.type('/');
    await tester.pump();
    expect(find.text('Table'), findsNothing);
    await keyboard.type(' ');
    await keyboard.type('/');
    await tester.pump();
    expect(find.text('Table'), findsOneWidget);
    await keyboard.type('zz');
    await tester.pump();
    expect(find.text('Table'), findsNothing);
    await keyboard.type(' ');
    await keyboard.type('/');
    await tester.pump();
    await key(tester, LogicalKeyboardKey.escape);
    expect(find.text('Table'), findsNothing);
    await keyboard.type('\n');
    await settle(tester);
    expect(hub.text, startsWith('and/ /zz /\n'));

    await key(tester, LogicalKeyboardKey.end, control: true);
    await key(tester, LogicalKeyboardKey.arrowUp);
    await keyboard.type(' ');
    await keyboard.type('/');
    await tester.pump();
    expect(find.text('Table'), findsNothing);
    await finish(tester);
  });

  test('blocks are named on any keyboard, by the start of their words', () {
    const all = [Block('Liste à puces', Icons.list, '- '), Block('Liste numérotée', Icons.list, '1. ')];
    expect([for (final b in blocksNamed(all, 'LIS')) b.before], ['- ', '1. ']);
    expect([for (final b in blocksNamed(all, 'numero')) b.before], ['1. ']);
    expect([for (final b in blocksNamed(all, 'a pu')) b.before], ['- ']);
    expect(blocksNamed(all, 'uces'), isEmpty);
  });

  testWidgets('lines read as they render show the pictures and labels of the host', (tester) async {
    final host = _Host();
    host.picture = (await tester.runAsync(() => _png(200, 100)))!;
    await pumpEditor(tester, 'first\n![chart](drive:9) [@A](user:1) [@B](user:2)\nlast', host: host);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    final render = note(tester);
    final layout = tester.widget<NoteViewport>(find.byType(NoteViewport)).layout;
    expect(
      render.caretRect(layout.text.lineStart(2)).top - render.caretRect(layout.text.lineStart(1)).top,
      greaterThan(100),
    );
    expect(
      (layout.view(1) as TextView).painter.plainText,
      endsWith(' ${String.fromCharCode(Icons.person.codePoint)}\u2009Alice Martin @B'),
    );
    await finish(tester);
  });

  testWidgets('a link pointed at shows the card of the host, which leaves with the pointer', (tester) async {
    final host = _Host();
    await pumpEditor(tester, 'first\nask [@A](user:1) today', host: host);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    final render = note(tester);
    final layout = tester.widget<NoteViewport>(find.byType(NoteViewport)).layout;
    final on = render.localToGlobal(render.caretRect(layout.text.lineStart(1) + 5).center + const Offset(12, 0));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(on);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('card of user:1'), findsOneWidget);
    await mouse.moveTo(render.localToGlobal(render.caretRect(1).center));
    await tester.pump();
    expect(find.text('card of user:1'), findsNothing);

    await tester.tapAt(on);
    await tester.pump();
    expect(find.text('card of user:1'), findsOneWidget);
    expect(host.opened, isEmpty);
    await finish(tester);
  });

  testWidgets('a picture uploads to the host, and lands on a line of its own where the caret was', (tester) async {
    final host = _Host();
    final editor = GlobalKey<BrefEditorState>();
    await pumpEditor(tester, 'one two', host: host, key: editor);
    await key(tester, LogicalKeyboardKey.arrowRight, control: true);
    final done = editor.currentState!.insertPicture(Uint8List(4), 'my chart.png', 'image/png');
    theirs.replace(0, 0, '>> ');
    await settle(tester);
    host.uploaded.complete(Uri.parse('drive:9'));
    await tester.pump();
    await done;
    await settle(tester);
    expect(hub.text, '>> one\n![my chart](drive:9)\n two');
    expect(host.uploads, [('my chart.png', 'image/png', 4)]);
    await finish(tester);
  });

  testWidgets('shows the whole note as written when asked to', (tester) async {
    hub = FakeHub('**gras** fin\n**gras** fin');
    mine = DocSession(hub.connect)..start();
    addTearDown(mine.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BrefEditor(session: mine, autofocus: true, preview: false)),
      ),
    );
    await settle(tester);
    expect(note(tester).caretRect(12).left, note(tester).caretRect(25).left);
    await finish(tester);
  });

  testWidgets('external session.undo, session.redo and restoreText reposition caret and publish selection', (
    tester,
  ) async {
    await pumpEditor(tester, 'hello world');
    final keyboard = Keyboard(tester);
    await key(tester, LogicalKeyboardKey.end);
    await keyboard.type('!');
    await settle(tester);
    expect(hub.text, 'hello world!');

    await key(tester, LogicalKeyboardKey.home);
    expect(marks(tester).extent, 0);

    mine.undo();
    await tester.pump(const Duration(milliseconds: 100));
    await settle(tester);
    expect(hub.text, 'hello world');
    expect((marks(tester).base, marks(tester).extent), (11, 11));
    expect(theirs.peers.single.selection, const DocSelection.collapsed(noteBody, 11));

    await key(tester, LogicalKeyboardKey.home);
    expect(marks(tester).extent, 0);

    mine.redo();
    await tester.pump(const Duration(milliseconds: 100));
    await settle(tester);
    expect(hub.text, 'hello world!');
    expect((marks(tester).base, marks(tester).extent), (12, 12));
    expect(theirs.peers.single.selection, const DocSelection.collapsed(noteBody, 12));

    await key(tester, LogicalKeyboardKey.home);
    expect(marks(tester).extent, 0);

    mine.restoreText('hello bref!');
    await tester.pump(const Duration(milliseconds: 100));
    await settle(tester);
    expect(hub.text, 'hello bref!');
    expect((marks(tester).base, marks(tester).extent), (10, 10));
    expect(theirs.peers.single.selection, const DocSelection.collapsed(noteBody, 10));

    // Remote edit still shifts the caret without jumping to the remote change
    theirs.replace(0, 0, '>> ');
    await settle(tester);
    expect((marks(tester).base, marks(tester).extent), (13, 13));
    await finish(tester);
  });

  testWidgets('cut deletes synchronously before Clipboard.setData completes', (tester) async {
    String? copied;
    var pending = Completer<void>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        await pending.future;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await pumpEditor(tester, 'alpha beta gamma');
    await key(tester, LogicalKeyboardKey.arrowRight, control: true);
    await key(tester, LogicalKeyboardKey.arrowRight, control: true, shift: true);
    expect((marks(tester).start, marks(tester).end), (5, 10));

    await key(tester, LogicalKeyboardKey.keyX, control: true);
    await settle(tester);
    expect(copied, ' beta');
    expect(hub.text, 'alpha gamma');
    expect((marks(tester).base, marks(tester).extent), (5, 5));

    // Moving the caret and receiving a remote edit during await must not delete anything else
    await key(tester, LogicalKeyboardKey.end);
    theirs.replace(0, 0, '>> ');
    await settle(tester);
    pending.complete();
    await tester.pump();
    await settle(tester);
    expect(hub.text, '>> alpha gamma');

    // Disposing the editor during await must not throw or corrupt state
    pending = Completer<void>();
    await key(tester, LogicalKeyboardKey.home);
    await key(tester, LogicalKeyboardKey.arrowRight, control: true, shift: true);
    await key(tester, LogicalKeyboardKey.keyX, control: true);
    await settle(tester);
    expect(copied, '>>');
    expect(hub.text, ' alpha gamma');
    await finish(tester);
    pending.complete();
    await tester.pump();
    expect(hub.text, ' alpha gamma');
  });

  testWidgets('Ctrl+A on a long note bounds the IME window and preserves typing, Backspace, Delete, Copy and Cut', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final long = '${'a' * 3999}😀${'b' * 6000}';
    await pumpEditor(tester, long);
    final keyboard = Keyboard(tester);

    await key(tester, LogicalKeyboardKey.keyA, control: true);
    expect((marks(tester).start, marks(tester).end), (0, long.length));
    expect(keyboard.value.text.length, lessThanOrEqualTo(4000));
    expect(keyboard.value.text.length, 3999, reason: 'does not split UTF-16 surrogate pair at window end');
    expect(keyboard.value.selection, const TextSelection(baseOffset: 0, extentOffset: 3999));

    // Platform echoing back the truncated selection must not shrink document selection
    await keyboard.sendDeltas([
      {
        'oldText': keyboard.value.text,
        'deltaText': '',
        'deltaStart': -1,
        'deltaEnd': -1,
        'selectionBase': 0,
        'selectionExtent': 3999,
        'selectionAffinity': 'TextAffinity.upstream',
        'selectionIsDirectional': true,
        'composingBase': -1,
        'composingEnd': -1,
      },
    ]);
    await tester.pump();
    expect((marks(tester).start, marks(tester).end), (0, long.length));

    // Copy copies full text
    await key(tester, LogicalKeyboardKey.keyC, control: true);
    expect(copied, long);

    // IME typing replaces full note
    await keyboard.type('Z');
    await settle(tester);
    expect(hub.text, 'Z');

    // Undo, Ctrl+A, IME Backspace clears full note
    mine.undo();
    await settle(tester);
    expect(hub.text, long);
    await key(tester, LogicalKeyboardKey.keyA, control: true);
    await keyboard.backspace();
    await settle(tester);
    expect(hub.text, '');

    // Undo, Ctrl+A, Delete key clears full note
    mine.undo();
    await settle(tester);
    await key(tester, LogicalKeyboardKey.keyA, control: true);
    await key(tester, LogicalKeyboardKey.delete);
    await settle(tester);
    expect(hub.text, '');

    // Undo, Ctrl+A, Cut copies and clears full note
    mine.undo();
    await settle(tester);
    copied = null;
    await key(tester, LogicalKeyboardKey.keyA, control: true);
    await key(tester, LogicalKeyboardKey.keyX, control: true);
    await settle(tester);
    expect(copied, long);
    expect(hub.text, '');
    await finish(tester);
  });

  testWidgets('multi-delta batch with newline updates platform state and applies following deltas', (tester) async {
    await pumpEditor(tester, '- un');
    final keyboard = Keyboard(tester);
    await key(tester, LogicalKeyboardKey.end);
    expect(keyboard.value.text, '- un');

    await keyboard.sendDeltas([keyboard._deltaJson('- un', 4, 4, '\n'), keyboard._deltaJson('- un\n', 5, 5, 'deux')]);
    await settle(tester);
    expect(hub.text, '- un\n- deux');
    expect((marks(tester).base, marks(tester).extent), (11, 11));
    expect(keyboard.value.text, '- un\n- deux');
    expect(keyboard.value.selection, const TextSelection.collapsed(offset: 11));

    // Plain multi-delta batch with newline between text insertions
    await key(tester, LogicalKeyboardKey.keyA, control: true);
    await keyboard.type('a');
    await settle(tester);
    await keyboard.sendDeltas([
      keyboard._deltaJson('a', 1, 1, 'b'),
      keyboard._deltaJson('ab', 2, 2, '\n'),
      keyboard._deltaJson('ab\n', 3, 3, 'c'),
    ]);
    await settle(tester);
    expect(hub.text, 'ab\nc');
    expect((marks(tester).base, marks(tester).extent), (4, 4));
    await finish(tester);
  });

  testWidgets('updateEditingValue handles non-delta platform updates', (tester) async {
    await pumpEditor(tester, 'hello');
    final keyboard = Keyboard(tester);
    await key(tester, LogicalKeyboardKey.end);

    await keyboard.sendValue(const TextEditingValue(text: 'hello!', selection: TextSelection.collapsed(offset: 6)));
    await settle(tester);
    expect(hub.text, 'hello!');
    expect(marks(tester).extent, 6);

    await keyboard.sendValue(const TextEditingValue(text: 'hell!', selection: TextSelection.collapsed(offset: 4)));
    await settle(tester);
    expect(hub.text, 'hell!');
    expect(marks(tester).extent, 4);

    await keyboard.sendValue(const TextEditingValue(text: 'help!', selection: TextSelection.collapsed(offset: 4)));
    await settle(tester);
    expect(hub.text, 'help!');

    await keyboard.sendValue(
      const TextEditingValue(text: 'help!', selection: TextSelection(baseOffset: 1, extentOffset: 3)),
    );
    await tester.pump();
    expect((marks(tester).base, marks(tester).extent), (1, 3));

    // Surrogate replacement does not split UTF-16 pair
    await keyboard.sendValue(const TextEditingValue(text: '😀', selection: TextSelection.collapsed(offset: 2)));
    await settle(tester);
    expect(hub.text, '😀');
    await keyboard.sendValue(const TextEditingValue(text: '😁', selection: TextSelection.collapsed(offset: 2)));
    await settle(tester);
    expect(hub.text, '😁');

    // Non-delta replacement over a Ctrl+A truncated long note replaces full text
    final long = 'a' * 5000;
    mine.restoreText(long);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.keyA, control: true);
    await keyboard.sendValue(const TextEditingValue(text: 'a', selection: TextSelection.collapsed(offset: 1)));
    await settle(tester);
    expect(hub.text, 'a');
    await finish(tester);
  });

  testWidgets('synchronous exception in Command.answer resets asking state without locking editor', (tester) async {
    final host = _Host()..throwOnAnswer = true;
    final editor = GlobalKey<BrefEditorState>();
    await pumpEditor(tester, '', host: host, key: editor);
    final keyboard = Keyboard(tester);

    await keyboard.type('@');
    await keyboard.type('assistant hello');
    await tester.pump();
    expect(find.text('Ask'), findsOneWidget);

    await key(tester, LogicalKeyboardKey.enter);
    await tester.pump();
    expect(editor.currentState!.answering, isFalse);
    expect(find.text('Thinking…'), findsNothing);

    await keyboard.type('?');
    await settle(tester);
    expect(hub.text, '@assistant hello?');
    await finish(tester);
  });

  testWidgets('didUpdateWidget reconciles session, focusNode and theme reset to null', (tester) async {
    final hub1 = FakeHub('first note text');
    final hub2 = FakeHub('second note text');
    final s1 = DocSession(hub1.connect)..start();
    final s2 = DocSession(hub2.connect)..start();
    final f1 = FocusNode();
    final f2 = FocusNode();
    addTearDown(s1.dispose);
    addTearDown(s2.dispose);
    addTearDown(f1.dispose);
    addTearDown(f2.dispose);

    late BrefTheme ambient;
    var session = s1;
    var focus = f1;
    var useCustomTheme = true;
    late StateSetter rebuild;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              ambient = BrefTheme.of(context);
              final custom = BrefTheme(
                text: ambient.text.copyWith(fontSize: 28),
                monospace: ambient.monospace,
                markup: ambient.markup,
                accent: Colors.purple,
                muted: ambient.muted,
                codeBackground: ambient.codeBackground,
                highlight: ambient.highlight,
                selection: ambient.selection,
                caret: Colors.purple,
                peers: ambient.peers,
                tokens: ambient.tokens,
                callouts: ambient.callouts,
              );
              return BrefEditor(session: session, focusNode: focus, theme: useCustomTheme ? custom : null);
            },
          ),
        ),
      ),
    );
    await tester.runAsync(hub1.settle);
    await tester.runAsync(hub2.settle);
    await tester.pump();

    // Move caret into s1 while focused on f1
    f1.requestFocus();
    await tester.pump();
    expect(marks(tester).caret, isTrue);
    await key(tester, LogicalKeyboardKey.end);
    expect(marks(tester).extent, 15);
    expect(tester.widget<NoteViewport>(find.byType(NoteViewport)).layout.theme.caret, Colors.purple);

    // Swap session: _marks resets to 0 and edits apply to the new session
    rebuild(() => session = s2);
    await tester.pump();
    expect((marks(tester).base, marks(tester).extent), (0, 0));
    await Keyboard(tester).type('X');
    await tester.runAsync(hub2.settle);
    await tester.pump();
    expect(hub2.text, 'Xsecond note text');
    expect(hub1.text, 'first note text');

    // Swap focusNode to unfocused f2: _focusChanged reconciles caret off and detaches f1
    rebuild(() => focus = f2);
    await tester.pump();
    expect(marks(tester).caret, isFalse);
    f2.requestFocus();
    await tester.pump();
    expect(marks(tester).caret, isTrue);

    // Swap theme to null on the same BrefEditorState: layout reverts to BrefTheme.of(context)
    rebuild(() => useCustomTheme = false);
    await tester.pump();
    expect(tester.widget<NoteViewport>(find.byType(NoteViewport)).layout.theme.caret, ambient.caret);
    expect(tester.widget<NoteViewport>(find.byType(NoteViewport)).layout.theme.text.fontSize, ambient.text.fontSize);

    await finish(tester);
  });

  testWidgets('mention menu closes when its anchor scrolls out of the viewport', (tester) async {
    final text = [for (var i = 0; i < 120; i++) 'Line $i'].join('\n');
    await pumpEditor(tester, text, host: _Host());
    final keyboard = Keyboard(tester);
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;

    // @ menu on line 0 closes when scrolled past the top edge
    await key(tester, LogicalKeyboardKey.end);
    await keyboard.type(' ');
    await keyboard.type('@');
    await tester.pump();
    expect(find.text('@Alice'), findsOneWidget);

    position.jumpTo(5);
    await tester.pump();
    expect(find.text('@Alice'), findsOneWidget, reason: 'anchor still visible');

    position.jumpTo(400);
    await tester.pump();
    expect(find.text('@Alice'), findsNothing);

    // / menu on the last line closes when scrolled past the bottom edge
    await key(tester, LogicalKeyboardKey.end, control: true);
    await keyboard.type(' ');
    await keyboard.type('/');
    await tester.pump();
    expect(find.text('Table'), findsOneWidget);

    position.jumpTo(0);
    await tester.pump();
    expect(find.text('Table'), findsNothing);
    await finish(tester);
  });

  testWidgets('dragging a selection handle hides context menu and auto-scrolls near viewport edges', (tester) async {
    final text = [for (var i = 0; i < 120; i++) 'word$i alpha beta'].join('\n');
    await pumpEditor(tester, text);
    final render = note(tester);
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;

    await tester.longPressAt(render.localToGlobal(render.caretRect(2).center));
    await tester.pumpAndSettle();
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    final handles = find.descendant(of: find.byType(SelectionHandles), matching: find.byType(Positioned));
    expect(handles, findsNWidgets(2));

    // Starting handle drag immediately dismisses context menu
    final down = await tester.startGesture(tester.getCenter(handles.last));
    await tester.pump();
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);

    // Dragging right handle near bottom edge auto-scrolls down and extends selection
    final nearBottom = render.localToGlobal(Offset(80, render.size.height - 8));
    await down.moveTo(nearBottom);
    await tester.pump();
    final scrollBeforeDown = position.pixels;
    final endBeforeDown = marks(tester).end;
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(position.pixels, greaterThan(scrollBeforeDown));
    expect(marks(tester).end, greaterThan(endBeforeDown));
    await down.up();
    await tester.pump();

    // Auto-scroll stops once released
    final afterRelease = position.pixels;
    await tester.pump(const Duration(milliseconds: 100));
    expect(position.pixels, afterRelease);

    // Scroll to middle, long press a visible word, drag left handle near top edge to auto-scroll up
    position.jumpTo(600);
    await tester.pump();
    final midOffset = render.offsetAt(const Offset(60, 200));
    await tester.longPressAt(render.localToGlobal(render.caretRect(midOffset).center));
    await tester.pumpAndSettle();
    final up = await tester.startGesture(tester.getCenter(handles.first));
    await tester.pump();
    await up.moveTo(render.localToGlobal(const Offset(80, 6)));
    await tester.pump();
    final scrollBeforeUp = position.pixels;
    final startBeforeUp = marks(tester).start;
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(position.pixels, lessThan(scrollBeforeUp));
    expect(marks(tester).start, lessThan(startBeforeUp));
    await up.up();
    await tester.pump();
    await finish(tester);
  });

  testWidgets('peer caret on hidden table delimiter or figure line paints no tag', (tester) async {
    Future<({List<RRect> tags, List<Rect> carets})> paintPeer(RenderNote render, Color peerColor) async {
      final recorder = ui.PictureRecorder();
      final spy = _SpyCanvas(Canvas(recorder));
      render.paint(_RecordingPaintingContext(spy), Offset.zero);
      recorder.endRecording().dispose();
      final argb = peerColor.toARGB32();
      return (
        tags: [
          for (final (r, c) in spy.rrects)
            if (c.toARGB32() == argb) r,
        ],
        carets: [
          for (final (r, c) in spy.rects)
            if (c.toARGB32() == argb) r,
        ],
      );
    }

    // Hidden GridRowView delimiter line
    await pumpEditor(tester, '| a | b |\n|---|---|\n| c | d |\n\nfin');
    await key(tester, LogicalKeyboardKey.end, control: true);
    final render = note(tester);
    final layout = tester.widget<NoteViewport>(find.byType(NoteViewport)).layout;
    expect(layout.caretRect(12).isEmpty, isTrue);

    theirs.select(const DocSelection.collapsed(noteBody, 12));
    await tester.pump(const Duration(milliseconds: 100));
    await settle(tester);
    final peer = marks(tester).peers.single;
    final peerColor = layout.theme.peer(peer.sid);
    expect(peer.extent, 12);

    var painted = await paintPeer(render, peerColor);
    expect(painted.tags, isEmpty);
    expect(painted.carets, isEmpty);

    // Moving peer to visible line paints both caret and name tag
    theirs.select(const DocSelection.collapsed(noteBody, 2));
    await tester.pump(const Duration(milliseconds: 100));
    await settle(tester);
    expect(marks(tester).peers.single.extent, 2);
    painted = await paintPeer(render, peerColor);
    expect(painted.tags, hasLength(1));
    expect(painted.carets, hasLength(1));
    await finish(tester);

    // Hidden FigureView line inside a chart block
    const chartDoc = '```chart\ntype: bar\n| A | B |\n|---|---|\n| x | 1 |\n```\n\nfin';
    await pumpEditor(tester, chartDoc);
    await key(tester, LogicalKeyboardKey.end, control: true);
    final chartRender = note(tester);
    final chartLayout = tester.widget<NoteViewport>(find.byType(NoteViewport)).layout;
    final hiddenOffset = chartLayout.text.lineStart(2);
    expect(chartLayout.view(2), isA<FigureView>());
    expect(chartLayout.caretRect(hiddenOffset).isEmpty, isTrue);

    theirs.select(DocSelection.collapsed(noteBody, hiddenOffset));
    await tester.pump(const Duration(milliseconds: 100));
    await settle(tester);
    final chartPeer = marks(tester).peers.single;
    final chartPeerColor = chartLayout.theme.peer(chartPeer.sid);

    painted = await paintPeer(chartRender, chartPeerColor);
    expect(painted.tags, isEmpty);
    expect(painted.carets, isEmpty);

    theirs.select(const DocSelection.collapsed(noteBody, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await settle(tester);
    painted = await paintPeer(chartRender, chartPeerColor);
    expect(painted.tags, hasLength(1));
    expect(painted.carets, hasLength(1));
    await finish(tester);
  });
}

class _RecordingPaintingContext extends PaintingContext {
  _RecordingPaintingContext(this.canvas) : super(ContainerLayer(), const Rect.fromLTWH(0, 0, 1000, 1000));

  @override
  final Canvas canvas;
}

class _SpyCanvas implements Canvas {
  _SpyCanvas(this._inner);

  final Canvas _inner;
  final rrects = <(RRect, Color)>[];
  final rects = <(Rect, Color)>[];

  @override
  void drawRRect(RRect rrect, Paint paint) {
    rrects.add((rrect, paint.color));
    _inner.drawRRect(rrect, paint);
  }

  @override
  void drawRect(Rect rect, Paint paint) {
    rects.add((rect, paint.color));
    _inner.drawRect(rect, paint);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A picture of [width] by [height] pixels, as a PNG.
Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Paint()..color = Colors.teal);
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

class _Host extends BrefHost {
  final opened = <Uri>[];
  Uint8List? picture;
  final uploaded = Completer<Uri>();
  final uploads = <(String, String, int)>[];

  @override
  Set<String> get schemes => const {'user', 'drive'};

  @override
  void open(Uri uri) => opened.add(uri);

  @override
  ImageProvider? image(Uri uri) => uri.toString() == 'drive:9' && picture != null ? MemoryImage(picture!) : null;

  @override
  Future<LinkLabel?> describe(Uri uri) async =>
      uri.toString() == 'user:1' ? const LinkLabel('Alice Martin', icon: Icons.person) : null;

  @override
  Widget? preview(Uri uri) => uri.scheme == 'user' ? Text('card of $uri') : null;

  @override
  Future<Uri> upload(Uint8List bytes, String name, String type) {
    uploads.add((name, type, bytes.length));
    return uploaded.future;
  }

  var failing = false;
  var throwOnAnswer = false;
  final asked = <(String, String, String)>[];
  var answers = StreamController<Answer>();

  @override
  List<Command> get commands => [
    Command(
      'tasks',
      icon: Icons.task_alt,
      search: (query) async {
        if (failing) throw StateError('down');
        return [
          for (final (i, title) in ['Buy bread', 'Call Bob'].indexed)
            if (title.toLowerCase().contains(query)) Mention('@$title', Uri.parse('todo:${i + 1}'), detail: 'Today'),
        ];
      },
    ),
    Command(
      'assistant',
      answer: (question, {required before, required after}) {
        if (throwOnAnswer) throw StateError('sync failure');
        asked.add((question, before, after));
        unawaited(answers.close());
        return (answers = StreamController<Answer>()).stream;
      },
    ),
  ];

  @override
  Map<String, MentionSource> get mentions => {
    '@': (query) async => [
      for (final (i, name) in ['Alice', 'Bob'].indexed)
        if (name.toLowerCase().startsWith(query)) Mention('@$name', Uri.parse('user:${i + 1}')),
    ],
    '[[': (query) async => [Mention('Plan', Uri.parse('note:1')), Mention('My [draft]', Uri.parse('note:draft(2)'))],
  };
}
