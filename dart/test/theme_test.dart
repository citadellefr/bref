import 'package:bref/src/highlight.dart';
import 'package:bref/src/syntax.dart';
import 'package:bref/src/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<BrefTheme> derive(WidgetTester tester, Brightness brightness) async {
    late BrefTheme theme;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Builder(
          builder: (context) {
            theme = BrefTheme.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return theme;
  }

  testWidgets('light and dark themes differ in palettes and are stable', (
    tester,
  ) async {
    final light = await derive(tester, Brightness.light);
    final dark = await derive(tester, Brightness.dark);
    expect(light, isNot(dark));
    expect(light.callouts, isNot(dark.callouts));
    expect(light.peers, isNot(dark.peers));
    expect(light.series, isNot(dark.series));
    expect(light.diffAdded, isNot(dark.diffAdded));
    expect(await derive(tester, Brightness.dark), dark);
    expect((await derive(tester, Brightness.dark)).hashCode, dark.hashCode);
  });

  testWidgets('equality sees each difference', (tester) async {
    final base = await derive(tester, Brightness.light);
    BrefTheme copy({
      TextStyle? text,
      TextStyle? monospace,
      Color? markup,
      Color? accent,
      Color? muted,
      Color? codeBackground,
      Color? highlight,
      Color? selection,
      Color? caret,
      List<Color>? peers,
      List<Color>? tokens,
      List<Color>? callouts,
      List<double>? headings,
      List<Color>? series,
      Color? diffAdded,
      Color? diffRemoved,
    }) => BrefTheme(
      text: text ?? base.text,
      monospace: monospace ?? base.monospace,
      markup: markup ?? base.markup,
      accent: accent ?? base.accent,
      muted: muted ?? base.muted,
      codeBackground: codeBackground ?? base.codeBackground,
      highlight: highlight ?? base.highlight,
      selection: selection ?? base.selection,
      caret: caret ?? base.caret,
      peers: peers ?? base.peers,
      tokens: tokens ?? base.tokens,
      callouts: callouts ?? base.callouts,
      headings: headings ?? base.headings,
      series: series ?? base.series,
      diffAdded: diffAdded ?? base.diffAdded,
      diffRemoved: diffRemoved ?? base.diffRemoved,
    );
    const red = Color(0xFFFF0000);
    expect(copy(), base);
    expect(copy().hashCode, base.hashCode);
    final others = [
      copy(text: const TextStyle(fontSize: 3)),
      copy(monospace: const TextStyle(fontFamily: 'x')),
      copy(markup: red),
      copy(accent: red),
      copy(muted: red),
      copy(codeBackground: red),
      copy(highlight: red),
      copy(selection: red),
      copy(caret: red),
      copy(peers: const [red]),
      copy(tokens: const [red]),
      copy(callouts: const [red]),
      copy(headings: const [1, 1, 1, 1, 1, 1]),
      copy(series: const [red]),
      copy(diffAdded: red),
      copy(diffRemoved: red),
    ];
    for (final o in others) {
      expect(o, isNot(base));
    }
    expect(base == Object(), isFalse);
  });

  testWidgets('peers and authors pick a stable color of the palette', (
    tester,
  ) async {
    final t = await derive(tester, Brightness.light);
    expect(t.peer(1), t.peers[1]);
    expect(t.peer(t.peers.length + 2), t.peers[2]);
    expect(t.author('alice'), t.author('alice'));
    expect(t.peers, contains(t.author('alice')));
    expect(t.peers, contains(t.author('')));
    expect(t.author('a' * 200), isIn(t.peers));
  });

  test('onPeer picks the more readable of black and white', () {
    expect(BrefTheme.onPeer(Colors.black), Colors.white);
    expect(BrefTheme.onPeer(Colors.white), Colors.black);
    expect(BrefTheme.onPeer(const Color(0xFFFFEB3B)), Colors.black);
  });

  testWidgets('style combines the marks of a piece of text', (tester) async {
    final t = await derive(tester, Brightness.light);
    final size = t.text.fontSize ?? 16;

    final h = t.style(0, 2);
    expect(h.fontSize, size * t.headings[1]);
    expect(h.fontWeight, FontWeight.w700);

    final code = t.style(Mark.code, 0);
    expect(code.fontFamily, t.monospace.fontFamily);
    expect(code.fontSize, size * 0.9);
    expect(code.backgroundColor, t.codeBackground);
    expect(t.style(Mark.code | Mark.fence, 0).backgroundColor, isNull);

    expect(t.style(Mark.strong, 0).fontWeight, FontWeight.w700);
    expect(t.style(Mark.emphasis, 0).fontStyle, FontStyle.italic);
    expect(t.style(Mark.strike, 0).decoration, TextDecoration.lineThrough);
    expect(t.style(Mark.highlight, 0).backgroundColor, t.highlight);
    expect(t.style(Mark.quote, 0).color, t.muted);
    expect(t.style(Mark.frontMatter, 0).fontFamily, t.monospace.fontFamily);
    expect(t.style(Mark.link, 0).color, t.accent);
    expect(t.style(Mark.task, 0).color, t.accent);
    expect(t.style(Mark.url, 0).color, t.muted);
    expect(t.style(Mark.math, 0).color, t.muted);
    expect(t.style(Mark.html, 0).color, t.muted);
    expect(t.style(Mark.markup, 0).color, t.markup);
    expect(t.style(Mark.markup | Mark.listMarker, 0).color, t.accent);
    expect(t.style(0, 0), t.text);
  });

  testWidgets('code tokens take their color, comments in italics', (
    tester,
  ) async {
    final t = await derive(tester, Brightness.light);
    for (final token in Token.values) {
      final s = t.style(Mark.token(token), 0);
      expect(s.color, t.tokens[token.index]);
      expect(s.fontStyle == FontStyle.italic, token == Token.comment);
    }
  });

  testWidgets('callouts take the color of their kind', (tester) async {
    final t = await derive(tester, Brightness.light);
    final marks = Mark.callouts | (3 << 25);
    final s = t.style(marks, 0);
    expect(s.color, t.callouts[3]);
    expect(s.fontWeight, FontWeight.w600);
  });
}
