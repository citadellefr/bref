import 'package:bref/bref.dart';
import 'package:bref/src/render.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';
import 'package:trame/trame.dart';

void main() {
  late FakeHub hub;
  late DocSession session;
  late BrefComments comments;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(hub.settle);
    await tester.pump();
  }

  Future<void> pump(WidgetTester tester, String text) async {
    hub = FakeHub(text);
    session = DocSession(hub.connect)..start();
    addTearDown(session.dispose);
    await tester.runAsync(hub.settle);
    comments = BrefComments(session);
    addTearDown(comments.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              Expanded(
                child: BrefEditor(session: session, comments: comments, autofocus: true),
              ),
              SizedBox(width: 320, child: CommentsPane(comments: comments)),
            ],
          ),
        ),
      ),
    );
    await settle(tester);
  }

  NoteMarks marks(WidgetTester tester) => tester.widget<NoteViewport>(find.byType(NoteViewport)).marks;

  Future<void> comment(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  testWidgets('a comment is written about the selection, marks it, and is answered', (tester) async {
    await pump(tester, 'Hello wide world');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await comment(tester);
    expect(comments.draft, const TextRange(start: 0, end: 16));
    expect(marks(tester).passages, hasLength(1));

    await tester.enterText(find.byType(TextField), 'Why?');
    await tester.pump();
    await tester.tap(find.text('Post'));
    await tester.pump();
    expect(comments.draft, isNull);
    expect(comments.threads.single.messages.single.text, 'Why?');
    expect(comments.selected, comments.threads.single.id);
    expect(find.text('Why?'), findsOneWidget);
    expect(marks(tester).passages, hasLength(1));

    await tester.enterText(find.byType(TextField), 'Because');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    expect(comments.threads.single.messages.map((m) => m.text), ['Why?', 'Because']);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('the passage follows the text typed before it, and resolving clears it', (tester) async {
    await pump(tester, 'Hello wide world');
    final id = session.startThread(6, 10, 'Why?')!;
    await tester.pump();
    expect(marks(tester).passages.single.from, 6);

    session.replaceText('body', 0, 0, 'Oh. ');
    await tester.pump();
    expect(comments.threads.single.ranges.single, const TextRange(start: 10, end: 14));
    expect(marks(tester).passages.single.from, 10);

    session.resolve(id);
    comments.select(null);
    await tester.pump();
    expect(marks(tester).passages, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('the note shows who wrote what on demand', (tester) async {
    await pump(tester, 'Hello');
    session.edit(
      Edit([
        Change.text(
          'body',
          Delta()
            ..retain(5)
            ..insert(' there', {'by': 'u1'}),
        ),
      ]),
    );
    await tester.pump();
    expect(marks(tester).passages, isEmpty);
    comments.authorship = true;
    await tester.pump();
    expect(marks(tester).passages.single.from, 5);
    expect(marks(tester).passages.single.to, 11);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('reply drafts stay per thread across switches and clear on send or delete', (tester) async {
    await pump(tester, 'Hello wide world');
    final first = session.startThread(1, 5, 'First')!;
    final second = session.startThread(6, 10, 'Second')!;
    await tester.pump();

    String replyText() => tester.widget<TextField>(find.byType(TextField)).controller!.text;

    comments.select(first);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Draft one');
    await tester.pump();

    comments.select(second);
    await tester.pump();
    expect(replyText(), isEmpty);
    await tester.enterText(find.byType(TextField), 'Draft two');
    await tester.pump();

    comments.select(first);
    await tester.pump();
    expect(replyText(), 'Draft one');

    comments.select(null);
    await tester.pump();
    comments.select(second);
    await tester.pump();
    expect(replyText(), 'Draft two');

    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    expect(replyText(), isEmpty);
    expect(comments.threads.firstWhere((t) => t.id == second).messages.map((m) => m.text), ['Second', 'Draft two']);

    comments.select(first);
    await tester.pump();
    expect(replyText(), 'Draft one');

    comments.select(second);
    await tester.pump();
    expect(replyText(), isEmpty);

    // Deleting a background thread drops its saved draft too.
    session.deleteThread(first);
    await tester.pump();
    session.edit(
      Edit([
        Change.create(Node(id: first, type: 'thread', key: 'a0')),
        Change.create(
          Node(
            id: randomId(),
            type: 'msg',
            parent: first,
            key: 'a0',
            attributes: {'by': session.id, 'name': session.name, 'text': 'Reborn'},
          ),
        ),
      ]),
    );
    await tester.pump();
    comments.select(first);
    await tester.pump();
    expect(replyText(), isEmpty);

    // Deleting the currently open thread also drops its in-progress draft.
    await tester.enterText(find.byType(TextField), 'Unsent');
    await tester.pump();
    session.deleteThread(first);
    await tester.pump();
    session.edit(
      Edit([
        Change.create(Node(id: first, type: 'thread', key: 'a0')),
        Change.create(
          Node(
            id: randomId(),
            type: 'msg',
            parent: first,
            key: 'a0',
            attributes: {'by': session.id, 'name': session.name, 'text': 'Reborn again'},
          ),
        ),
      ]),
    );
    await tester.pump();
    comments.select(first);
    await tester.pump();
    expect(replyText(), isEmpty);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('sending a reply does not clear another thread draft on synchronous reselection', (tester) async {
    await pump(tester, 'Hello wide world');
    final first = session.startThread(0, 5, 'First')!;
    final second = session.startThread(6, 10, 'Second')!;
    await tester.pump();

    String replyText() => tester.widget<TextField>(find.byType(TextField)).controller!.text;

    comments.select(first);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Keep me');
    await tester.pump();

    comments.select(second);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Send me');
    await tester.pump();

    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    expect(comments.threads.firstWhere((t) => t.id == second).messages.map((m) => m.text), ['Second', 'Send me']);

    comments.select(first);
    await tester.pump();
    expect(replyText(), 'Keep me');

    comments.select(second);
    await tester.pump();
    expect(replyText(), isEmpty);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('deleted threads purge their cached card GlobalKeys', (tester) async {
    await pump(tester, 'Hello wide world');
    final first = session.startThread(0, 5, 'First')!;
    final second = session.startThread(6, 10, 'Second')!;
    await tester.pump();

    Key? cardKey(String text) {
      final paddings = tester.widgetList<Padding>(find.ancestor(of: find.text(text), matching: find.byType(Padding)));
      return paddings.where((p) => p.key is GlobalKey).single.key;
    }

    final firstKey = cardKey('First');
    final secondKey = cardKey('Second');
    expect(firstKey, isA<GlobalKey>());
    expect(secondKey, isA<GlobalKey>());

    session.deleteThread(first);
    await tester.pump();
    expect(cardKey('Second'), same(secondKey));

    // Re-creating a thread with the same id gets a fresh GlobalKey, proving the old one was purged.
    session.edit(
      Edit([
        Change.create(Node(id: first, type: 'thread', key: 'a0')),
        Change.create(
          Node(
            id: randomId(),
            type: 'msg',
            parent: first,
            key: 'a0',
            attributes: {'by': session.id, 'name': session.name, 'text': 'First again'},
          ),
        ),
      ]),
    );
    await tester.pump();
    expect(cardKey('First again'), isNot(same(firstKey)));
    expect(cardKey('Second'), same(secondKey));
    expect(comments.threads.any((t) => t.id == second), isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  Future<void> showPane(WidgetTester tester, BrefComments comments, {VoidCallback? onClose}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CommentsPane(comments: comments, onClose: onClose),
        ),
      ),
    );
    await settle(tester);
  }

  Future<BrefComments> openPane(WidgetTester tester, String text, {VoidCallback? onClose}) async {
    hub = FakeHub(text);
    session = DocSession(hub.connect)..start();
    addTearDown(session.dispose);
    await tester.runAsync(hub.settle);
    comments = BrefComments(session);
    addTearDown(comments.dispose);
    await showPane(tester, comments, onClose: onClose);
    return comments;
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  }

  void say(String thread, String text, {String by = 'u2', String name = 'Bob', int? at}) {
    session.edit(
      Edit([
        Change.create(
          Node(
            id: randomId(),
            type: 'msg',
            parent: thread,
            key: 'z${randomId()}',
            attributes: {'by': by, 'name': name, 'text': text, 'at': ?at},
          ),
        ),
      ]),
    );
  }

  Future<void> choose(WidgetTester tester, String item) async {
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await tester.pumpAndSettle();
  }

  List<String> menu(WidgetTester tester) => [
    for (final i in tester.widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>)))
      (i.child as Text).data!,
  ];

  testWidgets('the header counts the threads, toggles authorship and closes', (tester) async {
    var closed = 0;
    await openPane(tester, 'Hello wide world', onClose: () => closed++);
    expect(find.text('No comments'), findsOneWidget);
    expect(find.text('Select text, then add a comment.'), findsNothing);
    expect(find.byTooltip('Close'), findsOneWidget);

    session.startThread(0, 5, 'First');
    session.startThread(6, 10, 'Second');
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
    expect(find.text('No comments'), findsNothing);

    expect(comments.authorship, isFalse);
    await tester.tap(find.byTooltip('Who wrote what'));
    await tester.pump();
    expect(comments.authorship, isTrue);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.format_color_text)).isSelected, isTrue);
    await tester.tap(find.byTooltip('Who wrote what'));
    await tester.pump();
    expect(comments.authorship, isFalse);

    await tester.tap(find.byTooltip('Close'));
    expect(closed, 1);
    await finish(tester);
  });

  testWidgets('the close button is absent without a callback', (tester) async {
    await openPane(tester, 'Hello wide world');
    expect(find.byTooltip('Close'), findsNothing);
    await finish(tester);
  });

  testWidgets('tapping a card opens its thread, with a field to reply', (tester) async {
    await openPane(tester, 'Hello wide world');
    final first = session.startThread(0, 5, 'First')!;
    final second = session.startThread(6, 10, 'Second')!;
    await tester.pump();
    expect(comments.selected, isNull);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('Second'));
    await tester.pump();
    expect(comments.selected, second);
    expect(find.byType(TextField), findsOneWidget);

    await tester.tap(find.text('First'));
    await tester.pump();
    expect(comments.selected, first);
    expect(find.byType(TextField), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a resolved thread collapses, opens on tap, and is reopened', (tester) async {
    await openPane(tester, 'Hello wide world');
    final id = session.startThread(0, 5, 'First')!;
    session.reply(id, 'Because');
    session.reply(id, 'Really');
    await tester.pump();
    expect(find.text('Because'), findsOneWidget);

    await choose(tester, 'Resolve');
    expect(comments.threads.single.done, isTrue);
    expect(find.text('Resolved'), findsOneWidget);
    expect(find.text('2 replies'), findsOneWidget);
    expect(find.text('Because'), findsNothing);
    expect(find.text('Reopen'), findsNothing);

    await tester.tap(find.text('First'));
    await tester.pump();
    expect(find.text('Because'), findsOneWidget);
    expect(find.text('2 replies'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Reopen'), findsOneWidget);

    await tester.tap(find.text('Reopen'));
    await tester.pump();
    expect(comments.threads.single.done, isFalse);
    expect(find.text('Resolved'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);

    await choose(tester, 'Resolve');
    expect(comments.threads.single.done, isTrue);
    await choose(tester, 'Reopen');
    expect(comments.threads.single.done, isFalse);
    await finish(tester);
  });

  testWidgets('a collapsed thread with a single reply says so in the singular', (tester) async {
    await openPane(tester, 'Hello wide world');
    final id = session.startThread(0, 5, 'First')!;
    session.reply(id, 'Because');
    session.resolve(id);
    await tester.pump();
    expect(find.text('1 reply'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a message is edited in place, saved or cancelled', (tester) async {
    await openPane(tester, 'Hello wide world');
    session.startThread(0, 5, 'Why?');
    await tester.pump();

    await choose(tester, 'Edit');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Why?');
    await tester.enterText(find.byType(TextField), 'Why not?');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(comments.threads.single.messages.single.text, 'Why not?');
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Why not?'), findsOneWidget);

    await choose(tester, 'Edit');
    await tester.enterText(find.byType(TextField), 'Dropped');
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(comments.threads.single.messages.single.text, 'Why not?');
    expect(find.byType(TextField), findsNothing);

    await choose(tester, 'Edit');
    await tester.enterText(find.byType(TextField), 'Dropped');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(comments.threads.single.messages.single.text, 'Why not?');
    expect(find.byType(TextField), findsNothing);

    await choose(tester, 'Edit');
    await tester.enterText(find.byType(TextField), 'Via keyboard');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(comments.threads.single.messages.single.text, 'Via keyboard');
    expect(find.byType(TextField), findsNothing);
    await finish(tester);
  });

  testWidgets('saving an empty or unchanged edit leaves the message as it was', (tester) async {
    await openPane(tester, 'Hello wide world');
    session.startThread(0, 5, 'Why?');
    await tester.pump();

    await choose(tester, 'Edit');
    await tester.enterText(find.byType(TextField), '   ');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(comments.threads.single.messages.single.text, 'Why?');
    expect(find.byType(TextField), findsNothing);

    await choose(tester, 'Edit');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(comments.threads.single.messages.single.text, 'Why?');
    expect(find.byType(TextField), findsNothing);
    await finish(tester);
  });

  testWidgets('the menu of a message offers what its author may do', (tester) async {
    await openPane(tester, 'Hello wide world');
    final mine = session.startThread(0, 5, 'Mine')!;
    await tester.pump();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(menu(tester), ['Edit', 'Resolve', 'Delete thread']);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    say(mine, 'Bob says');
    await tester.pump();
    expect(find.byTooltip('More'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(menu(tester), ['Edit', 'Resolve']);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    session.edit(Edit([Change.create(Node(id: 'theirs', type: 'thread', key: 'zz'))]));
    say('theirs', 'Started by Bob');
    await tester.pump();
    expect(find.byTooltip('More'), findsNWidgets(2));
    await tester.tap(find.byTooltip('More').last);
    await tester.pumpAndSettle();
    expect(menu(tester), ['Resolve']);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    await finish(tester);
  });

  testWidgets('a reply is deleted from its menu, and the thread from the first message', (tester) async {
    await openPane(tester, 'Hello wide world');
    final id = session.startThread(0, 5, 'First')!;
    session.reply(id, 'Because');
    await tester.pump();

    await tester.tap(find.byTooltip('More').last);
    await tester.pumpAndSettle();
    expect(menu(tester), ['Edit', 'Delete comment']);
    await tester.tap(find.text('Delete comment'));
    await tester.pumpAndSettle();
    expect(comments.threads.single.messages.map((m) => m.text), ['First']);
    expect(find.text('Because'), findsNothing);

    await choose(tester, 'Delete thread');
    expect(comments.threads, isEmpty);
    expect(find.text('First'), findsNothing);
    expect(find.text('No comments'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('messages show their author, date and initial, or an unknown author', (tester) async {
    await openPane(tester, 'Hello wide world');
    final id = session.startThread(0, 5, 'First')!;
    final at = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    say(id, 'Dated', name: 'bob', at: 1700000000);
    say(id, 'Anonymous', name: '');
    await tester.pump();
    expect(find.text(const BrefStrings().date(at)), findsOneWidget);
    expect(find.text('bob'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    expect(find.text('Someone'), findsOneWidget);
    expect(find.text('?'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a thread whose passage was deleted says so', (tester) async {
    await openPane(tester, 'Hello wide world');
    session.startThread(6, 10, 'Why?');
    await tester.pump();
    expect(find.text('The commented text was deleted.'), findsNothing);
    session.replaceText('body', 5, 11, '');
    await tester.pump();
    expect(find.text('The commented text was deleted.'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a draft is posted from the keyboard, or dropped', (tester) async {
    await openPane(tester, 'Hello wide world');
    comments.startDraft(const TextRange(start: 0, end: 5));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);

    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'Hi');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(comments.draft, isNull);
    expect(comments.threads.single.messages.single.text, 'Hi');

    comments.startDraft(const TextRange(start: 6, end: 10));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    await tester.enterText(find.byType(TextField), 'Dropped');
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(comments.draft, isNull);
    expect(comments.threads, hasLength(1));
    await finish(tester);
  });

  testWidgets('a reply is sent from the keyboard, and ignored when empty', (tester) async {
    await openPane(tester, 'Hello wide world');
    final id = session.startThread(0, 5, 'First')!;
    comments.select(id);
    await tester.pump();
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.send)).onPressed, isNull);

    await tester.enterText(find.byType(TextField), '  ');
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(comments.threads.single.messages, hasLength(1));

    await tester.enterText(find.byType(TextField), 'Answer');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(comments.threads.single.messages.map((m) => m.text), ['First', 'Answer']);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    await finish(tester);
  });

  testWidgets('giving the pane other comments replaces what it shows and forgets its drafts', (tester) async {
    await openPane(tester, 'Hello wide world');
    final old = comments;
    final id = session.startThread(0, 5, 'First')!;
    old.select(id);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Unsent');
    await tester.pump();

    final otherHub = FakeHub('Another note');
    final otherSession = DocSession(otherHub.connect)..start();
    addTearDown(otherSession.dispose);
    await tester.runAsync(otherHub.settle);
    final other = BrefComments(otherSession);
    addTearDown(other.dispose);
    otherSession.startThread(0, 7, 'Elsewhere');
    final other2 = other.session.startThread(8, 12, 'Again')!;
    other.select(other2);
    await showPane(tester, other);
    expect(find.text('First'), findsNothing);
    expect(find.text('Elsewhere'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);

    old.select(null);
    old.authorship = true;
    session.startThread(6, 10, 'Ignored');
    await tester.pump();
    expect(find.text('Ignored'), findsNothing);
    expect(find.text('2'), findsOneWidget);

    other.startDraft(const TextRange(start: 0, end: 3));
    await tester.pump();
    expect(find.text('Write a comment'), findsOneWidget);
    await showPane(tester, old);
    expect(find.text('Write a comment'), findsNothing);
    expect(find.text('First'), findsOneWidget);
    await finish(tester);
  });
}
