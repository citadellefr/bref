import 'dart:ui' show TextRange;

import 'package:bref/src/comments.dart';
import 'package:bref/src/controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';
import 'package:trame/trame.dart';

void main() {
  late FakeHub hub;
  late DocSession session;

  Future<void> open(String text) async {
    hub = FakeHub(text);
    session = DocSession(hub.connect)..start();
    addTearDown(session.dispose);
    await hub.settle();
  }

  List<CommentThread> threads() => readThreads(session.document);

  test('a thread is about a passage, and answered', () async {
    await open('Hello wide world');
    final id = session.startThread(6, 10, 'Why?')!;
    expect(threads(), hasLength(1));
    expect(threads().single.id, id);
    expect(threads().single.ranges, [const TextRange(start: 6, end: 10)]);
    expect(threads().single.messages.single.text, 'Why?');
    expect(threads().single.messages.single.by, session.id);

    expect(session.reply(id, 'Because'), isTrue);
    expect(threads().single.messages.map((m) => m.text), ['Why?', 'Because']);

    expect(session.resolve(id), isTrue);
    expect(threads().single.done, isTrue);
    expect(session.resolve(id, done: false), isTrue);
    expect(threads().single.done, isFalse);
  });

  test('text typed inside a passage splits it', () async {
    await open('Hello wide world');
    session.startThread(6, 10, 'Why?');
    session.edit(
      Edit([
        Change.text(
          'body',
          Delta()
            ..retain(8)
            ..insert('+'),
        ),
      ]),
    );
    expect(threads().single.ranges, [const TextRange(start: 6, end: 8), const TextRange(start: 9, end: 11)]);
    expect(threads().single.span, const TextRange(start: 6, end: 11));
  });

  test('a thread whose passage was deleted stays', () async {
    await open('Hello wide world');
    session.startThread(6, 10, 'Why?');
    session.replaceText('body', 5, 11, '');
    expect(threads().single.orphan, isTrue);
  });

  test('deleting a thread takes its mark off the text, and undoing brings both back', () async {
    await open('Hello wide world');
    final id = session.startThread(6, 10, 'Why?')!;
    session.reply(id, 'Because');
    await Future<void>.delayed(const Duration(milliseconds: 900));
    expect(session.deleteThread(id), isTrue);
    expect(threads(), isEmpty);
    expect(session.document['body']!.text!.ops.every((op) => op.attributes == null), isTrue);

    session.undo();
    expect(threads(), hasLength(1));
    expect(threads().single.ranges, [const TextRange(start: 6, end: 10)]);
    expect(threads().single.messages.map((m) => m.text), ['Why?', 'Because']);
    expect(threads().single.id, isNot(id));
  });

  test('deleting the only message deletes the thread', () async {
    await open('Hello wide world');
    final id = session.startThread(6, 10, 'Why?')!;
    final second = session.reply(id, 'Because');
    expect(second, isTrue);
    final first = threads().single.messages.first.id;
    expect(session.deleteMessage(first), isTrue);
    expect(threads().single.messages, hasLength(1));
    expect(session.deleteMessage(threads().single.messages.single.id), isTrue);
    expect(threads(), isEmpty);
  });

  test('BrefComments re-attaches a thread when undoing the deletion of its passage', () async {
    await open('Hello wide world');
    final comments = BrefComments(session);
    addTearDown(comments.dispose);
    var notifications = 0;
    comments.addListener(() => notifications++);

    final id = session.startThread(6, 10, 'Why?')!;
    expect(comments.threads.single.id, id);
    expect(comments.threads.single.orphan, isFalse);
    expect(comments.threads.single.ranges, [const TextRange(start: 6, end: 10)]);

    await Future<void>.delayed(const Duration(milliseconds: 900));
    session.replaceText('body', 5, 11, '');
    expect(comments.threads.single.orphan, isTrue);
    expect(comments.threads.single.ranges, isEmpty);

    notifications = 0;
    session.undo();
    expect(notifications, greaterThan(0));
    expect(comments.threads.single.id, id);
    expect(comments.threads.single.orphan, isFalse);
    expect(comments.threads.single.ranges, [const TextRange(start: 6, end: 10)]);

    session.redo();
    expect(comments.threads.single.orphan, isTrue);
    session.undo();
    expect(comments.threads.single.ranges, [const TextRange(start: 6, end: 10)]);

    // Partial deletion followed by undo also restores the full passage.
    session.replaceText('body', 8, 10, '');
    expect(comments.threads.single.ranges, [const TextRange(start: 6, end: 8)]);
    session.undo();
    expect(comments.threads.single.ranges, [const TextRange(start: 6, end: 10)]);

    // Authored inserts without a comment anchor still shift ranges normally.
    session.edit(
      Edit([
        Change.text('body', Delta()..insert('Oh. ', {'by': 'u1'})),
      ]),
    );
    expect(comments.threads.single.ranges, [const TextRange(start: 10, end: 14)]);
  });

  test('a message or a thread is equal to one with the same content', () {
    final at = DateTime.fromMillisecondsSinceEpoch(1000000);
    CommentMessage message({String text = 'Why?', DateTime? when}) =>
        CommentMessage(id: 'm', by: 'u1', name: 'Ann', at: when ?? at, text: text);
    expect(message(), message());
    expect(message().hashCode, message().hashCode);
    expect(message(), isNot(message(text: 'Because')));
    expect(message(), isNot(message(when: at.add(const Duration(seconds: 1)))));

    CommentThread thread({bool done = false, List<TextRange> ranges = const [TextRange(start: 1, end: 3)]}) =>
        CommentThread(id: 't', done: done, messages: [message()], ranges: ranges);
    expect(thread(), thread());
    expect(thread().hashCode, thread().hashCode);
    expect(thread(), isNot(thread(done: true)));
    expect(thread(), isNot(thread(ranges: const [TextRange(start: 1, end: 4)])));
    expect(thread(), isNot(CommentThread(id: 't', done: false, messages: const [], ranges: thread().ranges)));
  });

  test('a thread covers the offsets of its passages only', () {
    const thread = CommentThread(
      id: 't',
      done: false,
      messages: [],
      ranges: [TextRange(start: 2, end: 4), TextRange(start: 8, end: 10)],
    );
    expect(
      [for (var i = 1; i <= 10; i++) thread.covers(i)],
      [false, true, true, false, false, false, false, true, true, false],
    );
    expect(thread.span, const TextRange(start: 2, end: 10));
  });

  test('messages carry their date, and a node without text or date reads as empty', () async {
    await open('Hello wide world');
    final id = session.startThread(6, 10, 'Why?')!;
    session.edit(
      Edit([
        Change.create(Node(id: 'bare', type: 'msg', parent: id, key: 'zz', attributes: {'at': 1700000000})),
      ]),
    );
    final messages = threads().single.messages;
    expect(messages, hasLength(2));
    expect(messages.last.at, DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000));
    expect(messages.last.by, isEmpty);
    expect(messages.last.name, isEmpty);
    expect(messages.last.text, isEmpty);
  });

  test('deleting an unknown message does nothing', () async {
    await open('Hello wide world');
    session.startThread(6, 10, 'Why?');
    expect(session.deleteMessage('nowhere'), isFalse);
    expect(threads(), hasLength(1));
  });
}
