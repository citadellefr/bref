import 'dart:ui' as ui;

import 'package:bref/bref.dart';
import 'package:bref/src/diagram/figure.dart';
import 'package:bref/src/diagram/spec.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DiagramSpec.parse — flowchart', () {
    test('parses flowchart and graph headers with all directions and default TD', () {
      for (final (header, expected) in [
        ('flowchart', FlowDirection.td),
        ('graph', FlowDirection.td),
        ('flowchart TD', FlowDirection.td),
        ('flowchart TB', FlowDirection.tb),
        ('flowchart LR', FlowDirection.lr),
        ('flowchart BT', FlowDirection.bt),
        ('flowchart RL', FlowDirection.rl),
        ('graph TD', FlowDirection.td),
        ('graph TB', FlowDirection.tb),
        ('graph LR', FlowDirection.lr),
        ('graph BT', FlowDirection.bt),
        ('graph RL', FlowDirection.rl),
      ]) {
        final spec = DiagramSpec.parse('$header\n  A --> B') as FlowchartSpec?;
        expect(spec, isNotNull, reason: header);
        expect(spec!.direction, expected, reason: header);
        expect(spec.nodes.length, 2);
        expect(spec.edges.length, 1);
      }

      expect(DiagramSpec.parse('flowchart XX\n A --> B'), isNull);
      expect(DiagramSpec.parse('graph UP\n A --> B'), isNull);
      expect(DiagramSpec.parse('flowchart TD extra\n A --> B'), isNull);
    });

    test('parses all node shapes, quotes, bare IDs and shape upgrades', () {
      const src = '''
%% leading comment
flowchart TD
  bare
  rect[Rectangle]
  rnd(Rounded)
  stad([Stadium])
  dec{Decision?}
  circ((Circle))
  db[(Database)]
  q["Quoted [with] ; chars and \\"esc\\""]
  bare --> rect
  bare{Upgraded} --> db
''';
      final spec = DiagramSpec.parse(src) as FlowchartSpec?;
      expect(spec, isNotNull);
      final byId = {for (final n in spec!.nodes) n.id: n};

      expect(byId['bare']!.shape, FlowNodeShape.diamond);
      expect(byId['bare']!.label, 'Upgraded');
      expect(byId['rect']!.shape, FlowNodeShape.rectangle);
      expect(byId['rect']!.label, 'Rectangle');
      expect(byId['rnd']!.shape, FlowNodeShape.rounded);
      expect(byId['stad']!.shape, FlowNodeShape.stadium);
      expect(byId['dec']!.shape, FlowNodeShape.diamond);
      expect(byId['circ']!.shape, FlowNodeShape.circle);
      expect(byId['db']!.shape, FlowNodeShape.cylinder);
      expect(byId['q']!.label, 'Quoted [with] ; chars and "esc"');
    });

    test('parses all edge operators, pipe labels, inline labels and chains', () {
      const src = '''
flowchart LR
  A --> B --- C -.-> D -.- E ==> F === G
  A -->|pipe1| B
  B ---|pipe2| C
  C -.->|pipe3| D
  D -.-|pipe4| E
  E ==>|pipe5| F
  F ===|pipe6| G
  A -- inline solid --> B
  B -- inline plain --- C
  C -. inline dotted .-> D
  D -. inline dot plain .- E
  E == inline thick ==> F
  F == inline thick plain === G
''';
      final spec = DiagramSpec.parse(src) as FlowchartSpec?;
      expect(spec, isNotNull);
      expect(spec!.nodes.length, 7);
      expect(spec.edges.length, 18);

      final chain = spec.edges.sublist(0, 6);
      expect(chain[0].style, FlowEdgeStyle.solid);
      expect(chain[0].hasArrow, isTrue);
      expect(chain[1].style, FlowEdgeStyle.solid);
      expect(chain[1].hasArrow, isFalse);
      expect(chain[2].style, FlowEdgeStyle.dotted);
      expect(chain[2].hasArrow, isTrue);
      expect(chain[3].style, FlowEdgeStyle.dotted);
      expect(chain[3].hasArrow, isFalse);
      expect(chain[4].style, FlowEdgeStyle.thick);
      expect(chain[4].hasArrow, isTrue);
      expect(chain[5].style, FlowEdgeStyle.thick);
      expect(chain[5].hasArrow, isFalse);

      expect(spec.edges[6].label, 'pipe1');
      expect(spec.edges[11].label, 'pipe6');
      expect(spec.edges[12].label, 'inline solid');
      expect(spec.edges[12].hasArrow, isTrue);
      expect(spec.edges[13].label, 'inline plain');
      expect(spec.edges[13].hasArrow, isFalse);
      expect(spec.edges[14].label, 'inline dotted');
      expect(spec.edges[14].style, FlowEdgeStyle.dotted);
      expect(spec.edges[15].label, 'inline dot plain');
      expect(spec.edges[15].hasArrow, isFalse);
      expect(spec.edges[16].label, 'inline thick');
      expect(spec.edges[16].style, FlowEdgeStyle.thick);
      expect(spec.edges[17].label, 'inline thick plain');
      expect(spec.edges[17].hasArrow, isFalse);
    });

    test('parses semicolons, comments, CRLF, hyphenated IDs, cycles and subgraphs', () {
      const src = 'flowchart TD; web-app[Web] --> api-gw[API]\r\n'
          '%% comment line\r\n'
          'subgraph sg1 [Backend Layer]\r\n'
          '  api-gw --> svc[Service] %% trailing comment\r\n'
          '  subgraph "Data Tier"\r\n'
          '    svc --> db[(Postgres)]\r\n'
          '  end\r\n'
          'end\r\n'
          'subgraph PlainTitle\r\n'
          '  db --> web-app\r\n'
          'end\r\n';
      final spec = DiagramSpec.parse(src) as FlowchartSpec?;
      expect(spec, isNotNull);
      expect(spec!.nodes.length, 4);
      expect(spec.edges.length, 4);
      expect(spec.subgraphs.length, 3);
      expect(spec.subgraphs[0].id, 'sg1');
      expect(spec.subgraphs[0].title, 'Backend Layer');
      expect(spec.subgraphs[1].title, 'Data Tier');
      expect(spec.subgraphs[1].parentId, 'sg1');
      expect(spec.subgraphs[2].title, 'PlainTitle');
    });
  });

  group('DiagramSpec.parse — sequenceDiagram', () {
    test('parses participants, actors, implicit participants and all 8 arrows', () {
      const src = '''
%% sequence header comment
sequenceDiagram
  actor U as End User
  participant A as API Gateway
  U->>+A: POST /login
  A-->>B: Verify token
  B->C: Sync line
  C-->B: Dotted line
  B-xA: Timeout
  A--xU: Abort
  U-)A: Async fire
  A--)U: Async ack
  A->>A: Refresh cache
  A-->>-U: 200 OK
''';
      final spec = DiagramSpec.parse(src) as SequenceSpec?;
      expect(spec, isNotNull);
      expect(spec!.participants.length, 4);
      expect(spec.participants[0].id, 'U');
      expect(spec.participants[0].label, 'End User');
      expect(spec.participants[0].isActor, isTrue);
      expect(spec.participants[1].id, 'A');
      expect(spec.participants[1].label, 'API Gateway');
      expect(spec.participants[1].isActor, isFalse);
      expect(spec.participants[2].id, 'B');
      expect(spec.participants[3].id, 'C');

      final msgs = spec.items.cast<SequenceMessage>();
      expect(msgs.length, 10);
      expect(msgs[0].activateTarget, isTrue);
      expect(msgs[0].dotted, isFalse);
      expect(msgs[0].head, SequenceArrowHead.filled);
      expect(msgs[1].dotted, isTrue);
      expect(msgs[1].head, SequenceArrowHead.filled);
      expect(msgs[2].dotted, isFalse);
      expect(msgs[2].head, SequenceArrowHead.line);
      expect(msgs[3].dotted, isTrue);
      expect(msgs[3].head, SequenceArrowHead.line);
      expect(msgs[4].dotted, isFalse);
      expect(msgs[4].head, SequenceArrowHead.cross);
      expect(msgs[5].dotted, isTrue);
      expect(msgs[5].head, SequenceArrowHead.cross);
      expect(msgs[6].dotted, isFalse);
      expect(msgs[6].head, SequenceArrowHead.open);
      expect(msgs[7].dotted, isTrue);
      expect(msgs[7].head, SequenceArrowHead.open);
      expect(msgs[8].from, 'A');
      expect(msgs[8].to, 'A');
      expect(msgs[9].deactivateSource, isTrue);
    });

    test('parses notes, explicit activations and nested alt/else/opt/loop blocks', () {
      const src = '''
sequenceDiagram
  participant A
  participant B
  Note left of A: Client starts
  Note right of B: Server ready
  Note over A: Single over
  Note over A, B: Spanning note
  activate A
  alt is cached
    A->>B: Hit
  else is stale
    opt refresh enabled
      loop every retry
        A->>B: Reload
      end
    end
  else error
    B--xA: Fail
  end
  deactivate A
''';
      final spec = DiagramSpec.parse(src) as SequenceSpec?;
      expect(spec, isNotNull);
      expect(spec!.participants.length, 2);
      expect(spec.items.length, 7);

      final n0 = spec.items[0] as SequenceNote;
      expect(n0.position, SequenceNotePosition.leftOf);
      final n1 = spec.items[1] as SequenceNote;
      expect(n1.position, SequenceNotePosition.rightOf);
      final n2 = spec.items[2] as SequenceNote;
      expect(n2.position, SequenceNotePosition.over);
      expect(n2.participants, ['A']);
      final n3 = spec.items[3] as SequenceNote;
      expect(n3.position, SequenceNotePosition.over);
      expect(n3.participants, ['A', 'B']);

      expect((spec.items[4] as SequenceActivation).activate, isTrue);
      final alt = spec.items[5] as SequenceBlock;
      expect(alt.kind, SequenceBlockKind.alt);
      expect(alt.branches.length, 3);
      expect(alt.branches[0].label, 'is cached');
      expect(alt.branches[1].label, 'is stale');
      final opt = alt.branches[1].items.single as SequenceBlock;
      expect(opt.kind, SequenceBlockKind.opt);
      final loop = opt.branches.single.items.single as SequenceBlock;
      expect(loop.kind, SequenceBlockKind.loop);
      expect((spec.items[6] as SequenceActivation).activate, isFalse);
    });
  });

  group('DiagramSpec.parse — invalid input and anti-DoS bounds', () {
    test('returns null on empty, unknown, or malformed diagrams without throwing', () {
      const invalidCases = [
        '',
        '   \n\t\n  ',
        '%% only a comment\n%% another',
        'pie title Pets\n "Dogs" : 50',
        'gantt\n title A',
        'flowchart TD',
        'flowchart TD\n  %% no nodes',
        'flowchart TD\n  A -->',
        'flowchart TD\n  --> B',
        'flowchart TD\n  A B',
        'flowchart TD\n  A[unclosed',
        'flowchart TD\n  A([mismatched)',
        'flowchart TD\n  A((mismatched)',
        'flowchart TD\n  A["unclosed quote]',
        'flowchart TD\n  A -->|unclosed pipe B',
        'flowchart TD\n  A -- missing end B',
        'flowchart TD\n  subgraph S1\n    A --> B',
        'flowchart TD\n  A --> B\n  end',
        'flowchart TD\n  subgraph\n  A\n  end',
        'sequenceDiagram',
        'sequenceDiagram\n  %% no participants',
        'sequenceDiagram\n  A->>B',
        'sequenceDiagram\n  A==B: nope',
        'sequenceDiagram\n  alt x\n    A->>B: hi',
        'sequenceDiagram\n  A->>B: hi\n  end',
        'sequenceDiagram\n  else stray\n  A->>B: hi',
        'sequenceDiagram\n  opt x\n    A->>B: hi\n  else bad\n    B->>A: no\n  end',
        'sequenceDiagram\n  loop x\n    A->>B: hi\n  else bad\n  end',
        'sequenceDiagram\n  Note over A,B,C: too many',
        'sequenceDiagram\n  Note left of A,B: comma not allowed',
        'sequenceDiagram\n  Note over A no colon',
        'sequenceDiagram\n  unknown line here',
      ];
      for (final src in invalidCases) {
        expect(DiagramSpec.parse(src), isNull, reason: 'Expected null for: $src');
      }
    });

    test('enforces strict anti-DoS limits', () {
      // Source length bound.
      final huge = 'flowchart TD\n${'A --> B\n' * 3000}';
      expect(huge.length, greaterThan(DiagramSpec.maxSourceLength));
      expect(DiagramSpec.parse(huge), isNull);

      // Line count bound.
      final tooManyLines = StringBuffer('flowchart TD\n');
      for (var i = 0; i < DiagramSpec.maxLines + 2; i++) {
        tooManyLines.writeln('%% line $i');
      }
      tooManyLines.writeln('A --> B');
      expect(DiagramSpec.parse(tooManyLines.toString()), isNull);

      // Flowchart node bound: 80 allowed, 81 rejected.
      String buildNodes(int count) {
        final buf = StringBuffer('flowchart TD\n');
        for (var i = 0; i < count; i++) {
          buf.writeln('n$i');
        }
        return buf.toString();
      }

      expect(DiagramSpec.parse(buildNodes(DiagramSpec.maxFlowNodes)), isNotNull);
      expect(DiagramSpec.parse(buildNodes(DiagramSpec.maxFlowNodes + 1)), isNull);

      // Flowchart edge bound: 160 allowed, 161 rejected.
      String buildEdges(int count) {
        final buf = StringBuffer('flowchart TD\n');
        for (var i = 0; i < count; i++) {
          buf.writeln('n0 --> n1');
        }
        return buf.toString();
      }

      expect(DiagramSpec.parse(buildEdges(DiagramSpec.maxFlowEdges)), isNotNull);
      expect(DiagramSpec.parse(buildEdges(DiagramSpec.maxFlowEdges + 1)), isNull);

      // Flowchart subgraph bound: 16 allowed, 17 rejected.
      String buildSubgraphs(int count) {
        final buf = StringBuffer('flowchart TD\n');
        for (var i = 0; i < count; i++) {
          buf.write('subgraph s$i; n0; end; ');
        }
        return buf.toString();
      }

      expect(DiagramSpec.parse(buildSubgraphs(DiagramSpec.maxSubgraphs)), isNotNull);
      expect(DiagramSpec.parse(buildSubgraphs(DiagramSpec.maxSubgraphs + 1)), isNull);

      // Label length bound.
      final longLabel = 'x' * (DiagramSpec.maxLabelLength + 1);
      expect(DiagramSpec.parse('flowchart TD\n  A[$longLabel]'), isNull);
      expect(DiagramSpec.parse('sequenceDiagram\n  A->>B: $longLabel'), isNull);

      // Sequence participant bound: 30 allowed, 31 rejected.
      String buildParticipants(int count) {
        final buf = StringBuffer('sequenceDiagram\n');
        for (var i = 0; i < count; i++) {
          buf.writeln('participant P$i');
        }
        return buf.toString();
      }

      expect(DiagramSpec.parse(buildParticipants(DiagramSpec.maxParticipants)), isNotNull);
      expect(DiagramSpec.parse(buildParticipants(DiagramSpec.maxParticipants + 1)), isNull);

      // Sequence item bound: 120 allowed, 121 rejected.
      String buildSeqItems(int count) {
        final buf = StringBuffer('sequenceDiagram\n');
        for (var i = 0; i < count; i++) {
          buf.writeln('A->>B: m$i');
        }
        return buf.toString();
      }

      expect(DiagramSpec.parse(buildSeqItems(DiagramSpec.maxSequenceItems)), isNotNull);
      expect(DiagramSpec.parse(buildSeqItems(DiagramSpec.maxSequenceItems + 1)), isNull);

      // Block nesting depth bound.
      final deepSeq = StringBuffer('sequenceDiagram\n');
      for (var i = 0; i < DiagramSpec.maxBlockDepth + 1; i++) {
        deepSeq.writeln('opt d$i');
      }
      deepSeq.writeln('A->>B: deep');
      for (var i = 0; i < DiagramSpec.maxBlockDepth + 1; i++) {
        deepSeq.writeln('end');
      }
      expect(DiagramSpec.parse(deepSeq.toString()), isNull);

      // Adversarial repetitive input returns null swiftly without backtracking.
      expect(DiagramSpec.parse('flowchart TD\nA${'(' * 4000}'), isNull);
      expect(DiagramSpec.parse('flowchart TD\nA ${'-- ' * 2000}'), isNull);
    });
  });

  group('DiagramFigure — layout, Canvas rendering, themes, TextScaler and dispose', () {
    Future<({BrefTheme light, BrefTheme dark})> buildThemes(WidgetTester tester) async {
      late BrefTheme light;
      late BrefTheme dark;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: Builder(
            builder: (context) {
              light = BrefTheme.of(context);
              return Theme(
                data: ThemeData.dark(),
                child: Builder(
                  builder: (darkContext) {
                    dark = BrefTheme.of(darkContext);
                    return const SizedBox();
                  },
                ),
              );
            },
          ),
        ),
      );
      return (light: light, dark: dark);
    }

    void paintAndVerify(DiagramFigure figure, {required String reason}) {
      expect(figure.size.width.isFinite && figure.size.width > 0, isTrue, reason: reason);
      expect(figure.size.height.isFinite && figure.size.height > 0, isTrue, reason: reason);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      figure.paint(canvas, const Offset(12, 8));
      recorder.endRecording().dispose();
    }

    testWidgets('renders flowcharts in all directions, cycles, subgraphs, light/dark and TextScaler', (
      tester,
    ) async {
      final themes = await buildThemes(tester);

      const flowCases = [
        '''
flowchart TD
  subgraph intake [Intake]
    A([Start]) --> B[Validate]
    B --> C{Valid?}
  end
  C -->|yes| D[(Store)]
  C -.->|retry| B
  D ==> E((Done))
  D --> D
  B --- F(Audit)
''',
        '''
flowchart LR
  A[Client] --> B{Router}
  B -->|ok| C[(DB)]
  B -.->|err| A
  C ==> D([End])
''',
        '''
flowchart RL
  A[One] --> B[Two] --> C[Three] --> A
''',
        '''
flowchart BT
  subgraph outer [Outer]
    subgraph inner [Inner]
      X[Low] --> Y[Mid]
    end
    Y --> Z[Top]
  end
  X --> Z
''',
        '''
flowchart TB
  subgraph Group
    subgraph Group
      N1[One] --> N2[Two]
    end
  end
  subgraph Group
    N2 --> N3[Three]
  end
''',
        'flowchart TD\n  Solo[Alone]',
      ];

      for (final src in flowCases) {
        final spec = DiagramSpec.parse(src)!;
        for (final theme in [themes.light, themes.dark]) {
          final figNormal = DiagramFigure(spec, theme);
          final figAgain = DiagramFigure(spec, theme);
          final figScaled = DiagramFigure(
            spec,
            theme,
            textScaler: const TextScaler.linear(1.5),
          );

          expect(figNormal.size, figAgain.size, reason: 'Layout must be deterministic');
          expect(
            figScaled.size.width >= figNormal.size.width &&
                figScaled.size.height >= figNormal.size.height,
            isTrue,
            reason: '1.5x TextScaler must grow or preserve diagram size',
          );

          paintAndVerify(figNormal, reason: src);
          paintAndVerify(figScaled, reason: '$src (1.5x)');

          // dispose() must be idempotent and subsequent paint() safe.
          figNormal.dispose();
          figNormal.dispose();
          final rec = ui.PictureRecorder();
          figNormal.paint(Canvas(rec), Offset.zero);
          rec.endRecording().dispose();

          figAgain.dispose();
          figScaled.dispose();
        }
      }
    });

    testWidgets('renders sequenceDiagrams with actors, notes, blocks, activations, light/dark and TextScaler', (
      tester,
    ) async {
      final themes = await buildThemes(tester);

      const seqCases = [
        '''
sequenceDiagram
  actor U as User
  participant A as App
  participant S as Server
  Note left of U: Starts flow
  U->>+A: Click submit
  A->>A: Validate long form payload locally
  A->>+S: POST /items
  alt valid payload
    S->>S: Persist record
    Note over A, S: Transaction committed
    S-->>A: 201 Created
  else invalid
    S--xA: 400 Bad Request
  end
  opt analytics
    A-)S: Track event
  end
  loop poll status
    A->S: Ping
    S-->A:
  end
  deactivate S
  A-->>-U: Show toast
  Note right of S: Done
''',
        'sequenceDiagram\n  participant Solo as Only One',
      ];

      for (final src in seqCases) {
        final spec = DiagramSpec.parse(src)!;
        for (final theme in [themes.light, themes.dark]) {
          final figNormal = DiagramFigure(spec, theme);
          final figScaled = DiagramFigure(
            spec,
            theme,
            textScaler: const TextScaler.linear(1.5),
          );

          paintAndVerify(figNormal, reason: src);
          paintAndVerify(figScaled, reason: '$src (1.5x)');

          expect(
            figScaled.size.width >= figNormal.size.width &&
                figScaled.size.height >= figNormal.size.height,
            isTrue,
          );

          figNormal.dispose();
          figNormal.dispose();
          figScaled.dispose();
        }
      }
    });
  });
}
