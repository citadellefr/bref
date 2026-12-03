import 'dart:typed_data';

import 'package:trame/trame.dart';

import 'note_text.dart';

/// How a line of a version stands against the note as it is.
enum DiffKind { same, added, removed }

typedef DiffLine = ({DiffKind kind, String text});

/// The lines of [before] and [after] side by side: what both have, what only
/// [after] has and what only [before] has. Past a size no one reads a
/// difference at, the lines between the common ends are shown as replaced.
List<DiffLine> lineDiff(List<String> before, List<String> after) {
  var head = 0;
  while (head < before.length && head < after.length && before[head] == after[head]) {
    head++;
  }
  var tail = 0;
  while (tail < before.length - head &&
      tail < after.length - head &&
      before[before.length - 1 - tail] == after[after.length - 1 - tail]) {
    tail++;
  }
  final ea = before.length - tail;
  final eb = after.length - tail;
  final out = <DiffLine>[for (var i = 0; i < head; i++) (kind: DiffKind.same, text: before[i])];
  _middle(before, head, ea, after, head, eb, out);
  for (var i = ea; i < before.length; i++) {
    out.add((kind: DiffKind.same, text: before[i]));
  }
  return out;
}

const _largest = 4000000;

void _middle(List<String> a, int a0, int a1, List<String> b, int b0, int b1, List<DiffLine> out) {
  final na = a1 - a0;
  final nb = b1 - b0;
  if (na == 0) {
    for (var j = b0; j < b1; j++) {
      out.add((kind: DiffKind.added, text: b[j]));
    }
    return;
  }
  if (nb == 0) {
    for (var i = a0; i < a1; i++) {
      out.add((kind: DiffKind.removed, text: a[i]));
    }
    return;
  }
  if (na * nb > _largest) {
    for (var i = a0; i < a1; i++) {
      out.add((kind: DiffKind.removed, text: a[i]));
    }
    for (var j = b0; j < b1; j++) {
      out.add((kind: DiffKind.added, text: b[j]));
    }
    return;
  }
  final width = (na < nb ? na : nb) + 1;
  final top = Uint32List(width);
  final bot = Uint32List(width);
  _hirschberg(a, a0, a1, b, b0, b1, out, top, bot);
}

void _hirschberg(
  List<String> a,
  int a0,
  int a1,
  List<String> b,
  int b0,
  int b1,
  List<DiffLine> out,
  Uint32List top,
  Uint32List bot,
) {
  while (a0 < a1 && b0 < b1 && a[a0] == b[b0]) {
    out.add((kind: DiffKind.same, text: a[a0]));
    a0++;
    b0++;
  }
  var tail = 0;
  while (a0 < a1 - tail && b0 < b1 - tail && a[a1 - 1 - tail] == b[b1 - 1 - tail]) {
    tail++;
  }
  final ea = a1 - tail;
  final eb = b1 - tail;
  final na = ea - a0;
  final nb = eb - b0;
  if (na == 0) {
    for (var j = b0; j < eb; j++) {
      out.add((kind: DiffKind.added, text: b[j]));
    }
  } else if (nb == 0) {
    for (var i = a0; i < ea; i++) {
      out.add((kind: DiffKind.removed, text: a[i]));
    }
  } else if (na == 1) {
    final line = a[a0];
    var hit = -1;
    for (var j = b0; j < eb; j++) {
      if (b[j] == line) {
        hit = j;
        break;
      }
    }
    if (hit < 0) {
      out.add((kind: DiffKind.removed, text: line));
      for (var j = b0; j < eb; j++) {
        out.add((kind: DiffKind.added, text: b[j]));
      }
    } else {
      for (var j = b0; j < hit; j++) {
        out.add((kind: DiffKind.added, text: b[j]));
      }
      out.add((kind: DiffKind.same, text: line));
      for (var j = hit + 1; j < eb; j++) {
        out.add((kind: DiffKind.added, text: b[j]));
      }
    }
  } else if (nb == 1) {
    final line = b[b0];
    var hit = -1;
    for (var i = a0; i < ea; i++) {
      if (a[i] == line) {
        hit = i;
        break;
      }
    }
    if (hit < 0) {
      for (var i = a0; i < ea; i++) {
        out.add((kind: DiffKind.removed, text: a[i]));
      }
      out.add((kind: DiffKind.added, text: line));
    } else {
      for (var i = a0; i < hit; i++) {
        out.add((kind: DiffKind.removed, text: a[i]));
      }
      out.add((kind: DiffKind.same, text: line));
      for (var i = hit + 1; i < ea; i++) {
        out.add((kind: DiffKind.removed, text: a[i]));
      }
    }
  } else if (na >= nb) {
    final mid = a0 + (na >> 1);
    _lcsForward(a, a0, mid, b, b0, eb, top);
    _lcsBackward(a, mid, ea, b, b0, eb, bot);
    var best = -1;
    var split = 0;
    for (var k = 0; k <= nb; k++) {
      final sum = top[k] + bot[k];
      if (sum > best) {
        best = sum;
        split = k;
      }
    }
    _hirschberg(a, a0, mid, b, b0, b0 + split, out, top, bot);
    _hirschberg(a, mid, ea, b, b0 + split, eb, out, top, bot);
  } else {
    final mid = b0 + (nb >> 1);
    _lcsForward(b, b0, mid, a, a0, ea, top);
    _lcsBackward(b, mid, eb, a, a0, ea, bot);
    var best = -1;
    var split = 0;
    for (var k = 0; k <= na; k++) {
      final sum = top[k] + bot[k];
      if (sum >= best) {
        best = sum;
        split = k;
      }
    }
    _hirschberg(a, a0, a0 + split, b, b0, mid, out, top, bot);
    _hirschberg(a, a0 + split, ea, b, mid, eb, out, top, bot);
  }
  for (var i = ea; i < a1; i++) {
    out.add((kind: DiffKind.same, text: a[i]));
  }
}

void _lcsForward(List<String> first, int f0, int f1, List<String> second, int s0, int s1, Uint32List row) {
  final m = s1 - s0;
  row.fillRange(0, m + 1, 0);
  for (var i = f0; i < f1; i++) {
    final line = first[i];
    var diag = 0;
    for (var j = 1; j <= m; j++) {
      final up = row[j];
      if (line == second[s0 + j - 1]) {
        row[j] = diag + 1;
      } else {
        final left = row[j - 1];
        if (left > up) row[j] = left;
      }
      diag = up;
    }
  }
}

void _lcsBackward(List<String> first, int f0, int f1, List<String> second, int s0, int s1, Uint32List row) {
  final m = s1 - s0;
  row.fillRange(0, m + 1, 0);
  for (var i = f1 - 1; i >= f0; i--) {
    final line = first[i];
    var diag = 0;
    for (var j = m - 1; j >= 0; j--) {
      final down = row[j];
      if (line == second[s0 + j]) {
        row[j] = diag + 1;
      } else {
        final right = row[j + 1];
        if (right > down) row[j] = right;
      }
      diag = down;
    }
  }
}

/// The text of a file as the note's flow holds it: lines ended by "\n", and
/// the final mark every flow ends with.
String flowOf(String file) => '${file.replaceAll('\r\n', '\n')}\n';

/// Restores a version of the note in one edit, which others see and undo
/// takes back: only what differs from the note now is replaced, so what
/// they wrote around it keeps its author and its comments.
extension History on DocSession {
  bool restoreText(String version) {
    final now = document[noteBody]?.text?.text;
    if (now == null) return false;
    final then = flowOf(version);
    var head = 0;
    final most = now.length < then.length ? now.length : then.length;
    while (head < most && now.codeUnitAt(head) == then.codeUnitAt(head)) {
      head++;
    }
    if (head > 0 && _high(now.codeUnitAt(head - 1))) head--;
    var tail = 0;
    while (tail < most - head && now.codeUnitAt(now.length - 1 - tail) == then.codeUnitAt(then.length - 1 - tail)) {
      tail++;
    }
    if (tail > 0 && _low(now.codeUnitAt(now.length - tail))) tail--;
    if (head + tail == now.length && head + tail == then.length) return false;
    final by = id.isEmpty ? null : {'by': id};
    return edit(
      Edit([
        Change.text(
          noteBody,
          Delta()
            ..retain(head)
            ..delete(now.length - head - tail)
            ..insert(then.substring(head, then.length - tail), by),
        ),
      ]),
    );
  }
}

bool _high(int unit) => unit >= 0xD800 && unit < 0xDC00;

bool _low(int unit) => unit >= 0xDC00 && unit < 0xE000;
