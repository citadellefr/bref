import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:bref/bref.dart';
import 'package:bref/src/render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';
import 'package:trame/trame.dart';

void main() {
  late FakeHub hub;
  late DocSession mine;
  late DocSession theirs;
  late FocusNode before;
  late FocusNode after;
  late List<LogicalKeyboardKey> passed;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(hub.settle);
    await tester.pump();
  }

  /// An editor between two buttons, as in a form, under a parent that sees
  /// the keys the editor leaves.
  Future<void> pumpEditor(
    WidgetTester tester,
    String text, {
    BrefHost? host,
    bool readOnly = false,
    double scale = 1,
  }) async {
    hub = FakeHub(text);
    mine = DocSession(readOnly ? (id) async => _ReadOnly(await hub.connect(id)) : hub.connect)..start();
    theirs = DocSession(hub.connect)..start();
    before = FocusNode();
    after = FocusNode();
    passed = [];
    addTearDown(mine.dispose);
    addTearDown(theirs.dispose);
    addTearDown(before.dispose);
    addTearDown(after.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: Focus(
              onKeyEvent: (_, e) {
                if (e is KeyDownEvent) passed.add(e.logicalKey);
                return KeyEventResult.ignored;
              },
              child: Column(
                children: [
                  TextButton(focusNode: before, onPressed: () {}, child: const Text('before')),
                  Expanded(
                    child: BrefEditor(session: mine, host: host, autofocus: true),
                  ),
                  TextButton(focusNode: after, onPressed: () {}, child: const Text('after')),
                ],
              ),
            ),
          ),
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

  bool inEditor() => !before.hasFocus && !after.hasFocus && FocusManager.instance.primaryFocus != null;

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key, {bool control = false, bool shift = false}) async {
    if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  group('semantics', () {
    testWidgets('the editor is a multiline text field holding the note, within the field an app labels', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      hub = FakeHub('Bonjour');
      mine = DocSession(hub.connect)..start();
      addTearDown(mine.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Semantics(
              container: true,
              textField: true,
              multiline: true,
              label: 'Message',
              child: BrefEditor(session: mine),
            ),
          ),
        ),
      );
      await settle(tester);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Message')),
        isSemantics(label: 'Message', isTextField: true, isMultiline: true),
      );
      await finish(tester);
      semantics.dispose();
    });

    testWidgets('alone, the editor is a multiline text field, read only when it cannot be written', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpEditor(tester, 'Bonjour\nà tous');
      final field = tester.getSemantics(find.byType(BrefEditor));
      expect(
        field,
        isSemantics(isTextField: true, isMultiline: true, isReadOnly: false, isFocused: true, value: 'Bonjour\nà tous'),
      );
      theirs.replace(0, 0, 'Oh, ');
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getSemantics(find.byType(BrefEditor)), isSemantics(value: 'Oh, Bonjour\nà tous'));
      await finish(tester);

      await pumpEditor(tester, 'Bonjour', readOnly: true);
      expect(mine.readOnly, isTrue);
      expect(
        tester.getSemantics(find.byType(BrefEditor)),
        isSemantics(isTextField: true, isMultiline: true, isReadOnly: true),
      );
      await finish(tester);
      semantics.dispose();
    });
  });

  group('keyboard', () {
    testWidgets('Ctrl+Tab and Ctrl+Shift+Tab leave the editor', (tester) async {
      await pumpEditor(tester, 'texte');
      expect(inEditor(), isTrue);
      await key(tester, LogicalKeyboardKey.tab, control: true);
      expect(after.hasPrimaryFocus, isTrue);
      await key(tester, LogicalKeyboardKey.tab, shift: true);
      expect(inEditor(), isTrue);
      await key(tester, LogicalKeyboardKey.tab, control: true, shift: true);
      expect(before.hasPrimaryFocus, isTrue);
      await settle(tester);
      expect(hub.text, 'texte');
      await finish(tester);
    });

    testWidgets('Escape then Tab or Shift+Tab leave the editor, Escape going on to its parent', (tester) async {
      await pumpEditor(tester, 'texte');
      await key(tester, LogicalKeyboardKey.escape);
      expect(passed, [LogicalKeyboardKey.escape]);
      expect(inEditor(), isTrue);
      await key(tester, LogicalKeyboardKey.tab);
      expect(after.hasPrimaryFocus, isTrue);

      await key(tester, LogicalKeyboardKey.tab, shift: true);
      expect(inEditor(), isTrue);
      await key(tester, LogicalKeyboardKey.escape);
      await key(tester, LogicalKeyboardKey.tab, shift: true);
      expect(before.hasPrimaryFocus, isTrue);
      await settle(tester);
      expect(hub.text, 'texte');
      await finish(tester);
    });

    testWidgets('a key between Escape and Tab keeps Tab in the editor', (tester) async {
      await pumpEditor(tester, 'texte');
      await key(tester, LogicalKeyboardKey.escape);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.tab);
      await settle(tester);
      expect(inEditor(), isTrue);
      expect(hub.text, 't\texte');
      await finish(tester);
    });

    testWidgets('leaving the editor or a pointer in it between Escape and Tab keeps Tab in the editor', (tester) async {
      await pumpEditor(tester, 'texte');
      await key(tester, LogicalKeyboardKey.escape);
      before.requestFocus();
      await tester.pump();
      await key(tester, LogicalKeyboardKey.tab);
      expect(inEditor(), isTrue);
      await key(tester, LogicalKeyboardKey.tab);
      await settle(tester);
      expect(inEditor(), isTrue);
      expect(hub.text, '\ttexte');
      await finish(tester);

      await pumpEditor(tester, 'texte');
      await key(tester, LogicalKeyboardKey.escape);
      await tester.tapAt(tester.getCenter(find.byType(NoteViewport)));
      await tester.pump(kDoubleTapTimeout);
      await key(tester, LogicalKeyboardKey.tab);
      await settle(tester);
      expect(inEditor(), isTrue);
      expect(hub.text, contains('\t'));
      await finish(tester);
    });

    testWidgets('Tab and Shift+Tab still move in tables and indent lists and paragraphs', (tester) async {
      await pumpEditor(tester, '| a | b |\n|---|---|\n| c | d |');
      (int, int) selection() => (marks(tester).start, marks(tester).end);
      await key(tester, LogicalKeyboardKey.tab);
      expect(selection(), (6, 7));
      await key(tester, LogicalKeyboardKey.tab, shift: true);
      expect(selection(), (2, 3));
      expect(inEditor(), isTrue);
      await finish(tester);

      await pumpEditor(tester, '- a\n- b');
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.tab);
      await settle(tester);
      expect(hub.text, isNot('- a\n- b'));
      expect(hub.text, endsWith('- b'));
      await key(tester, LogicalKeyboardKey.tab, shift: true);
      await settle(tester);
      expect(hub.text, '- a\n- b');
      expect(inEditor(), isTrue);
      await finish(tester);

      await pumpEditor(tester, 'texte');
      await key(tester, LogicalKeyboardKey.tab);
      await settle(tester);
      expect(hub.text, '\ttexte');
      expect(inEditor(), isTrue);
      await finish(tester);
    });

    testWidgets('Ctrl+Enter ticks the task of the line, and only Enter goes on with the list', (tester) async {
      await pumpEditor(tester, '- [ ] à faire\nsuite');
      await key(tester, LogicalKeyboardKey.end);
      await key(tester, LogicalKeyboardKey.enter, control: true);
      await settle(tester);
      expect(hub.text, '- [x] à faire\nsuite');
      expect(marks(tester).extent, 13);
      await key(tester, LogicalKeyboardKey.enter, control: true);
      await settle(tester);
      expect(hub.text, '- [ ] à faire\nsuite');
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.enter, control: true);
      await settle(tester);
      expect(hub.text, '- [ ] à faire\nsuite\n');
      await finish(tester);
    });

    testWidgets('Ctrl+Enter ticks no task written in a block of code', (tester) async {
      await pumpEditor(tester, '```\n- [ ] x\n```\n- [ ] y');
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.enter, control: true);
      await settle(tester);
      expect(hub.text, startsWith('```\n'));
      expect(hub.text, contains('- [ ] x\n'));
      expect(hub.text, isNot(contains('[x]')));
      await finish(tester);

      await pumpEditor(tester, '```\n- [ ] x\n```\n- [ ] y');
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      await key(tester, LogicalKeyboardKey.enter, control: true);
      await settle(tester);
      expect(hub.text, '```\n- [ ] x\n```\n- [x] y');
      await finish(tester);
    });

    testWidgets('Ctrl+Enter ticks nothing when the note cannot be written', (tester) async {
      await pumpEditor(tester, '- [ ] à faire', readOnly: true);
      await key(tester, LogicalKeyboardKey.enter, control: true);
      await settle(tester);
      expect(hub.text, '- [ ] à faire');
      await finish(tester);
    });

    testWidgets('Ctrl+Enter opens the link at the caret, to where the host goes', (tester) async {
      final host = _Host();
      await pumpEditor(tester, 'voir [le site](https://a.b) ici', host: host);
      for (var i = 0; i < 7; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      await key(tester, LogicalKeyboardKey.enter, control: true);
      await settle(tester);
      expect(host.opened, [Uri.parse('https://a.b')]);
      expect(hub.text, 'voir [le site](https://a.b) ici');
      await finish(tester);
    });
  });

  testWidgets('the name of a peer is written in the ink of its color, as large as the text is', (tester) async {
    Future<Rect> tag() async {
      theirs.select(const DocSelection.collapsed(noteBody, 2));
      await tester.pump(const Duration(milliseconds: 100));
      await settle(tester);
      final layout = tester.widget<NoteViewport>(find.byType(NoteViewport)).layout;
      final color = layout.theme.peer(marks(tester).peers.single.sid);
      final recorder = ui.PictureRecorder();
      final spy = _SpyCanvas(Canvas(recorder));
      note(tester).paint(_RecordingPaintingContext(spy), Offset.zero);
      final picture = recorder.endRecording();
      final rect = [
        for (final (r, c) in spy.rrects)
          if (c.toARGB32() == color.toARGB32()) r.outerRect,
      ].single;
      final crop = ui.PictureRecorder();
      Canvas(crop)
        ..translate(-rect.left, -rect.top)
        ..drawPicture(picture);
      final image = crop.endRecording().toImageSync(rect.width.ceil(), rect.height.ceil());
      final bytes = (await tester.runAsync(image.toByteData))!;
      final inks = {
        for (var i = 0; i < bytes.lengthInBytes; i += 4)
          bytes.getUint8(i + 3) << 24 | bytes.getUint8(i) << 16 | bytes.getUint8(i + 1) << 8 | bytes.getUint8(i + 2),
      };
      expect(inks, contains(BrefTheme.onPeer(color).toARGB32()));
      image.dispose();
      picture.dispose();
      return rect;
    }

    await pumpEditor(tester, 'texte');
    final small = await tag();
    await finish(tester);
    await pumpEditor(tester, 'texte', scale: 2);
    final large = await tag();
    expect(large.height, greaterThan(small.height * 1.6));
    expect(large.width, greaterThan(small.width * 1.6));
    await finish(tester);
  });

  testWidgets('a finger ticks the box of a task from 20 pixels away', (tester) async {
    await pumpEditor(tester, 'avant\n- [ ] à faire\naprès');
    final render = note(tester);
    final layout = tester.widget<NoteViewport>(find.byType(NoteViewport)).layout;
    final box = layout.view(1).ornaments.single.rect;
    expect(box.width, lessThan(24));
    final center = box.center + Offset(render.padding.left, layout.top(1) + render.padding.top);
    for (final (shift, text) in [
      (const Offset(20, 0), 'avant\n- [x] à faire\naprès'),
      (const Offset(0, -20), 'avant\n- [ ] à faire\naprès'),
      (const Offset(-20, 20), 'avant\n- [x] à faire\naprès'),
    ]) {
      await tester.tapAt(render.localToGlobal(center + shift));
      await settle(tester);
      expect(hub.text, text);
      await tester.pump(kDoubleTapTimeout);
    }
    await tester.tapAt(render.localToGlobal(center + const Offset(0, 40)));
    await settle(tester);
    expect(hub.text, 'avant\n- [x] à faire\naprès');
    await finish(tester);
  });
}

/// A link to the hub that tells the session it may only read.
class _ReadOnly implements DocTransport {
  _ReadOnly(this._inner);

  final DocTransport _inner;

  @override
  Stream<String> get messages => _inner.messages.map((data) {
    final msg = jsonDecode(data) as Map<String, Object?>;
    return msg['t'] == 'hello' ? jsonEncode({...msg, 'ro': true}) : data;
  });

  @override
  int? get closeCode => _inner.closeCode;

  @override
  String? get closeReason => _inner.closeReason;

  @override
  void send(String data) => _inner.send(data);

  @override
  Future<void> close() => _inner.close();
}

class _Host extends BrefHost {
  final opened = <Uri>[];

  @override
  void open(Uri uri) => opened.add(uri);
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

  @override
  void drawRRect(RRect rrect, Paint paint) {
    rrects.add((rrect, paint.color));
    _inner.drawRRect(rrect, paint);
  }

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) => _inner.drawParagraph(paragraph, offset);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
