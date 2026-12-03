import 'dart:async';

import 'package:bref/bref.dart';
import 'package:bref/src/render.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';
import 'package:trame/trame.dart';

import 'editor_test.dart' show Keyboard;

void main() {
  late FakeHub hub;
  late DocSession mine;
  late DocSession theirs;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(hub.settle);
    await tester.pump();
  }

  Widget editor({
    BrefHost? host,
    BrefComments? comments,
    BrefFollow? follow,
    DocSession? session,
    double textScale = 1,
    bool autofocus = true,
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: BrefEditor(
          session: session ?? mine,
          host: host,
          comments: comments,
          follow: follow,
          autofocus: autofocus,
        ),
      ),
    ),
  );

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
    await tester.pumpWidget(editor(host: host, comments: comments?.call(mine), follow: follow));
    await settle(tester);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  }

  NoteMarks marks(WidgetTester tester) => tester.widget<NoteViewport>(find.byType(NoteViewport)).marks;

  Future<void> platform(WidgetTester tester, String method, List<Object?> arguments) async {
    final setClient = tester.testTextInput.log.lastWhere((c) => c.method == 'TextInput.setClient');
    final client = (setClient.arguments as List<Object?>)[0]! as int;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.textInput.name,
      SystemChannels.textInput.codec.encodeMethodCall(MethodCall(method, [client, ...arguments])),
      (_) {},
    );
    await tester.pump();
  }

  Map<String, dynamic> delta(
    String oldText,
    int start,
    int end,
    String text, {
    int composingBase = -1,
    int composingEnd = -1,
  }) {
    final caret = start + text.length;
    return {
      'oldText': oldText,
      'deltaText': text,
      'deltaStart': start,
      'deltaEnd': end,
      'selectionBase': caret,
      'selectionExtent': caret,
      'selectionAffinity': 'TextAffinity.downstream',
      'selectionIsDirectional': false,
      'composingBase': composingBase,
      'composingExtent': composingEnd,
    };
  }

  testWidgets('a deletion or a replacement sent as a whole value reaches the note as such', (tester) async {
    await pumpEditor(tester, 'hello world');
    final keyboard = Keyboard(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();

    await keyboard.sendValue(const TextEditingValue(text: 'hello', selection: TextSelection.collapsed(offset: 5)));
    await tester.pump();
    expect(mine.text, 'hello');

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect((marks(tester).start, marks(tester).end), (2, 4));
    await keyboard.sendValue(const TextEditingValue(text: 'heXYZo', selection: TextSelection.collapsed(offset: 5)));
    await tester.pump();
    expect(mine.text, 'heXYZo');
    await finish(tester);
  });

  testWidgets('composing text is marked while the keyboard composes, and dropped when the keyboard leaves', (
    tester,
  ) async {
    await pumpEditor(tester, '');
    await platform(tester, 'TextInputClient.updateEditingStateWithDeltas', [
      {
        'deltas': [delta('', 0, 0, 'ab', composingBase: 0, composingEnd: 2)],
      },
    ]);
    expect(mine.text, 'ab');
    expect(marks(tester).composing, const TextRange(start: 0, end: 2));

    await platform(tester, 'TextInputClient.updateEditingStateWithDeltas', [
      {
        'deltas': [delta('ab', 2, 2, '\n')],
      },
    ]);
    expect(mine.text, 'ab\n');
    expect(marks(tester).composing.isValid, isFalse, reason: 'a newline ends the composition');

    await platform(tester, 'TextInputClient.updateEditingStateWithDeltas', [
      {
        'deltas': [delta('ab\n', 3, 3, 'cd', composingBase: 3, composingEnd: 5)],
      },
    ]);
    expect(marks(tester).composing, const TextRange(start: 3, end: 5));
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(marks(tester).composing.isValid, isFalse);
    await finish(tester);
  });

  testWidgets('what the platform asks without changing the note leaves it as it is', (tester) async {
    await pumpEditor(tester, 'hello');
    await platform(tester, 'TextInputClient.performAction', ['TextInputAction.done']);
    await platform(tester, 'TextInputClient.performPrivateCommand', [
      {'action': 'x', 'data': null},
    ]);
    await platform(tester, 'TextInputClient.updateFloatingCursor', [
      'FloatingCursorDragState.start',
      {'X': 0.0, 'Y': 0.0},
    ]);
    await platform(tester, 'TextInputClient.showAutocorrectionPromptRect', [0, 2]);
    await platform(tester, 'TextInputClient.showToolbar', []);
    await platform(tester, 'TextInputClient.insertTextPlaceholder', [10.0, 10.0]);
    await platform(tester, 'TextInputClient.removeTextPlaceholder', []);
    await platform(tester, 'TextInputClient.performSelectors', [
      ['moveLeft:'],
    ]);
    expect(mine.text, 'hello');
    expect(marks(tester).extent, 0);
    await finish(tester);
  });

  testWidgets('when the platform closes the connection, a tap opens it again', (tester) async {
    await pumpEditor(tester, 'hello');
    int shown() => tester.testTextInput.log.where((c) => c.method == 'TextInput.show').length;
    final before = shown();
    await platform(tester, 'TextInputClient.onConnectionClosed', []);
    await tester.tapAt(tester.getCenter(find.byType(NoteViewport)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(shown(), greaterThan(before));
    await finish(tester);
  });

  testWidgets('a picture sent by the keyboard is uploaded to the host, and gets focus back when the platform asks', (
    tester,
  ) async {
    final host = _Host();
    await pumpEditor(tester, 'hello', host: host);
    await platform(tester, 'TextInputClient.performAction', [
      'TextInputAction.commitContent',
      {
        'mimeType': 'image/png',
        'uri': 'content://keyboard/sticker.png',
        'data': <int>[1, 2, 3],
      },
    ]);
    await tester.pump();
    expect(host.uploads, [('sticker.png', 'image/png', 3)]);

    await platform(tester, 'TextInputClient.performAction', [
      'TextInputAction.commitContent',
      {'mimeType': 'image/png', 'uri': 'content://keyboard/empty.png', 'data': null},
    ]);
    expect(host.uploads, hasLength(1), reason: 'nothing to upload without data');
    await finish(tester);
  });

  testWidgets('a platform asking for focus gets it', (tester) async {
    await pumpEditor(tester, 'hello');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(find.byType(Focus), findsWidgets);
    final focus = tester.widget<Focus>(
      find.descendant(of: find.byType(BrefEditor), matching: find.byType(Focus)).first,
    );
    expect(focus.focusNode!.hasFocus, isFalse);
    await platform(tester, 'TextInputClient.onFocusReceived', []);
    expect(focus.focusNode!.hasFocus, isTrue);
    await finish(tester);
  });

  testWidgets('the arrows of an open menu choose, and moving the caret before its trigger closes it', (tester) async {
    await pumpEditor(tester, 'Ask ', host: _Host());
    final keyboard = Keyboard(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await keyboard.type('@');
    await tester.pump();
    expect(find.text('@Alice'), findsOneWidget);

    for (final k in [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowUp]) {
      await tester.sendKeyEvent(k);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(mine.text, 'Ask [@Alice](user:1) ');

    await keyboard.type('@');
    await tester.pump();
    expect(find.text('@Alice'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    expect(find.text('@Alice'), findsNothing);
    await finish(tester);
  });

  testWidgets('an answer that fails gives the note back with the question as written', (tester) async {
    final host = _Host();
    await pumpEditor(tester, '', host: host);
    final keyboard = Keyboard(tester);
    await keyboard.type('@');
    await keyboard.type('assistant hello');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('Thinking…'), findsOneWidget);

    host.answers.addError(StateError('down'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Thinking…'), findsNothing);
    await keyboard.type('?');
    await settle(tester);
    expect(mine.text, '@assistant hello?');
    await finish(tester);
  });

  testWidgets('a new host is the one that proposes mentions', (tester) async {
    await pumpEditor(tester, 'Ask hello');
    final keyboard = Keyboard(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await keyboard.type(' @');
    await tester.pump();
    expect(find.text('@Alice'), findsNothing);
    await keyboard.backspace();
    await tester.pump();

    await tester.pumpWidget(editor(host: _Host()));
    await tester.pump();
    await keyboard.type('@');
    await tester.pump();
    expect(find.text('@Alice'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('new comments are the ones a click on a commented passage opens', (tester) async {
    await pumpEditor(tester, 'Ask hello');
    final old = BrefComments(mine);
    final comments = BrefComments(mine);
    addTearDown(old.dispose);
    addTearDown(comments.dispose);
    await tester.pumpWidget(editor(comments: old));
    await tester.pumpWidget(editor(comments: comments));
    comments.startDraft(const TextRange(start: 0, end: 3));
    expect(comments.post('one'), isTrue);
    comments.select(null);
    await settle(tester);

    final render = tester.renderObject<RenderNote>(find.byType(NoteViewport));
    await tester.tapAt(render.localToGlobal(render.caretRect(1).center));
    await tester.pump(const Duration(milliseconds: 500));
    expect(comments.selected, comments.threads.single.id);
    expect(old.selected, isNull);
    await finish(tester);
  });

  testWidgets('a new follow is the one a key stops', (tester) async {
    await pumpEditor(tester, 'Ask hello');
    final old = BrefFollow();
    final follow = BrefFollow();
    addTearDown(old.dispose);
    addTearDown(follow.dispose);
    await tester.pumpWidget(editor(follow: old));
    await tester.pumpWidget(editor(follow: follow));
    theirs.select(const DocSelection.collapsed(noteBody, 2));
    await settle(tester);
    old.follow(mine.peers.single.sid);
    follow.follow(mine.peers.single.sid);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(follow.sid, isNull);
    expect(old.sid, isNotNull);
    await finish(tester);
  });

  testWidgets('a new text size lays the note out again', (tester) async {
    await pumpEditor(tester, 'Ask hello');
    final before = tester.getSize(find.byType(NoteViewport)).height;
    final line = tester.renderObject<RenderNote>(find.byType(NoteViewport)).caretRect(0).height;
    await tester.pumpWidget(editor(textScale: 2));
    await tester.pump();
    expect(tester.renderObject<RenderNote>(find.byType(NoteViewport)).caretRect(0).height, greaterThan(line));
    expect(tester.getSize(find.byType(NoteViewport)).height, before);
    await finish(tester);
  });

  testWidgets('with semantics on, the note is exposed as text', (tester) async {
    await pumpEditor(tester, 'hello');
    final handle = tester.ensureSemantics();
    await tester.pump();
    expect(tester.getSemantics(find.byType(BrefEditor)).value, 'hello');
    handle.dispose();
    await tester.pump();
    await finish(tester);
  });
}

class _Host extends BrefHost {
  final uploads = <(String, String, int)>[];
  var answers = StreamController<Answer>();

  @override
  Set<String> get schemes => const {'user'};

  @override
  void open(Uri uri) {}

  @override
  Future<Uri> upload(Uint8List bytes, String name, String type) async {
    uploads.add((name, type, bytes.length));
    return Uri.parse('drive:1');
  }

  @override
  List<Command> get commands => [
    Command(
      'assistant',
      answer: (question, {required before, required after}) {
        unawaited(answers.close());
        answers = StreamController<Answer>();
        return answers.stream;
      },
    ),
  ];

  @override
  Map<String, MentionSource> get mentions => {
    '@': (query) async => [
      for (final (i, name) in ['Alice', 'Bob'].indexed)
        if (name.toLowerCase().startsWith(query)) Mention('@$name', Uri.parse('user:${i + 1}')),
    ],
  };
}
