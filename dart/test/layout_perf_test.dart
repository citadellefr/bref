import 'dart:math';
import 'dart:ui' as ui;

import 'package:bref/src/host.dart';
import 'package:bref/src/host_cache.dart';
import 'package:bref/src/layout.dart';
import 'package:bref/src/line_view.dart';
import 'package:bref/src/note_syntax.dart';
import 'package:bref/src/note_text.dart';
import 'package:bref/src/syntax.dart';
import 'package:bref/src/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/trame.dart';

Future<BrefTheme> _theme(WidgetTester tester) async {
  late BrefTheme theme;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          theme = BrefTheme.of(context);
          return const SizedBox();
        },
      ),
    ),
  );
  return theme;
}

void _applyEdit(NoteText text, NoteSyntax syntax, NoteLayout layout, Delta delta) {
  final splice = text.apply(delta);
  if (splice == null) return;
  layout.splice(splice, syntax.splice(splice));
}

void _paintFigure(Figure figure) {
  final recorder = ui.PictureRecorder();
  figure.paint(Canvas(recorder), Offset.zero);
  recorder.endRecording().dispose();
}

void _paintText(TextView view) {
  final recorder = ui.PictureRecorder();
  view.painter.paint(Canvas(recorder), Offset.zero);
  recorder.endRecording().dispose();
}

String _chartBlock(int id) => '```chart\ntype: bar\ntitle: C$id\n| X | V |\n| --- | --- |\n| A | ${id + 1} |\n```';

List<Object?> _syntaxSnapshot(LineSyntax s) {
  final t = s.table;
  final table = t == null
      ? null
      : [
          t.first,
          t.last,
          t.align,
          [for (final c in t.cells) (c.start, c.end)],
          t.header,
          t.delimiter,
        ];
  final f = s.figure;
  final figure = f == null ? null : [f.first, f.last, f.kind, f.source];
  return [s.ends, s.marks, s.heading, s.block, s.callout, table, figure, s.swaps];
}

void _expectSyntaxParity(NoteText text, NoteSyntax incremental, String expected) {
  expect(text.text, expected);
  final freshText = NoteText('$expected\n');
  final freshSyntax = NoteSyntax(freshText);
  expect(text.lineCount, freshText.lineCount);
  expect(text.length, freshText.length);
  for (var i = 0; i < text.lineCount; i++) {
    expect(text.line(i), freshText.line(i), reason: 'line $i');
    expect(text.lineStart(i), freshText.lineStart(i), reason: 'lineStart($i)');
    expect(text.lineEnd(i), freshText.lineEnd(i), reason: 'lineEnd($i)');
    expect(text.lineAt(text.lineStart(i)), i, reason: 'lineAt(start $i)');
    expect(text.lineAt(text.lineEnd(i)), i, reason: 'lineAt(end $i)');
    expect(
      _syntaxSnapshot(incremental.line(i)),
      _syntaxSnapshot(freshSyntax.line(i)),
      reason: 'syntax mismatch on line $i of ${expected.split('\n')}',
    );
  }
}

class _StubHost extends BrefHost {
  @override
  Future<LinkLabel?> describe(Uri link) async => LinkLabel('label:$link');
}

void main() {
  testWidgets('forget evicts views outside the keep window and stays synced across splices', (tester) async {
    final theme = await _theme(tester);
    final lines = List.generate(600, (i) => i.isOdd ? '' : 'Ligne $i avec du **texte**');
    final note = NoteText('${lines.join('\n')}\n');
    final syntax = NoteSyntax(note);
    final layout = NoteLayout(note, syntax, theme: theme, scaler: TextScaler.noScaling, preview: true)..width = 600;
    addTearDown(layout.dispose);

    const probed = [0, 50, 99, 100, 300, 500, 501, 599];
    final before = {for (final i in probed) i: layout.view(i)};

    layout.forget(300, 300);

    for (final i in const [100, 300, 500]) {
      expect(layout.view(i), same(before[i]), reason: 'line $i should stay built');
    }
    for (final i in const [0, 50, 99, 501, 599]) {
      expect(() => _paintText(before[i]! as TextView), throwsStateError, reason: 'evicted line $i should be disposed');
      expect(layout.view(i), isNot(same(before[i])), reason: 'line $i should be rebuilt after forget');
    }

    // Splice before built views (+3 lines) and verify _built shifts accurately.
    final vBefore = layout.view(10);
    final vAfter = layout.view(400);
    final insertAt = note.lineStart(20);
    _applyEdit(
      note,
      syntax,
      layout,
      Delta()
        ..retain(insertAt)
        ..insert('ajout1\najout2\najout3\n'),
    );

    expect(layout.view(10), same(vBefore));
    expect(layout.view(403), same(vAfter));

    // Forget everything outside [203, 603]: line 10 must be evicted, line 403 kept.
    layout.forget(403, 403);
    expect(() => _paintText(vBefore as TextView), throwsStateError);
    expect(layout.view(403), same(vAfter));

    // Now forget outside [0, 200]: shifted line 403 must be evicted.
    layout.forget(0, 0);
    expect(() => _paintText(vAfter as TextView), throwsStateError);
    expect(layout.view(403), isNot(same(vAfter)));
  });

  testWidgets('answered invalidates only built views that asked for dest, even after splice', (tester) async {
    final theme = await _theme(tester);
    final note = NoteText('plain\n\n[@Alice](user:1)\n\nplain2\n\n[@Bob](user:2)\n');
    final syntax = NoteSyntax(note);
    final layout = NoteLayout(note, syntax, theme: theme, scaler: TextScaler.noScaling, preview: true)..width = 600;
    final cache = HostCache(_StubHost(), onChanged: (_) {}, onFrame: () {});
    layout.cache = cache;
    addTearDown(() {
      layout.dispose();
      cache.dispose();
    });

    final v0 = layout.view(0);
    final v2 = layout.view(2);
    final v4 = layout.view(4);
    final v6 = layout.view(6);

    layout.answered('user:1');
    expect(layout.view(0), same(v0));
    expect(layout.view(4), same(v4));
    expect(layout.view(6), same(v6));
    expect(() => _paintText(v2 as TextView), throwsStateError);
    expect(layout.view(2), isNot(same(v2)));

    // Shift line 6 (user:2) down by 2 lines and ensure answered('user:2') finds it.
    _applyEdit(note, syntax, layout, Delta()..insert('a\n\n'));
    expect(layout.view(8), same(v6));
    layout.answered('user:2');
    expect(() => _paintText(v6 as TextView), throwsStateError);
    expect(layout.view(8), isNot(same(v6)));
  });

  testWidgets('table grids persist on edits outside tables, shift on edits before, and invalidate when touched', (
    tester,
  ) async {
    final theme = await _theme(tester);
    final lines = <String>[
      'intro 0',
      'intro 1',
      '',
      '| A | B |',
      '| --- | --- |',
      '| 1 | 2 |',
      '',
      'milieu',
      '',
      '| C | D |',
      '| --- | --- |',
      '| 3 | 4 |',
      '',
      'fin',
    ];
    final note = NoteText('${lines.join('\n')}\n');
    final syntax = NoteSyntax(note);
    final layout = NoteLayout(note, syntax, theme: theme, scaler: TextScaler.noScaling, preview: true)..width = 600;
    addTearDown(layout.dispose);

    TableGrid gridAt(int line) => (layout.view(line) as GridRowView).grid;

    final grid1 = gridAt(3);
    final grid2 = gridAt(9);

    // Edit strictly after both tables: grids persist even after views are forgotten.
    _applyEdit(
      note,
      syntax,
      layout,
      Delta()
        ..retain(note.lineEnd(13))
        ..insert(' suite'),
    );
    layout.forget(1000, 1000);
    expect(gridAt(3), same(grid1));
    expect(gridAt(9), same(grid2));

    // Edit strictly before both tables (+2 lines): keys shift from 3->5 and 9->11, grids persist.
    _applyEdit(note, syntax, layout, Delta()..insert('avant1\navant2\n'));
    layout.forget(1000, 1000);
    expect(gridAt(5), same(grid1));
    expect(gridAt(11), same(grid2));

    // Edit between table 1 and table 2 (-1 line): table 1 stays at 5, table 2 shifts 11->10.
    final midStart = note.lineStart(9);
    _applyEdit(
      note,
      syntax,
      layout,
      Delta()
        ..retain(midStart)
        ..delete(note.line(9).length + 1),
    );
    layout.forget(1000, 1000);
    expect(gridAt(5), same(grid1));
    expect(gridAt(10), same(grid2));

    // Edit inside table 1 (make a cell much wider): grid1 invalidates, grid2 persists.
    _applyEdit(
      note,
      syntax,
      layout,
      Delta()
        ..retain(note.lineStart(7) + 2)
        ..insert('cellule_beaucoup_plus_large'),
    );
    layout.forget(1000, 1000);
    final grid1Updated = gridAt(5);
    expect(grid1Updated, isNot(same(grid1)));
    expect(grid1Updated.widths[0], greaterThan(grid1.widths[0]));
    expect(gridAt(10), same(grid2));

    // Extend table 1 by replacing the blank line right below it (line 8) with a new wider row.
    _applyEdit(
      note,
      syntax,
      layout,
      Delta()
        ..retain(note.lineStart(8))
        ..insert('| x | colonne_deux_tres_tres_longue |'),
    );
    layout.forget(1000, 1000);
    final grid1Extended = gridAt(5);
    expect(grid1Extended, isNot(same(grid1Updated)));
    expect(grid1Extended.widths[1], greaterThan(grid1Updated.widths[1]));
    expect(gridAt(10), same(grid2));
  });

  testWidgets('chart cache uses bounded LRU eviction, disposes evicted charts, and drops their views', (tester) async {
    final theme = await _theme(tester);
    // 100 distinct charts (0..99), a duplicate of chart 0 at slot 100, and a new chart 100 at slot 101.
    final blocks = <String>[for (var i = 0; i < 100; i++) _chartBlock(i), _chartBlock(0), _chartBlock(100)];
    final note = NoteText('${blocks.join('\n\n')}\n');
    final syntax = NoteSyntax(note);
    final layout = NoteLayout(note, syntax, theme: theme, scaler: TextScaler.noScaling, preview: true)..width = 600;
    addTearDown(layout.dispose);

    // Each block is 7 lines + 1 blank line = stride 8.
    int blockLine(int slot) => slot * 8;

    final v0 = layout.view(blockLine(0)) as FigureView;
    final v1 = layout.view(blockLine(1)) as FigureView;
    for (var i = 2; i < 100; i++) {
      expect(layout.view(blockLine(i)), isA<FigureView>());
    }

    // Touch chart 0 via its duplicate at slot 100 so chart 0 becomes MRU and chart 1 becomes LRU.
    final v0Dup = layout.view(blockLine(100)) as FigureView;

    // Adding chart 100 (101st distinct chart) must evict chart 1 (LRU), keeping chart 0 alive.
    expect(layout.view(blockLine(101)), isA<FigureView>());

    expect(layout.view(blockLine(0)), same(v0));
    expect(layout.view(blockLine(100)), same(v0Dup));
    expect(() => _paintFigure(v0.figure!), returnsNormally);

    expect(() => _paintFigure(v1.figure!), throwsStateError);
    final v1Rebuilt = layout.view(blockLine(1)) as FigureView;
    expect(v1Rebuilt, isNot(same(v1)));
    expect(() => _paintFigure(v1Rebuilt.figure!), returnsNormally);

    // Also verify TextView.below invalidation when a revealed chart is evicted.
    final slot2Start = blockLine(2);
    final slot2End = slot2Start + 6;
    layout.reveal(slot2Start, slot2End);
    final revealedEnd = layout.view(slot2End) as TextView;
    expect(revealedEnd.below, isNotNull);
    // Add 100 more distinct charts by appending them, evicting slot 2's chart.
    final extra = [for (var i = 200; i < 301; i++) _chartBlock(i)].join('\n\n');
    final appendAt = note.length;
    _applyEdit(
      note,
      syntax,
      layout,
      Delta()
        ..retain(appendAt)
        ..insert('\n\n$extra'),
    );
    final firstExtraSlot = 102;
    for (var i = 0; i < 101; i++) {
      layout.view(blockLine(firstExtraSlot + i));
    }
    expect(() => _paintFigure(revealedEnd.below!.figure!), throwsStateError);
    expect(layout.view(slot2End), isNot(same(revealedEnd)));
  });

  test(
    'NoteSyntax.splice matches full re-parse across headings, fences, tables, callouts, quotes, lists, front matter and refs',
    () {
      const initial = r'''---
title: initial
---

# Titre 1

Un paragraphe avec [lien][r].

> [!warning] Attention
> ligne de callout

> citation simple

- item 1
- [ ] tache

| col1 | col2 |
| --- | ---: |
| a | b |

```dart
final x = 1;
```

$$
a + b
$$

```chart
type: bar
| X | V |
| --- | --- |
| A | 1 |
```

[r]: https://example.com''';

      var expected = initial;
      final text = NoteText('$expected\n');
      final syntax = NoteSyntax(text);

      void edit(int start, int end, String insert) {
        final delta = Delta()
          ..retain(start)
          ..delete(end - start)
          ..insert(insert);
        final splice = text.apply(delta);
        expected = expected.substring(0, start) + insert + expected.substring(end);
        if (splice != null) syntax.splice(splice);
        _expectSyntaxParity(text, syntax, expected);
      }

      // 1. Edit heading level and add setext underline.
      final hPos = expected.indexOf('# Titre 1');
      edit(hPos, hPos + 1, '###');
      final pPos = expected.indexOf('Un paragraphe');
      edit(pPos + 'Un paragraphe avec [lien][r].'.length, pPos + 'Un paragraphe avec [lien][r].'.length, '\n===');
      // Remove setext underline.
      final eqPos = expected.indexOf('\n===');
      edit(eqPos, eqPos + 4, '');

      // 2. Open an unclosed code fence above the table, then close it.
      final tablePos = expected.indexOf('| col1');
      edit(tablePos, tablePos, '```python\ndef f():\n');
      final afterTable = expected.indexOf('\n\n```dart');
      edit(afterTable, afterTable, '\n```');
      // Remove the temporary fence opening and closing.
      final pyPos = expected.indexOf('```python\ndef f():\n');
      edit(pyPos, pyPos + '```python\ndef f():\n'.length, '');
      final closePos = expected.indexOf('\n```\n\n```dart');
      edit(closePos, closePos + 4, '');

      // 3. Edit table cells, add a row, break delimiter row, restore delimiter row.
      final rowPos = expected.indexOf('| a | b |');
      edit(rowPos + '| a | b |'.length, rowPos + '| a | b |'.length, '\n| c | d |');
      final delimPos = expected.indexOf('| --- | ---: |');
      edit(delimPos, delimPos + 5, 'texte');
      edit(delimPos, delimPos + 5, '| ---');

      // 4. Toggle callout header to regular quote and back.
      final calloutPos = expected.indexOf('[!warning]');
      edit(calloutPos, calloutPos + '[!warning]'.length, 'plain');
      edit(calloutPos, calloutPos + 'plain'.length, '[!tip]');

      // 5. Edit blockquote and list items.
      final quotePos = expected.indexOf('> citation simple');
      edit(quotePos, quotePos, '> > imbriquee\n');
      final taskPos = expected.indexOf('- [ ] tache');
      edit(taskPos + 3, taskPos + 4, 'x');
      edit(taskPos, taskPos, '  - sous-item\n');

      // 6. Edit reference definition (triggers full inline invalidation) and restore.
      final defPos = expected.indexOf('[r]: https://example.com');
      edit(defPos, expected.length, '');
      edit(expected.length, expected.length, '[r]: https://other.example');

      // 7. Break front matter by removing closing '---', then re-close it with '...'.
      final fmClose = expected.indexOf('\n---\n');
      edit(fmClose + 1, fmClose + 4, 'key: val');
      edit(fmClose + 1, fmClose + 1 + 'key: val'.length, '...');

      // 8. Randomized edits mixing all constructs.
      final random = Random(42);
      const snippets = [
        '## H2\n',
        '```\n',
        '```go\n',
        '| x | y |\n|---|---|\n',
        '> [!note] T\n> body\n',
        '> q\n',
        '- [ ] item\n',
        '1. num\n',
        '---\n',
        '[r]: /new\n',
        'mot ',
        '\n',
      ];
      for (var step = 0; step < 80; step++) {
        final start = random.nextInt(expected.length + 1);
        final maxDel = min(20, expected.length - start);
        final end = start + random.nextInt(maxDel + 1);
        final insert = random.nextBool() ? snippets[random.nextInt(snippets.length)] : '';
        if (start == end && insert.isEmpty) continue;
        edit(start, end, insert);
      }
    },
  );
}
