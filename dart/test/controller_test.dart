import 'dart:ui' show TextRange;

import 'package:bref/src/comments.dart';
import 'package:bref/src/controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';
import 'package:trame/trame.dart';

void main() {
  late FakeHub hub;
  late DocSession session;
  late BrefComments comments;
  var notified = 0;

  Future<void> open(String text) async {
    hub = FakeHub(text);
    session = DocSession(hub.connect)..start();
    await hub.settle();
    comments = BrefComments(session)..addListener(() => notified++);
    notified = 0;
  }

  tearDown(() {
    comments.dispose();
    session.dispose();
  });

  test('selecting a thread opens it once, and drops the draft', () async {
    await open('Hello wide world');
    comments.startDraft(const TextRange(start: 0, end: 5));
    expect(comments.draft, const TextRange(start: 0, end: 5));
    comments.select('t');
    expect(comments.selected, 't');
    expect(comments.draft, isNull);
    final n = notified;
    comments.select('t');
    expect(notified, n);
    comments.select(null);
    expect(comments.selected, isNull);
    expect(notified, n + 1);
  });

  test('cancelling a draft notifies only when there is one', () async {
    await open('Hello');
    comments.cancelDraft();
    expect(notified, 0);
    comments.startDraft(const TextRange(start: 0, end: 2));
    comments.cancelDraft();
    expect(comments.draft, isNull);
    expect(notified, 2);
  });

  test('authorship changes notify, repeats do not', () async {
    await open('Hello');
    expect(comments.authorship, isFalse);
    comments.authorship = true;
    comments.authorship = true;
    expect(comments.authorship, isTrue);
    expect(notified, 1);
  });

  test('posting needs a passage, then opens the new thread', () async {
    await open('Hello wide world');
    expect(comments.post('x'), isFalse);
    comments.startDraft(const TextRange.collapsed(3));
    expect(comments.post('x'), isFalse);
    comments.startDraft(const TextRange(start: 6, end: 10));
    expect(comments.post('Why?'), isTrue);
    await hub.settle();
    expect(comments.threads, hasLength(1));
    expect(comments.selected, comments.threads.single.id);
    expect(comments.draft, isNull);
    expect(comments.threads.single.messages.single.text, 'Why?');
  });

  test(
    'passages follow the text, and a deleted passage drops its thread range',
    () async {
      await open('Hello wide world');
      comments.startDraft(const TextRange(start: 6, end: 10));
      session.startThread(6, 10, 'Why?');
      await hub.settle();
      expect(comments.threads.single.ranges, [
        const TextRange(start: 6, end: 10),
      ]);

      session.replaceText('body', 0, 0, 'Oh! ');
      await hub.settle();
      expect(comments.threads.single.ranges, [
        const TextRange(start: 10, end: 14),
      ]);
      expect(comments.draft, const TextRange(start: 10, end: 14));

      session.replaceText('body', 10, 14, '');
      await hub.settle();
      expect(comments.draft!.isCollapsed, isTrue);
      expect(comments.threads.single.ranges, isEmpty);
    },
  );

  test('a selected thread that disappears is deselected', () async {
    await open('Hello wide world');
    final id = session.startThread(6, 10, 'Why?')!;
    await hub.settle();
    comments.select(id);
    expect(session.deleteThread(id), isTrue);
    await hub.settle();
    expect(comments.threads, isEmpty);
    expect(comments.selected, isNull);
  });

  test('a resolved thread is read again', () async {
    await open('Hello wide world');
    final id = session.startThread(6, 10, 'Why?')!;
    await hub.settle();
    session.resolve(id);
    await hub.settle();
    expect(comments.threads.single.done, isTrue);
  });

  test('following someone changes only when it is someone else', () async {
    await open('');
    final follow = BrefFollow();
    var n = 0;
    follow.addListener(() => n++);
    follow.follow(3);
    follow.follow(3);
    expect(follow.sid, 3);
    expect(n, 1);
    follow.stop();
    expect(follow.sid, isNull);
    follow.stop();
    expect(n, 2);
    follow.dispose();
  });
}
