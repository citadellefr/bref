import 'package:bref/bref.dart';
import 'package:bref/src/blocks.dart';
import 'package:bref/src/diagram/spec.dart';
import 'package:bref/src/layout.dart';
import 'package:bref/src/line_view.dart';
import 'package:bref/src/note_syntax.dart';
import 'package:bref/src/note_text.dart';
import 'package:bref/src/render.dart';
import 'package:bref/src/syntax.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _flow = 'flowchart TD\n  A[Start] --> B{Ok?}\n  B -->|yes| C[Done]';

/// A canvas that only remembers what was asked of it.
class _Calls implements Canvas {
  final names = <String>[];

  bool get drew => names.any((n) => n.startsWith('draw'));

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final name = invocation.memberName.toString();
    names.add(name.substring(8, name.length - 2));
    return null;
  }
}

Future<NoteLayout> _layout(WidgetTester tester, String source, {double width = 600}) async {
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
  final note = NoteText(source);
  final layout = NoteLayout(note, NoteSyntax(note), theme: theme, scaler: TextScaler.noScaling, preview: true)
    ..width = width;
  addTearDown(layout.dispose);
  return layout;
}

bool _drawn(LineView v) {
  final calls = _Calls();
  v.paint(calls, Offset.zero);
  return calls.drew;
}

void main() {
  test('a block of code that says mermaid or diagram is a diagram, and no other', () {
    FigureKind? kind(String info) => NoteSyntax(NoteText('```$info\n$_flow\n```\n')).line(0).figure?.kind;
    for (final info in ['mermaid', 'diagram', 'MERMAID', 'Diagram', ' mermaid title']) {
      expect(kind(info), FigureKind.diagram, reason: info);
    }
    expect(kind('chart'), FigureKind.chart);
    for (final info in ['', 'dart', 'mermaidjs', 'diagrams', 'graph']) {
      expect(kind(info), isNull, reason: info);
    }
  });

  testWidgets('a block of diagram shows its diagram, its source over it while the caret is in it', (tester) async {
    final session = localNote('début\n\n```mermaid\n$_flow\n```\n\n```diagram\nrien\n```');
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BrefEditor(session: session, autofocus: true)),
      ),
    );
    await tester.pump();
    final layout = tester.widget<NoteViewport>(find.byType(NoteViewport)).layout;
    final shown = layout.view(2);
    expect(shown, isA<FigureView>());
    expect(_drawn(shown), isTrue);
    expect(layout.lineHeight(4), 0);
    expect(layout.view(8), isA<TextView>());
    expect(layout.view(9), isA<TextView>());

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(layout.view(2), isA<TextView>());
    expect((layout.view(6) as TextView).below, isNotNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a diagram wider than the note is narrowed to it', (tester) async {
    final chain = List.generate(12, (i) => 'N$i[Une étape assez longue $i]').join(' --> ');
    final source = '```mermaid\nflowchart LR\n  $chain\n```\n';
    final wide = (await _layout(tester, source, width: 100000)).view(0) as FigureView;
    final full = wide.figure!.size;
    expect(full.width, greaterThan(300));

    final narrow = (await _layout(tester, source, width: 300)).view(0) as FigureView;
    final size = narrow.figure!.size;
    expect(size.width, lessThanOrEqualTo(300));
    expect(size.width, closeTo(300, 0.01));
    expect(size.height / size.width, closeTo(full.height / full.width, 1e-6));
    expect(narrow.boxes(0, 1).single.width, lessThanOrEqualTo(300));
    expect(_drawn(narrow), isTrue);
  });

  testWidgets('diagrams are kept by source, the least used let go and disposed', (tester) async {
    String block(int i) => '```mermaid\nflowchart TD\n  A$i --> B$i\n```\n';
    final layout = await _layout(tester, List.generate(101, block).join('\n'));
    final first = layout.view(0) as FigureView;
    expect(_drawn(first), isTrue);
    expect(layout.view(0), same(first));

    for (var i = 1; i < 100; i++) {
      layout.view(5 * i);
    }
    expect(_drawn(first), isTrue);
    layout.view(500);
    expect(_drawn(first), isFalse);
    final again = layout.view(0) as FigureView;
    expect(again, isNot(same(first)));
    expect(_drawn(again), isTrue);

    layout.width = 500;
    expect(_drawn(again), isTrue);
    expect(_drawn(layout.view(0)), isTrue);
  });

  testWidgets('a width change keeps the diagrams already laid out', (tester) async {
    final layout = await _layout(tester, '```mermaid\nflowchart TD\n  A --> B\n```\n');
    final before = layout.view(0) as FigureView;
    layout.width = 300;
    expect(_drawn(before), isTrue);
    expect(_drawn(layout.view(0)), isTrue);
  });

  test('the menu proposes a flowchart and a sequence diagram, drawn as figures', () {
    const s = BrefStrings();
    final all = blocks(s);
    for (final name in [s.flowchart, s.sequenceDiagram]) {
      final b = all.singleWhere((b) => b.name == name);
      expect(b.figure, isTrue);
      final text = '${b.before}${b.selected}${b.after}\n';
      expect(NoteSyntax(NoteText(text)).line(0).figure?.kind, FigureKind.diagram, reason: name);
      final lines = text.trim().split('\n');
      expect(DiagramSpec.parse(lines.sublist(1, lines.length - 1).join('\n')), isNotNull, reason: name);
    }
    expect(blocksNamed(all, 'seq').map((b) => b.name), [s.sequenceDiagram]);
  });
}
