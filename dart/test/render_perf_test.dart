import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bref/bref.dart';
import 'package:bref/src/render.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';
import 'package:trame/trame.dart';

/// Full-document reference scan of authorship runs, merging adjacent runs by
/// the same author and clamping to the note text length (excluding trailing
/// paragraph mark).
List<Passage> referenceAuthorship(DocSession session, BrefTheme theme) {
  final ops = session.document[noteBody]?.text?.ops ?? const <Op>[];
  final merged = <({int start, int end, String by})>[];
  var at = 0;
  for (final op in ops) {
    final end = at + op.length;
    final by = op.attributes?['by'];
    if (by != null) {
      if (merged.isNotEmpty && merged.last.by == by && merged.last.end == at) {
        merged[merged.length - 1] = (start: merged.last.start, end: end, by: by);
      } else {
        merged.add((start: at, end: end, by: by));
      }
    }
    at = end;
  }
  final length = math.max(0, at - 1);
  return [
    for (final r in merged)
      if (math.min(r.start, length) < math.min(r.end, length))
        (
          from: math.min(r.start, length),
          to: math.min(r.end, length),
          color: theme.author(r.by).withValues(alpha: 0.25),
        ),
  ];
}

class _RecordedRect {
  const _RecordedRect(this.rect, this.argb);
  final Rect rect;
  final int argb;
}

/// Captures filled rects and rrects drawn onto a real [Canvas] for assertions
/// on painted colors, coordinates, and z-order.
class _SpyCanvas implements Canvas {
  _SpyCanvas(this._inner);

  final Canvas _inner;
  final rects = <_RecordedRect>[];
  final rrects = <_RecordedRect>[];

  @override
  void drawRect(Rect rect, Paint paint) {
    rects.add(_RecordedRect(rect, paint.color.toARGB32()));
    _inner.drawRect(rect, paint);
  }

  @override
  void drawRRect(RRect rrect, Paint paint) {
    rrects.add(_RecordedRect(rrect.outerRect, paint.color.toARGB32()));
    _inner.drawRRect(rrect, paint);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    // Forward all other Canvas methods directly to the backing canvas.
    switch (invocation.memberName) {
      case #save:
        _inner.save();
      case #restore:
        _inner.restore();
      case #clipRect:
        _inner.clipRect(invocation.positionalArguments[0] as Rect);
      case #translate:
        _inner.translate(invocation.positionalArguments[0] as double, invocation.positionalArguments[1] as double);
      case #drawParagraph:
        _inner.drawParagraph(
          invocation.positionalArguments[0] as ui.Paragraph,
          invocation.positionalArguments[1] as Offset,
        );
      case #drawLine:
        _inner.drawLine(
          invocation.positionalArguments[0] as Offset,
          invocation.positionalArguments[1] as Offset,
          invocation.positionalArguments[2] as Paint,
        );
      case #drawPath:
        _inner.drawPath(invocation.positionalArguments[0] as Path, invocation.positionalArguments[1] as Paint);
      default:
        return super.noSuchMethod(invocation);
    }
  }
}

class _SpyPaintingContext extends PaintingContext {
  _SpyPaintingContext(this._spyCanvas) : super(ContainerLayer(), Rect.largest);

  final _SpyCanvas _spyCanvas;

  @override
  Canvas get canvas => _spyCanvas;
}

_SpyCanvas _paintNote(RenderNote renderNote) {
  final recorder = ui.PictureRecorder();
  final spy = _SpyCanvas(Canvas(recorder));
  final context = _SpyPaintingContext(spy);
  renderNote.paint(context, Offset.zero);
  recorder.endRecording().dispose();
  return spy;
}

void main() {
  NoteMarks marks(WidgetTester tester) => tester.widget<NoteViewport>(find.byType(NoteViewport)).marks;

  RenderNote renderNote(WidgetTester tester) => tester.renderObject<RenderNote>(find.byType(NoteViewport));

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  }

  group('incremental authorship parity', () {
    testWidgets(
      'matches full document scan across local, remote multi-author, deletions, retain attrs, undo/redo, restoreText and comments',
      (tester) async {
        final hub = FakeHub('alpha beta gamma\ndelta epsilon');
        final alice = DocSession(hub.connect, clientId: 'alice')..start();
        final bob = DocSession(hub.connect, clientId: 'bob')..start();
        final carol = DocSession(hub.connect, clientId: 'carol')..start();
        addTearDown(alice.dispose);
        addTearDown(bob.dispose);
        addTearDown(carol.dispose);
        await tester.runAsync(hub.settle);

        final comments = BrefComments(alice)..authorship = true;
        addTearDown(comments.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BrefEditor(session: alice, comments: comments, autofocus: true),
            ),
          ),
        );
        await tester.pump();
        final theme = BrefTheme.of(tester.element(find.byType(BrefEditor)));

        void expectParity({int extraPassages = 0}) {
          final actual = marks(tester).passages;
          final expected = referenceAuthorship(alice, theme);
          expect(actual.length, expected.length + extraPassages);
          expect(actual.sublist(0, expected.length), expected);
        }

        expectParity();

        // 1. Local edits by alice: insert at start, middle, end
        alice.edit(
          Edit([
            Change.text(noteBody, Delta()..insert('Lead ', {'by': 'alice'})),
          ]),
        );
        await tester.pump();
        expectParity();

        alice.edit(
          Edit([
            Change.text(
              noteBody,
              Delta()
                ..retain(11)
                ..insert('mid ', {'by': 'alice'}),
            ),
          ]),
        );
        await tester.pump();
        expectParity();

        final endBefore = alice.document[noteBody]!.textLength! - 1;
        alice.edit(
          Edit([
            Change.text(
              noteBody,
              Delta()
                ..retain(endBefore)
                ..insert(' tail', {'by': 'alice'}),
            ),
          ]),
        );
        await tester.pump();
        expectParity();

        // 2. Insert without 'by' splitting alice's run
        alice.replaceText(noteBody, 2, 2, 'RAW');
        await tester.pump();
        expectParity();

        await tester.runAsync(hub.settle);
        await tester.pump();
        expectParity();

        // 3. Remote multi-author edits (bob and carol) + concurrent local edit
        bob.edit(
          Edit([
            Change.text(
              noteBody,
              Delta()
                ..retain(10)
                ..insert('BOB ', {'by': 'bob'}),
            ),
          ]),
        );
        carol.edit(
          Edit([
            Change.text(
              noteBody,
              Delta()
                ..retain(20)
                ..insert('CAROL ', {'by': 'carol'}),
            ),
          ]),
        );
        alice.edit(
          Edit([
            Change.text(
              noteBody,
              Delta()
                ..retain(15)
                ..insert('ALICE ', {'by': 'alice'}),
            ),
          ]),
        );
        await tester.runAsync(hub.settle);
        await tester.pump();
        expectParity();

        // 4. Delete middle run of bob so adjacent runs merge properly
        final textNow = alice.document[noteBody]!.text!.text;
        final bobAt = textNow.indexOf('BOB ');
        expect(bobAt, greaterThanOrEqualTo(0));
        alice.edit(
          Edit([
            Change.text(
              noteBody,
              Delta()
                ..retain(bobAt)
                ..delete(4),
            ),
          ]),
        );
        await tester.pump();
        expectParity();

        // Insert bob inside alice's run, then delete bob to force alice+alice merge
        alice.edit(
          Edit([
            Change.text(noteBody, Delta()..insert('AAAA', {'by': 'alice'})),
          ]),
        );
        await tester.pump();
        expectParity();
        alice.edit(
          Edit([
            Change.text(
              noteBody,
              Delta()
                ..retain(2)
                ..insert('BB', {'by': 'bob'}),
            ),
          ]),
        );
        await tester.pump();
        expectParity();
        alice.edit(
          Edit([
            Change.text(
              noteBody,
              Delta()
                ..retain(2)
                ..delete(2),
            ),
          ]),
        );
        await tester.pump();
        expectParity();

        // 5. Partial deletion spanning across multiple runs
        alice.edit(
          Edit([
            Change.text(
              noteBody,
              Delta()
                ..retain(3)
                ..delete(14),
            ),
          ]),
        );
        await tester.pump();
        expectParity();

        // 6. Retain with attribute modification (set 'by', change 'by', remove 'by' with '')
        alice.edit(
          Edit([
            Change.text(
              noteBody,
              Delta()
                ..retain(4, {'by': 'carol'})
                ..retain(3)
                ..retain(5, {'by': ''}),
            ),
          ]),
        );
        await tester.pump();
        expectParity();

        // 7. Non-'by' attribute retain (comment thread + draft) keeps authorship intact and layers above it
        final tid = alice.startThread(1, 8, 'Check this')!;
        await tester.pump();
        expectParity(extraPassages: 1);
        expect(marks(tester).passages.last.from, 1);
        expect(marks(tester).passages.last.to, 8);

        alice.resolve(tid);
        comments.select(null);
        await tester.pump();
        expectParity();

        // 8. Undo / redo sequence (including undoing deletions and attribute edits)
        for (var i = 0; i < 4; i++) {
          alice.undo();
          await tester.pump();
          expectParity();
        }
        for (var i = 0; i < 3; i++) {
          alice.redo();
          await tester.pump();
          expectParity();
        }

        // 9. restoreText preserves untouched authors around replaced middle
        alice.restoreText('restored middle\nline two');
        await tester.pump();
        expectParity();

        // 10. Total deletion of all text and re-insertion
        final totalLen = alice.document[noteBody]!.textLength! - 1;
        alice.edit(Edit([Change.text(noteBody, Delta()..delete(totalLen))]));
        await tester.pump();
        expectParity();
        expect(marks(tester).passages, isEmpty);

        alice.edit(
          Edit([
            Change.text(noteBody, Delta()..insert('fresh start', {'by': 'alice'})),
          ]),
        );
        await tester.runAsync(hub.settle);
        await tester.pump();
        expectParity();

        await finish(tester);
      },
    );

    testWidgets('handles authorship off/on/off toggle, session swap, comments swap, and initial doc load', (
      tester,
    ) async {
      final hub1 = FakeHub.tree(
        Edit([
          Change.create(
            Node(
              id: noteBody,
              type: 'text',
              key: 'V',
              text: Delta([
                const Op.insert('Alice ', {'by': 'alice'}),
                const Op.insert('Bob', {'by': 'bob'}),
                const Op.insert('\n'),
              ]),
            ),
          ),
        ]),
      );
      final session1 = DocSession(hub1.connect, clientId: 'alice')..start();
      addTearDown(session1.dispose);
      final comments1 = BrefComments(session1)..authorship = true;
      addTearDown(comments1.dispose);

      // Mount BEFORE hub1 settles so initial ChangeKind.create arrives while authorship == true
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrefEditor(session: session1, comments: comments1),
          ),
        ),
      );
      await tester.runAsync(hub1.settle);
      await tester.pump();
      final theme = BrefTheme.of(tester.element(find.byType(BrefEditor)));
      expect(marks(tester).passages, referenceAuthorship(session1, theme));

      // Toggle OFF -> cache cleared, passages empty, edits while off do not emit authorship
      comments1.authorship = false;
      await tester.pump();
      expect(marks(tester).passages, isEmpty);

      session1.edit(
        Edit([
          Change.text(
            noteBody,
            Delta()
              ..retain(6)
              ..insert('Carol ', {'by': 'carol'}),
          ),
        ]),
      );
      await tester.pump();
      expect(marks(tester).passages, isEmpty);

      // Toggle ON -> lazily rebuilt from document, then follows subsequent edits incrementally
      comments1.authorship = true;
      await tester.pump();
      expect(marks(tester).passages, referenceAuthorship(session1, theme));

      session1.edit(
        Edit([
          Change.text(
            noteBody,
            Delta()
              ..retain(12)
              ..delete(3)
              ..insert('Dave', {'by': 'dave'}),
          ),
        ]),
      );
      await tester.pump();
      expect(marks(tester).passages, referenceAuthorship(session1, theme));

      // Swap widget.comments to null then back
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrefEditor(session: session1, comments: null, theme: theme),
          ),
        ),
      );
      await tester.pump();
      expect(marks(tester).passages, isEmpty);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrefEditor(session: session1, comments: comments1, theme: theme),
          ),
        ),
      );
      await tester.pump();
      expect(marks(tester).passages, referenceAuthorship(session1, theme));

      // Swap widget.session to a completely different session + comments
      final hub2 = FakeHub.tree(
        Edit([
          Change.create(
            Node(
              id: noteBody,
              type: 'text',
              key: 'V',
              text: Delta([
                const Op.insert('Second ', {'by': 'eve'}),
                const Op.insert('note', {'by': 'frank'}),
                const Op.insert('\n'),
              ]),
            ),
          ),
        ]),
      );
      final session2 = DocSession(hub2.connect, clientId: 'eve')..start();
      addTearDown(session2.dispose);
      await tester.runAsync(hub2.settle);
      final comments2 = BrefComments(session2)..authorship = true;
      addTearDown(comments2.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrefEditor(session: session2, comments: comments2, theme: theme),
          ),
        ),
      );
      await tester.pump();
      expect(marks(tester).passages, referenceAuthorship(session2, theme));

      // Incremental edits on session2 stay in parity
      session2.edit(
        Edit([
          Change.text(
            noteBody,
            Delta()
              ..retain(7)
              ..insert('fresh ', {'by': 'eve'}),
          ),
        ]),
      );
      await tester.pump();
      expect(marks(tester).passages, referenceAuthorship(session2, theme));

      // Final toggle OFF clears passages
      comments2.authorship = false;
      await tester.pump();
      expect(marks(tester).passages, isEmpty);

      await finish(tester);
    });
  });

  group('RenderNote indexed paint', () {
    testWidgets(
      'paints only visible passages and peers across multi-screen note with 500+ passages preserving z-order',
      (tester) async {
        // Build a 250-line note (many screens tall at 400px viewport height).
        const lineCount = 250;
        final lines = [
          for (var i = 0; i < lineCount; i++) 'Line ${i.toString().padLeft(3, '0')} content for rendering perf test',
        ];
        final lineStarts = <int>[];
        var offset = 0;
        for (final l in lines) {
          lineStarts.add(offset);
          offset += l.length + 1;
        }
        final hub = FakeHub(lines.join('\n'));
        final session = DocSession(hub.connect, clientId: 'me')..start();
        addTearDown(session.dispose);
        await tester.runAsync(hub.settle);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(width: 600, height: 400, child: BrefEditor(session: session)),
            ),
          ),
        );
        await tester.pump();
        final theme = BrefTheme.of(tester.element(find.byType(BrefEditor)));

        final noteMarks = marks(tester);
        final noteRender = renderNote(tester);
        final scroll = tester.widget<Scrollable>(find.byType(Scrollable)).controller!;

        // Distinct marker colors for specific lines and z-order checks.
        const topAuthColor = Color(0x4011AA22);
        const topCommentColor = Color(0x80FFAA00);
        const midColor = Color(0x402244EE);
        const bottomColor = Color(0x40DD2288);
        const spanningColor = Color(0x3055AA99);
        const fillerColor = Color(0x20888888);

        // Build 500+ passages: 2 per line across all 250 lines, plus a multi-screen
        // spanning passage, degenerate empty passages, and out-of-order z-order markers.
        final passages = <Passage>[
          // Spanning passage covering the entire note (from line 0 to last line).
          (from: lineStarts[0], to: lineStarts[lineCount - 1] + 15, color: spanningColor),
          // Empty passage (must be ignored).
          (from: lineStarts[2], to: lineStarts[2], color: const Color(0xFFFF00FF)),
        ];
        for (var i = 0; i < lineCount; i++) {
          final s = lineStarts[i];
          final colorA = switch (i) {
            2 => topAuthColor,
            120 => midColor,
            248 => bottomColor,
            _ => fillerColor,
          };
          passages
            ..add((from: s, to: s + 12, color: colorA))
            ..add((from: s + 14, to: s + 26, color: fillerColor));
        }
        // Unsorted late passage overlapping line 2 (must paint AFTER topAuthColor).
        passages.add((from: lineStarts[2] + 2, to: lineStarts[2] + 10, color: topCommentColor));
        expect(passages.length, greaterThan(500));

        // Multiple peers: top (selection + caret), mid (selection + caret),
        // bottom (selection + caret), and top collapsed caret.
        const peerTopSid = 1;
        const peerMidSid = 2;
        const peerBottomSid = 3;
        const peerCaretOnlySid = 4;
        noteMarks
          ..passages = passages
          ..peers = [
            (sid: peerTopSid, name: 'TopPeer', base: lineStarts[3], extent: lineStarts[3] + 10),
            (sid: peerMidSid, name: 'MidPeer', base: lineStarts[120], extent: lineStarts[120] + 10),
            (sid: peerBottomSid, name: 'BotPeer', base: lineStarts[248], extent: lineStarts[248] + 10),
            (sid: peerCaretOnlySid, name: 'CaretPeer', base: lineStarts[4] + 5, extent: lineStarts[4] + 5),
          ]
          ..base = lineStarts[1]
          ..extent = lineStarts[1] + 8
          ..caret = false
          ..changed();
        await tester.pump();

        int argb(Color c) => c.toARGB32();
        final peerTopSel = argb(theme.peer(peerTopSid).withValues(alpha: 0.2));
        final peerMidSel = argb(theme.peer(peerMidSid).withValues(alpha: 0.2));
        final peerBottomSel = argb(theme.peer(peerBottomSid).withValues(alpha: 0.2));

        // 1. At scroll top (0.0): top passages, spanning passage, top peer & local selection painted;
        //    mid & bottom passages/peers NOT painted.
        final topSpy = _paintNote(noteRender);
        final topColors = topSpy.rects.map((r) => r.argb).toList();
        expect(topColors, contains(argb(spanningColor)));
        expect(topColors, contains(argb(topAuthColor)));
        expect(topColors, contains(argb(topCommentColor)));
        expect(topColors, contains(peerTopSel));
        expect(topColors, contains(argb(theme.peer(peerTopSid))));
        expect(topColors, contains(argb(theme.peer(peerCaretOnlySid))));
        expect(topColors, contains(argb(theme.selection)));
        expect(topColors, isNot(contains(argb(midColor))));
        expect(topColors, isNot(contains(argb(bottomColor))));
        expect(topColors, isNot(contains(peerMidSel)));
        expect(topColors, isNot(contains(peerBottomSel)));
        expect(topColors, isNot(contains(argb(const Color(0xFFFF00FF)))));

        // Strict z-order on line 2: topCommentColor (later in marks.passages) paints AFTER topAuthColor.
        expect(topColors.indexOf(argb(topAuthColor)), lessThan(topColors.indexOf(argb(topCommentColor))));

        // Collapse selection and toggle caret blink on/off (exercises cached index repaint).
        noteMarks
          ..base = lineStarts[1] + 3
          ..extent = lineStarts[1] + 3
          ..caret = true
          ..changed();
        await tester.pump();
        final blinkOnSpy = _paintNote(noteRender);
        expect(blinkOnSpy.rects.map((r) => r.argb), contains(argb(theme.caret)));
        expect(blinkOnSpy.rects.map((r) => r.argb), contains(argb(topAuthColor)));

        noteMarks
          ..caret = false
          ..changed();
        await tester.pump();
        final blinkOffSpy = _paintNote(noteRender);
        expect(blinkOffSpy.rects.map((r) => r.argb), isNot(contains(argb(theme.caret))));
        expect(blinkOffSpy.rects.map((r) => r.argb), contains(argb(topAuthColor)));

        // 2. Scroll to middle (line 120): mid passage, spanning passage & mid peer painted;
        //    top & bottom markers NOT painted.
        final midY = noteRender.contentCaretRect(lineStarts[120]).top - 100;
        scroll.jumpTo(midY.clamp(0.0, scroll.position.maxScrollExtent));
        await tester.pump();

        final midSpy = _paintNote(noteRender);
        final midColors = midSpy.rects.map((r) => r.argb).toList();
        expect(midColors, contains(argb(spanningColor)));
        expect(midColors, contains(argb(midColor)));
        expect(midColors, contains(peerMidSel));
        expect(midColors, contains(argb(theme.peer(peerMidSid))));
        expect(midColors, isNot(contains(argb(topAuthColor))));
        expect(midColors, isNot(contains(argb(topCommentColor))));
        expect(midColors, isNot(contains(argb(bottomColor))));
        expect(midColors, isNot(contains(peerTopSel)));
        expect(midColors, isNot(contains(peerBottomSel)));

        // 3. Scroll to bottom (line 240): bottom passage, spanning passage & bottom peer painted;
        //    top & mid markers NOT painted.
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pump();

        final botSpy = _paintNote(noteRender);
        final botColors = botSpy.rects.map((r) => r.argb).toList();
        expect(botColors, contains(argb(spanningColor)));
        expect(botColors, contains(argb(bottomColor)));
        expect(botColors, contains(peerBottomSel));
        expect(botColors, contains(argb(theme.peer(peerBottomSid))));
        expect(botColors, isNot(contains(argb(topAuthColor))));
        expect(botColors, isNot(contains(argb(midColor))));
        expect(botColors, isNot(contains(peerTopSel)));
        expect(botColors, isNot(contains(peerMidSel)));

        await finish(tester);
      },
    );
  });
}
