import 'package:bref/bref.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';

class _Host extends BrefHost {
  _Host(this.stored);

  final Map<String, String> stored;
  Object? failure;

  @override
  Future<List<NoteVersion>> versions() async {
    if (failure != null) throw failure!;
    return [
      for (final id in stored.keys)
        NoteVersion(id: id, at: DateTime(2026, 10, 5, 12, int.parse(id)), authors: const ['Alice']),
    ];
  }

  @override
  Future<String> version(String id) async => stored[id]!;
}

void main() {
  test('a difference of lines keeps what both have', () {
    String show(List<DiffLine> d) => d
        .map(
          (l) =>
              '${switch (l.kind) {
                DiffKind.same => '=',
                DiffKind.added => '+',
                DiffKind.removed => '-',
              }}${l.text}',
        )
        .join(' ');
    expect(show(lineDiff(['a', 'b', 'c', 'd'], ['a', 'x', 'c', 'd', 'e'])), '=a -b +x =c =d +e');
    expect(show(lineDiff(['a'], ['a'])), '=a');
    expect(show(lineDiff([], ['a'])), '+a');
    expect(show(lineDiff(['a', 'b'], ['b', 'a'])), '-a =b +a');
    expect(show(lineDiff(['a', 'b'], ['b', 'x', 'a'])), '-a =b +x +a');
    expect(show(lineDiff(['y', 'x', 'x'], ['x'])), '-y -x =x');
    expect(show(lineDiff(['y', 'x', 'x', 'z'], ['x'])), '-y =x -x -z');
    expect(show(lineDiff(['x'], ['y', 'x', 'x', 'z'])), '+y =x +x +z');
    expect(show(lineDiff(['a', 'b', 'a', 'b'], ['b', 'a', 'b', 'a'])), '-a =b =a =b +a');

    int lcsLength(List<String> a, List<String> b) {
      final dp = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
      for (var i = a.length - 1; i >= 0; i--) {
        for (var j = b.length - 1; j >= 0; j--) {
          dp[i][j] = a[i] == b[j] ? dp[i + 1][j + 1] + 1 : (dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
        }
      }
      return dp[0][0];
    }

    final samples = [
      <String>[],
      ['a'],
      ['a', 'b'],
      ['b', 'a'],
      ['a', 'b', 'a', 'c', 'b'],
      ['b', 'a', 'c', 'a', 'b', 'd'],
      ['x', 'y', 'x', 'y', 'x', 'z', 'x'],
      ['z', 'x', 'x', 'y', 'z'],
      ['p', 'q', 'r', 's'],
    ];
    for (final a in samples) {
      for (final b in samples) {
        final d = lineDiff(a, b);
        expect([
          for (final l in d)
            if (l.kind != DiffKind.added) l.text,
        ], a);
        expect([
          for (final l in d)
            if (l.kind != DiffKind.removed) l.text,
        ], b);
        expect(d.where((l) => l.kind == DiffKind.same).length, lcsLength(a, b));
      }
    }
  });

  test('lineDiff handles long texts in linear space and falls back past the limit', () {
    final before = List.generate(2000, (i) => 'line $i');
    final after = [...before];
    after[0] = 'head changed';
    after.removeAt(500);
    after.insert(1000, 'inserted');
    after[1500] = 'mid changed';
    after[after.length - 1] = 'tail changed';

    final diff = lineDiff(before, after);
    expect([
      for (final l in diff)
        if (l.kind != DiffKind.added) l.text,
    ], before);
    expect([
      for (final l in diff)
        if (l.kind != DiffKind.removed) l.text,
    ], after);
    expect(diff.where((l) => l.kind == DiffKind.same).length, 1996);

    final bigA = List.generate(2500, (i) => 'a$i');
    final bigB = List.generate(2500, (i) => 'b$i');
    final bigDiff = lineDiff(bigA, bigB);
    expect(bigDiff.length, 5000);
    expect(bigDiff.take(2500).every((l) => l.kind == DiffKind.removed), isTrue);
    expect(bigDiff.skip(2500).every((l) => l.kind == DiffKind.added), isTrue);
  });

  group('restoring', () {
    late FakeHub hub;
    late DocSession session;

    setUp(() async {
      hub = FakeHub('# Title\n\nOne line\nTwo lines 🎉 end');
      session = DocSession(hub.connect, clientId: 'me')..start();
      await hub.settle();
    });

    tearDown(() => session.dispose());

    test('replaces only what differs, in an edit that undo takes back', () async {
      session.replaceText('body', 9, 9, 'new ');
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final before = session.document['body']!.text!.text;
      expect(session.restoreText('# Title\n\nOne line\nTwo lines 🎉 end\r\nlast'), isTrue);
      expect(session.document['body']!.text!.text, '# Title\n\nOne line\nTwo lines 🎉 end\nlast\n');
      session.undo();
      expect(session.document['body']!.text!.text, before);
    });

    test('does nothing when the note is the version', () {
      expect(session.restoreText('# Title\n\nOne line\nTwo lines 🎉 end'), isFalse);
    });

    test('never splits a pair of surrogates', () {
      expect(session.restoreText('# Title\n\nOne line\nTwo lines 🎊 end'), isTrue);
      expect(session.document['body']!.text!.text, '# Title\n\nOne line\nTwo lines 🎊 end\n');
    });
  });

  testWidgets('the pane lists versions, shows what restoring changes and restores', (tester) async {
    final hub = FakeHub('one\ntwo');
    final session = DocSession(hub.connect, clientId: 'me')..start();
    addTearDown(session.dispose);
    await tester.runAsync(hub.settle);
    final host = _Host({'01': 'one\ntwo\nthree', '02': 'one\ntwo'});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HistoryPane(session: session, host: host),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('2026-10-05 12:01'), findsOneWidget);
    expect(find.text('Alice'), findsNWidgets(2));

    await tester.tap(find.text('2026-10-05 12:02'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Same as the note now'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();

    await tester.tap(find.text('2026-10-05 12:01'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('+ three'), findsOneWidget);
    await tester.tap(find.text('Restore this version'));
    await tester.pump();
    expect(session.document['body']!.text!.text, 'one\ntwo\nthree\n');
    expect(find.text('History'), findsOneWidget);
  });

  testWidgets('a host that fails is told, with a way to retry', (tester) async {
    final hub = FakeHub('one');
    final session = DocSession(hub.connect)..start();
    addTearDown(session.dispose);
    final host = _Host({})..failure = 'No network';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HistoryPane(session: session, host: host),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('No network'), findsOneWidget);
    host.failure = null;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('No earlier versions'), findsOneWidget);
  });

  testWidgets('preview updates live on remote and local session edits', (tester) async {
    final hub = FakeHub('one\ntwo');
    final session = DocSession(hub.connect, clientId: 'me')..start();
    final peer = DocSession(hub.connect, clientId: 'other')..start();
    addTearDown(session.dispose);
    addTearDown(peer.dispose);
    await tester.runAsync(hub.settle);

    final host = _Host({'01': 'one\ntwo\nthree'});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HistoryPane(session: session, host: host),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('2026-10-05 12:01'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('+ three'), findsOneWidget);
    expect(find.text('Restore this version'), findsOneWidget);

    // Remote peer edits the note so it now matches the previewed version.
    peer.replaceText('body', 7, 7, '\nthree');
    await tester.runAsync(hub.settle);
    await tester.pump();
    expect(find.text('Same as the note now'), findsOneWidget);
    expect(find.text('Restore this version'), findsNothing);

    // Remote peer diverges again.
    peer.replaceText('body', 4, 7, 'TWO');
    await tester.runAsync(hub.settle);
    await tester.pump();
    expect(find.textContaining('− TWO'), findsOneWidget);
    expect(find.textContaining('+ two'), findsOneWidget);
    expect(find.text('Restore this version'), findsOneWidget);

    // Local edit brings it back in sync.
    session.replaceText('body', 4, 7, 'two');
    await tester.pump();
    expect(find.text('Same as the note now'), findsOneWidget);
  });

  testWidgets('didUpdateWidget resubscribes on session change and reloads on host change', (tester) async {
    final hub1 = FakeHub('one\ntwo');
    final session1 = DocSession(hub1.connect, clientId: 'u1')..start();
    final hub2 = FakeHub('one\ntwo\nthree');
    final session2 = DocSession(hub2.connect, clientId: 'u2')..start();
    addTearDown(session1.dispose);
    addTearDown(session2.dispose);
    await tester.runAsync(() async {
      await hub1.settle();
      await hub2.settle();
    });

    final host1 = _Host({'01': 'one\ntwo\nthree'});
    final host2 = _Host({'05': 'fresh'});

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HistoryPane(session: session1, host: host1),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('2026-10-05 12:01'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('+ three'), findsOneWidget);

    // Switching session refreshes the diff and listens only to the new session.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HistoryPane(session: session2, host: host1),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Same as the note now'), findsOneWidget);

    session1.replaceText('body', 0, 3, 'ONE');
    await tester.pump();
    expect(find.text('Same as the note now'), findsOneWidget);

    session2.replaceText('body', 7, 13, '');
    await tester.pump();
    expect(find.textContaining('+ three'), findsOneWidget);

    // Switching host resets preview and loads the new host's versions.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HistoryPane(session: session2, host: host2),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('2026-10-05 12:05'), findsOneWidget);
    expect(find.text('2026-10-05 12:01'), findsNothing);
  });

  testWidgets('large diffs render lazily with ListView.builder', (tester) async {
    final before = List.generate(500, (i) => 'old line $i').join('\n');
    final after = List.generate(500, (i) => 'new line $i').join('\n');
    final hub = FakeHub(before);
    final session = DocSession(hub.connect, clientId: 'me')..start();
    addTearDown(session.dispose);
    await tester.runAsync(hub.settle);

    final host = _Host({'01': after});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 300,
            child: HistoryPane(session: session, host: host),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('2026-10-05 12:01'));
    await tester.pump();
    await tester.pump();

    final listView = tester.widget<ListView>(find.byType(ListView));
    expect(listView.childrenDelegate, isA<SliverChildBuilderDelegate>());
    expect(find.textContaining('− old line 0'), findsOneWidget);
    expect(find.textContaining('+ new line 499'), findsNothing);

    await tester.scrollUntilVisible(find.textContaining('+ new line 499'), 500, scrollable: find.byType(Scrollable));
    expect(find.textContaining('+ new line 499'), findsOneWidget);
  });
}
