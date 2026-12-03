import 'package:bref/bref.dart';
import 'package:bref/src/render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';
import 'package:trame/trame.dart';

void main() {
  late FakeHub hub;
  late DocSession mine;
  late DocSession theirs;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(hub.settle);
    await tester.pump();
  }

  Future<void> pumpEditor(
    WidgetTester tester,
    String text, {
    BrefHost? host,
    BrefComments? Function(DocSession)? comments,
    BrefFollow? follow,
  }) async {
    hub = FakeHub(text);
    mine = DocSession(hub.connect)..start();
    theirs = DocSession(hub.connect)..start();
    addTearDown(mine.dispose);
    addTearDown(theirs.dispose);
    final c = comments?.call(mine);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrefEditor(session: mine, host: host, comments: c, follow: follow, autofocus: true),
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

  RenderNote note(WidgetTester tester) => tester.renderObject<RenderNote>(find.byType(NoteViewport));

  Offset at(WidgetTester tester, int offset) => note(tester).localToGlobal(note(tester).caretRect(offset).center);

  (int, int) selection(WidgetTester tester) => (marks(tester).start, marks(tester).end);

  testWidgets(
    'a right click selects the word under an unselected spot, keeps a selection it lands in, and opens the menu',
    (tester) async {
      await pumpEditor(tester, 'Le chat noir dort');
      final mouse = await tester.startGesture(
        at(tester, 5),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await mouse.up();
      await tester.pumpAndSettle();
      expect(marks(tester).base, 5, reason: 'the caret goes where the click is');
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);

      await tester.longPressAt(at(tester, 5));
      await tester.pumpAndSettle();
      expect(selection(tester), (3, 7));
      final again = await tester.startGesture(
        at(tester, 5),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await again.up();
      await tester.pumpAndSettle();
      expect(selection(tester), (3, 7));
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
      await finish(tester);
    },
  );

  testWidgets('the menu selects all, and proposes to comment a selection when the note has comments', (tester) async {
    late BrefComments comments;
    await pumpEditor(tester, 'Le chat noir dort', comments: (s) => comments = BrefComments(s));
    addTearDown(comments.dispose);

    await tester.longPressAt(at(tester, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comment'));
    await tester.pumpAndSettle();
    expect(comments.draft, const TextRange(start: 3, end: 7));
    comments.cancelDraft();

    await tester.longPressAt(at(tester, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(selection(tester), (0, 'Le chat noir dort'.length));
    await finish(tester);
  });

  testWidgets('Shift+click extends the selection from the caret', (tester) async {
    await pumpEditor(tester, 'Le chat noir dort');
    final mouse = await tester.startGesture(at(tester, 3), kind: PointerDeviceKind.mouse);
    await mouse.up();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final shifted = await tester.startGesture(at(tester, 12), kind: PointerDeviceKind.mouse);
    await shifted.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(selection(tester), (3, 12));
    expect(marks(tester).base, 3);
    await finish(tester);
  });

  testWidgets('a drag after a double click goes on by words, after a triple click by lines, in both directions', (
    tester,
  ) async {
    await pumpEditor(tester, 'one two three\nfour five six\nseven eight');
    Future<TestGesture> click(int offset, int times, Duration from) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      for (var i = 0; i < times; i++) {
        final t = from + Duration(milliseconds: 100 * i);
        if (i == times - 1) {
          await mouse.down(at(tester, offset), timeStamp: t);
        } else {
          await mouse.down(at(tester, offset), timeStamp: t);
          await mouse.up(timeStamp: t + const Duration(milliseconds: 50));
        }
      }
      return mouse;
    }

    var mouse = await click(16, 2, Duration.zero);
    await mouse.moveTo(at(tester, 21), timeStamp: const Duration(milliseconds: 300));
    await mouse.up(timeStamp: const Duration(milliseconds: 400));
    await tester.pump();
    expect(selection(tester), (14, 23), reason: 'whole words, forward');

    mouse = await click(16, 2, const Duration(seconds: 5));
    await mouse.moveTo(at(tester, 5), timeStamp: const Duration(seconds: 5, milliseconds: 300));
    await mouse.up(timeStamp: const Duration(seconds: 5, milliseconds: 400));
    await tester.pump();
    expect(selection(tester), (4, 18), reason: 'whole words, backward');

    mouse = await click(16, 3, const Duration(seconds: 10));
    await mouse.moveTo(at(tester, 31), timeStamp: const Duration(seconds: 10, milliseconds: 400));
    await mouse.up(timeStamp: const Duration(seconds: 10, milliseconds: 500));
    await tester.pump();
    expect(selection(tester), (14, 39), reason: 'whole lines, forward');

    mouse = await click(16, 3, const Duration(seconds: 15));
    await mouse.moveTo(at(tester, 3), timeStamp: const Duration(seconds: 15, milliseconds: 400));
    await mouse.up(timeStamp: const Duration(seconds: 15, milliseconds: 500));
    await tester.pump();
    expect(selection(tester), (0, 28), reason: 'whole lines, backward');
    await finish(tester);
  });

  testWidgets('a long press then a move goes on selecting by words', (tester) async {
    await pumpEditor(tester, 'Le chat noir dort');
    final finger = await tester.startGesture(at(tester, 5));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(selection(tester), (3, 7));
    await finger.moveTo(at(tester, 15));
    await tester.pump();
    expect(selection(tester), (3, 17));
    await finger.up();
    await tester.pumpAndSettle();
    await finish(tester);
  });

  testWidgets('a mouse drag past the bottom of the note scrolls it while it selects', (tester) async {
    await pumpEditor(tester, [for (var i = 0; i < 120; i++) 'word$i alpha'].join('\n'));
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    final render = note(tester);
    final mouse = await tester.startGesture(at(tester, 2), kind: PointerDeviceKind.mouse);
    await mouse.moveTo(render.localToGlobal(Offset(80, render.size.height + 60)));
    await tester.pump();
    final before = marks(tester).end;
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(position.pixels, greaterThan(0));
    expect(marks(tester).end, greaterThan(before));

    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    final top = position.pixels;
    await mouse.moveTo(render.localToGlobal(const Offset(80, -40)));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(position.pixels, lessThan(top));
    await mouse.up();
    await tester.pump();
    await finish(tester);
  });

  testWidgets(
    'scrolling with the wheel stops following, and the card of a link leaves with the pointer or the next tap',
    (tester) async {
      final follow = BrefFollow();
      addTearDown(follow.dispose);
      final host = _CardHost();
      await pumpEditor(tester, 'first\nask [@A](user:1) today', host: host, follow: follow);
      theirs.select(const DocSelection.collapsed(noteBody, 2));
      await tester.pump(const Duration(milliseconds: 100));
      await settle(tester);
      follow.follow(mine.peers.single.sid);
      expect(follow.sid, isNotNull);
      tester.binding.handlePointerEvent(PointerScrollEvent(position: at(tester, 3), scrollDelta: const Offset(0, 30)));
      await tester.pump();
      expect(follow.sid, isNull);

      final layout = tester.widget<NoteViewport>(find.byType(NoteViewport)).layout;
      final link = at(tester, layout.text.lineStart(1) + 5) + const Offset(12, 0);
      await tester.tapAt(link);
      await tester.pump();
      expect(find.text('card of user:1'), findsOneWidget);
      await tester.tapAt(at(tester, 3));
      await tester.pump();
      await tester.pump();
      expect(find.text('card of user:1'), findsNothing, reason: 'a tap anywhere puts the card away');

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(link);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('card of user:1'), findsOneWidget);
      await mouse.removePointer();
      await tester.pump();
      expect(find.text('card of user:1'), findsNothing, reason: 'the pointer left the note');
      await finish(tester);
    },
  );
}

class _CardHost extends BrefHost {
  @override
  Set<String> get schemes => const {'user'};

  @override
  void open(Uri uri) {}

  @override
  Widget? preview(Uri uri) => Text('card of $uri');
}
