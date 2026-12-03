import 'dart:io';

import 'package:bref/src/layout.dart';
import 'package:bref/src/line_view.dart';
import 'package:bref/src/note_syntax.dart';
import 'package:bref/src/note_text.dart';
import 'package:bref/src/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';
import 'package:trame/trame.dart';

/// What opening a note of 1 MB costs, and a keystroke or scroll frame in it:
/// a measure, not a test, run when $BREF_BENCH is set.
void main() {
  testWidgets('opens a note of 1 MB, then types and scrolls in it', skip: Platform.environment['BREF_BENCH'] == null, (
    tester,
  ) async {
    const line = 'Un paragraphe de notes avec du **gras**, un [lien](https://x.fr) et du `code`.';
    final text = List.generate((1 << 20) ~/ (line.length + 1), (i) => i % 20 == 0 ? '## Titre $i' : line).join('\n');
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

    var watch = Stopwatch()..start();
    final note = NoteText('$text\n');
    final syntax = NoteSyntax(note);
    final layout = NoteLayout(note, syntax, theme: theme, scaler: TextScaler.noScaling, preview: true)..width = 700;
    for (var i = 0; i < 40; i++) {
      layout.view(i);
    }
    final open = watch.elapsedMicroseconds;

    final hub = FakeHub(text);
    final session = DocSession(hub.connect)..start();
    await tester.runAsync(hub.settle);
    final middle = note.lineStart(note.lineCount ~/ 2) + 10;
    const keys = 200;
    var inSession = 0, inEditor = 0;
    for (var k = 0; k < keys; k++) {
      final delta = Delta()
        ..retain(middle + k)
        ..insert('a');
      watch = Stopwatch()..start();
      session.edit(Edit([Change.text('body', delta)]));
      inSession += watch.elapsedMicroseconds;
      watch = Stopwatch()..start();
      final splice = note.apply(delta)!;
      layout
        ..splice(splice, syntax.splice(splice))
        ..view(splice.index);
      inEditor += watch.elapsedMicroseconds;
    }

    const frames = 200;
    var inForget = 0;
    for (var f = 0; f < frames; f++) {
      final first = (f * 30) % (note.lineCount - 40);
      final last = first + 39;
      for (var i = first; i <= last; i++) {
        layout.view(i);
      }
      watch = Stopwatch()..start();
      layout.forget(first, last);
      inForget += watch.elapsedMicroseconds;
    }

    // ignore: avoid_print
    print(
      '${note.lineCount} lines: opened in ${open ~/ 1000} ms; a keystroke costs the session '
      '${inSession ~/ keys} µs and the editor ${inEditor ~/ keys} µs; '
      'forget() costs ${inForget ~/ frames} µs/frame',
    );
    layout.dispose();
    session.dispose();
  });

  testWidgets('types outside a table without rebuilding its grid', skip: Platform.environment['BREF_BENCH'] == null, (
    tester,
  ) async {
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

    final rows = [
      'Paragraphe avant le tableau.',
      '',
      '| Colonne A | Colonne B | Colonne C | Colonne D |',
      '| --- | --- | --- | --- |',
      for (var r = 0; r < 120; r++) '| valeur $r | **gras $r** | `code $r` | [lien](https://x.fr/$r) |',
      '',
      'Paragraphe apres le tableau.',
    ];
    final note = NoteText('${rows.join('\n')}\n');
    final syntax = NoteSyntax(note);
    final layout = NoteLayout(note, syntax, theme: theme, scaler: TextScaler.noScaling, preview: true)..width = 700;
    final gridBefore = (layout.view(2) as GridRowView).grid;

    final editAt = note.lineEnd(rows.length - 1);
    const keys = 200;
    final watch = Stopwatch()..start();
    for (var k = 0; k < keys; k++) {
      final delta = Delta()
        ..retain(editAt + k)
        ..insert('a');
      final splice = note.apply(delta)!;
      layout
        ..splice(splice, syntax.splice(splice))
        ..view(splice.index);
    }
    final elapsed = watch.elapsedMicroseconds;
    expect((layout.view(2) as GridRowView).grid, same(gridBefore));
    // ignore: avoid_print
    print('typing outside 120-row table: ${elapsed ~/ keys} µs/keystroke (grid preserved)');
    layout.dispose();
  });
}
