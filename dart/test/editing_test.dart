import 'package:bref/src/editing.dart';
import 'package:bref/src/note_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('moves by characters as the reader sees them', () {
    final t = NoteText('ét😀\nb\n');
    expect(nextCharacter(t, 0), 2);
    expect(nextCharacter(t, 3), 5);
    expect(nextCharacter(t, 5), 6);
    expect(previousCharacter(t, 5), 3);
    expect(previousCharacter(t, 2), 0);
    expect(previousCharacter(t, 6), 5);
    expect(nextCharacter(t, t.length), t.length);
  });

  test('moves by words, stopping at the ends of lines', () {
    final t = NoteText('Le chat, noir.\nfin\n');
    expect(nextWord(t, 0), 2);
    expect(nextWord(t, 2), 7);
    expect(nextWord(t, 7), 8);
    expect(nextWord(t, 14), 15);
    expect(previousWord(t, 14), 13);
    expect(previousWord(t, 13), 9);
    expect(previousWord(t, 15), 14);
    expect(wordAt(t, 4), (3, 7));
    expect(wordAt(t, 14), (13, 14));
  });

  test('word moves and wordAt never split UTF-16 surrogate pairs', () {
    bool midSurrogate(String s, int i) {
      if (i <= 0 || i >= s.length) return false;
      final prev = s.codeUnitAt(i - 1), curr = s.codeUnitAt(i);
      return prev >= 0xD800 && prev < 0xDC00 && curr >= 0xDC00 && curr < 0xE000;
    }

    bool hasUnpairedSurrogate(String s) {
      for (var i = 0; i < s.length; i++) {
        final c = s.codeUnitAt(i);
        if (c >= 0xD800 && c < 0xDC00) {
          if (i + 1 >= s.length || s.codeUnitAt(i + 1) < 0xDC00 || s.codeUnitAt(i + 1) >= 0xE000) return true;
          i++;
        } else if (c >= 0xDC00 && c < 0xE000) {
          return true;
        }
      }
      return false;
    }

    // Non-BMP math letters: 𝐀 (U+1D400), 𝐁 (U+1D401), 𝑐 (U+1D450); emojis: 😀, 👍🏽, 🇫🇷, 👨‍👩‍👧
    final t = NoteText('a𝐀𝐁b 😀🎉 👍🏽 🇫🇷 👨‍👩‍👧 𝐀\n😀 𝑐\n');
    expect(t.substring(0, 6), 'a𝐀𝐁b');
    expect(nextWord(t, 0), 6);
    expect(nextWord(t, 6), 11); // past ' ' and '😀🎉'
    expect(previousWord(t, 6), 0);
    expect(previousWord(t, 11), 7);
    expect(wordAt(t, 0), (0, 6));
    expect(wordAt(t, 1), (0, 6));
    expect(wordAt(t, 2), (0, 6)); // mid-surrogate inside 𝐀
    expect(wordAt(t, 7), (7, 11));
    expect(wordAt(t, 8), (7, 11)); // mid-surrogate inside 😀

    // End of line landing on a surrogate pair (math letter and emoji)
    final mathEnd = NoteText('a𝐀\n');
    expect(wordAt(mathEnd, 3), (0, 3));
    expect(previousWord(mathEnd, 3), 0);
    expect(nextWord(mathEnd, 0), 3);

    final emojiEnd = NoteText('a😀\n');
    expect(wordAt(emojiEnd, 3), (1, 3));
    expect(previousWord(emojiEnd, 3), 1);
    expect(nextWord(emojiEnd, 1), 3);

    // Exhaustive check at every code unit offset, including mid-surrogate inputs
    final raw = t.text;
    for (var o = 0; o <= t.length; o++) {
      final n = nextWord(t, o);
      expect(midSurrogate(raw, n), isFalse, reason: 'nextWord($o) = $n');
      expect(n, o == t.length ? equals(o) : greaterThan(o), reason: 'nextWord($o)');

      final p = previousWord(t, o);
      expect(midSurrogate(raw, p), isFalse, reason: 'previousWord($o) = $p');
      expect(p, o == 0 ? equals(o) : lessThan(o), reason: 'previousWord($o)');

      final (start, end) = wordAt(t, o);
      expect(midSurrogate(raw, start), isFalse, reason: 'wordAt($o).start = $start');
      expect(midSurrogate(raw, end), isFalse, reason: 'wordAt($o).end = $end');
      expect(hasUnpairedSurrogate(t.substring(start, end)), isFalse, reason: 'wordAt($o) = ($start, $end)');
    }

    // Walking forward and backward across the entire text visits only valid boundaries
    var pos = 0;
    while (pos < t.length) {
      final next = nextWord(t, pos);
      expect(next, greaterThan(pos));
      expect(midSurrogate(raw, next), isFalse);
      pos = next;
    }
    while (pos > 0) {
      final prev = previousWord(t, pos);
      expect(prev, lessThan(pos));
      expect(midSurrogate(raw, prev), isFalse);
      pos = prev;
    }

    // Defensive check on unpaired surrogates: never merges neighboring BMP characters
    final broken = NoteText('\uD835a\uDC00\n');
    expect(wordAt(broken, 1), (1, 2));
    expect(nextWord(broken, 0), 1);
    expect(previousWord(broken, 3), 2);
  });

  test('Enter goes on with lists and quotes, or ends them', () {
    String press(String line, [int? at]) {
      final t = NoteText('$line\n');
      final r = enter(t, at ?? line.length);
      if (r == null) return 'none';
      final text = t.text;
      return text.substring(0, r.start) + r.text + text.substring(r.end);
    }

    expect(press('- un'), '- un\n- ');
    expect(press('  * [x] fait'), '  * [x] fait\n  * [ ] ');
    expect(press('9. neuf'), '9. neuf\n10. ');
    expect(press('> > cité'), '> > cité\n> > ');
    expect(press('> - dans'), '> - dans\n> - ');
    expect(press('- '), '');
    expect(press('3. '), '');
    expect(press('> '), '');
    expect(press('texte'), 'none');
    expect(press('- un', 1), 'none');
  });

  test('indents and outdents lines', () {
    final t = NoteText('- a\n\t- b\nc\n');
    expect(indent(t, 0, 5, outdent: false), [(start: 0, end: 0, text: '  '), (start: 4, end: 4, text: '\t')]);
    expect(indent(t, 0, t.length, outdent: true), [(start: 4, end: 5, text: '')]);
  });
}
