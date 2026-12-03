import 'dart:ui' show Tristate;

import 'package:bref/bref.dart';
import 'package:bref/src/mentions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return la > lb ? (la + 0.05) / (lb + 0.05) : (lb + 0.05) / (la + 0.05);
}

class _HistoryHost extends BrefHost {
  _HistoryHost(this.stored);

  final Map<String, String> stored;
  Object? failure;

  @override
  Future<List<NoteVersion>> versions() async {
    if (failure != null) throw failure!;
    return [
      for (final id in stored.keys)
        NoteVersion(id: id, at: DateTime(2026, 10, 5, 12, int.parse(id)), authors: const ['Alice', 'Bob']),
    ];
  }

  @override
  Future<String> version(String id) async => stored[id]!;
}

void main() {
  group('BrefTheme WCAG contrast (light and dark)', () {
    for (final (name, themeData) in [('light', ThemeData.light()), ('dark', ThemeData.dark())]) {
      testWidgets('$name mode meets WCAG AA contrast ratios', (tester) async {
        late BrefTheme bref;
        late ColorScheme colors;
        await tester.pumpWidget(
          MaterialApp(
            theme: themeData,
            home: Builder(
              builder: (context) {
                bref = BrefTheme.of(context);
                colors = Theme.of(context).colorScheme;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        expect(_contrast(bref.markup, colors.surface), greaterThanOrEqualTo(4.5), reason: '$name markup');
        expect(_contrast(colors.onSurface, bref.highlight), greaterThanOrEqualTo(4.5), reason: '$name highlight');
        expect(_contrast(colors.onSurface, bref.diffAdded), greaterThanOrEqualTo(4.5), reason: '$name diffAdded');
        expect(_contrast(colors.onSurface, bref.diffRemoved), greaterThanOrEqualTo(4.5), reason: '$name diffRemoved');

        for (final (i, c) in bref.callouts.indexed) {
          expect(_contrast(c, colors.surface), greaterThanOrEqualTo(4.5), reason: '$name callouts[$i]');
        }
        for (final (i, c) in bref.peers.indexed) {
          final fg = BrefTheme.onPeer(c);
          expect(_contrast(fg, c), greaterThanOrEqualTo(4.5), reason: '$name onPeer(peers[$i])');
        }
      });
    }

    testWidgets('light and dark modes adapt highlight, callouts, peers, series and diff colors', (tester) async {
      late BrefTheme light;
      late BrefTheme dark;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: Builder(
            builder: (context) {
              light = BrefTheme.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('dark'),
          theme: ThemeData.dark(),
          home: Builder(
            builder: (context) {
              dark = BrefTheme.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(dark.highlight, isNot(light.highlight));
      expect(dark.callouts, isNot(light.callouts));
      expect(dark.peers, isNot(light.peers));
      expect(dark.series, isNot(light.series));
      expect(dark.diffAdded, isNot(light.diffAdded));
      expect(dark.diffRemoved, isNot(light.diffRemoved));
      expect(BrefTheme.onPeer(Colors.white), Colors.black);
      expect(BrefTheme.onPeer(Colors.black), Colors.white);
    });
  });

  group('BrefStrings accessibility labels', () {
    test('provides back and semantic defaults without breaking overrides', () {
      const s = BrefStrings();
      expect(s.back, 'Back');
      expect(s.commentsRegion, 'Comments');
      expect(s.historyRegion, 'History');
      expect(s.suggestionsRegion, 'Suggestions');
      expect(s.diffAdded, 'Added');
      expect(s.diffRemoved, 'Removed');
      expect(s.diffContext, 'Unchanged');
      expect(s.resolvedLabel, 'Resolved');
      expect(s.openLink, 'Open link');
      expect(s.toggleTask, 'Toggle task');
      expect(s.editorLabel, 'Note editor');
    });
  });

  group('CommentsPane accessibility', () {
    testWidgets('semantics, >=44dp targets, avatar contrast, and textScaler 2.0x without overflow', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final hub = FakeHub('Hello wide world');
        final session = DocSession(hub.connect, clientId: 'u1')..start();
        addTearDown(session.dispose);
        await tester.runAsync(hub.settle);

        final comments = BrefComments(session);
        addTearDown(comments.dispose);

        final t1 = session.startThread(0, 5, 'First comment')!;
        session.reply(t1, 'A reply to the first comment');
        final t2 = session.startThread(6, 10, 'Resolved thread')!;
        session.resolve(t2);
        comments.startDraft(const TextRange(start: 11, end: 16));
        comments.select(t1);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: Scaffold(
                body: SizedBox(
                  width: 300,
                  height: 600,
                  child: CommentsPane(comments: comments, onClose: () {}),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        expect(find.bySemanticsLabel('Comments'), findsWidgets);
        expect(find.byTooltip('Close'), findsOneWidget);
        expect(find.byTooltip('Who wrote what'), findsOneWidget);

        for (final finder in [
          find.byTooltip('Who wrote what'),
          find.byTooltip('Close'),
          find.byTooltip('More').first,
          find.byTooltip('Post'),
        ]) {
          final size = tester.getSize(finder);
          expect(size.width, greaterThanOrEqualTo(44), reason: '$finder width');
          expect(size.height, greaterThanOrEqualTo(44), reason: '$finder height');
        }

        // Check CircleAvatar contrast uses BrefTheme.onPeer (>= 4.5:1).
        final avatars = tester.widgetList<CircleAvatar>(find.byType(CircleAvatar));
        expect(avatars, isNotEmpty);
        for (final avatar in avatars) {
          final bg = avatar.backgroundColor!;
          final text = (avatar.child! as FittedBox).child! as Text;
          expect(_contrast(text.style!.color!, bg), greaterThanOrEqualTo(4.5));
        }

        // Check active thread semantics node reports selected state.
        final activeNode = tester.getSemantics(find.text('First comment'));
        bool hasSelectedAncestor(SemanticsNode? node) {
          for (var n = node; n != null; n = n.parent) {
            if (n.flagsCollection.isSelected == Tristate.isTrue) return true;
          }
          return false;
        }

        expect(hasSelectedAncestor(activeNode), isTrue);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('empty state has liveRegion and no overflow at textScaler 2.0x', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final hub = FakeHub('Hello');
        final session = DocSession(hub.connect)..start();
        addTearDown(session.dispose);
        await tester.runAsync(hub.settle);

        final comments = BrefComments(session);
        addTearDown(comments.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: Scaffold(
                body: SizedBox(width: 260, height: 400, child: CommentsPane(comments: comments)),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        final emptyNode = tester.getSemantics(find.text('No comments'));
        expect(emptyNode.flagsCollection.isLiveRegion, isTrue);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      } finally {
        semantics.dispose();
      }
    });
  });

  group('HistoryPane accessibility', () {
    testWidgets('uses strings.back, >=48dp tiles, theme diff colors, semantics, and textScaler 2.0x', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final hub = FakeHub('one\ntwo');
        final session = DocSession(hub.connect, clientId: 'me')..start();
        addTearDown(session.dispose);
        await tester.runAsync(hub.settle);

        final host = _HistoryHost({'01': 'one\nTHREE'});
        late BrefTheme darkBref;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: Scaffold(
                body: Builder(
                  builder: (context) {
                    darkBref = BrefTheme.of(context);
                    return SizedBox(
                      width: 300,
                      height: 500,
                      child: HistoryPane(session: session, host: host, onClose: () {}),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        // ListTile must not be dense and must be >= 48dp tall.
        final tile = tester.widget<ListTile>(find.byType(ListTile));
        expect(tile.dense, isNot(true));
        expect(tester.getSize(find.byType(ListTile)).height, greaterThanOrEqualTo(48));

        final closeSize = tester.getSize(find.byTooltip('Close'));
        expect(closeSize.width, greaterThanOrEqualTo(44));
        expect(closeSize.height, greaterThanOrEqualTo(44));

        // Open version preview.
        await tester.tap(find.byType(ListTile));
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Back button uses strings.back ('Back') and is >= 44x44dp.
        final backButton = find.byTooltip('Back');
        expect(backButton, findsOneWidget);
        final backSize = tester.getSize(backButton);
        expect(backSize.width, greaterThanOrEqualTo(44));
        expect(backSize.height, greaterThanOrEqualTo(44));

        // Diff lines use BrefTheme diffAdded/diffRemoved and expose semantic labels.
        final addedContainer = tester.widget<Container>(
          find.ancestor(of: find.text('+ THREE'), matching: find.byType(Container)).first,
        );
        final removedContainer = tester.widget<Container>(
          find.ancestor(of: find.text('− two'), matching: find.byType(Container)).first,
        );
        expect(addedContainer.color, darkBref.diffAdded);
        expect(removedContainer.color, darkBref.diffRemoved);

        expect(find.bySemanticsLabel('Added: THREE'), findsOneWidget);
        expect(find.bySemanticsLabel('Removed: two'), findsOneWidget);
        expect(find.bySemanticsLabel('Unchanged: one'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('error state exposes liveRegion and >=44dp retry target at textScaler 2.0x', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final hub = FakeHub('one');
        final session = DocSession(hub.connect)..start();
        addTearDown(session.dispose);
        final host = _HistoryHost({})..failure = 'Network down';

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: Scaffold(
                body: SizedBox(
                  width: 280,
                  height: 400,
                  child: HistoryPane(session: session, host: host),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        final errNode = tester.getSemantics(find.text('Network down'));
        expect(errNode.flagsCollection.isLiveRegion, isTrue);
        expect(tester.getSize(find.widgetWithText(TextButton, 'Retry')).height, greaterThanOrEqualTo(44));
      } finally {
        semantics.dispose();
      }
    });
  });

  group('MentionMenu accessibility', () {
    testWidgets('>=44dp rows, selected semantics, and textScaler 2.0x without overflow', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final proposals = [
          Proposal('Alice Wonderland', () {}, detail: 'Product design lead', icon: const Icon(Icons.person)),
          Proposal('Bob Builder', () {}, detail: 'Engineering'),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: Scaffold(
                body: SizedBox(
                  width: 400,
                  height: 500,
                  child: MentionMenu(
                    anchor: const Rect.fromLTWH(16, 40, 2, 20),
                    found: proposals,
                    chosen: 1,
                    strings: const BrefStrings(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        for (final inkWell in tester.elementList(find.byType(InkWell))) {
          final box = inkWell.renderObject! as RenderBox;
          expect(box.size.height, greaterThanOrEqualTo(44));
        }

        final bobNode = tester.getSemantics(find.text('Bob Builder'));
        bool isSelected(SemanticsNode? node) {
          for (var n = node; n != null; n = n.parent) {
            if (n.flagsCollection.isSelected == Tristate.isTrue) return true;
          }
          return false;
        }

        expect(isSelected(bobNode), isTrue);
        expect(isSelected(tester.getSemantics(find.text('Alice Wonderland'))), isFalse);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('liveRegion on note and steps with textScaler 2.0x without overflow', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: const Scaffold(
                body: SizedBox(
                  width: 400,
                  height: 500,
                  child: MentionMenu(
                    anchor: Rect.fromLTWH(16, 40, 2, 20),
                    found: [],
                    chosen: 0,
                    strings: BrefStrings(),
                    note: 'No result',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(tester.getSemantics(find.text('No result')).flagsCollection.isLiveRegion, isTrue);

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: Scaffold(
                body: SizedBox(
                  width: 400,
                  height: 500,
                  child: MentionMenu(
                    anchor: const Rect.fromLTWH(16, 40, 2, 20),
                    found: const [],
                    chosen: 0,
                    strings: const BrefStrings(),
                    steps: const ['Searching notes…', 'Reading matches…'],
                    onCancel: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(tester.getSemantics(find.text('Reading matches…')).flagsCollection.isLiveRegion, isTrue);
        expect(tester.getSize(find.widgetWithText(TextButton, 'Cancel')).height, greaterThanOrEqualTo(44));
      } finally {
        semantics.dispose();
      }
    });
  });
}
