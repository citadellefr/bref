import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'layout.dart';
import 'line_view.dart' show FigureView, Ornament;
import 'note_syntax.dart';
import 'syntax.dart';
import 'theme.dart';

/// Someone else's selection, as the note shows it.
typedef PeerMark = ({int sid, String name, int base, int extent});

/// A passage the note colors: a thread of comments, or what one person wrote.
typedef Passage = ({int from, int to, Color color});

/// What is drawn over the text: the selection, the caret and those of the
/// others. Changing it repaints the note without laying it out again.
class NoteMarks extends ChangeNotifier {
  int base = 0;
  int extent = 0;
  bool caret = false;
  TextRange composing = TextRange.empty;
  List<PeerMark> peers = const [];

  /// Drawn under the selection, in order: later ones over the earlier.
  List<Passage> passages = const [];

  int get start => math.min(base, extent);

  int get end => math.max(base, extent);

  void changed() => notifyListeners();
}

/// The note scrolled by [offset]: the lines in view laid out and drawn,
/// with what [marks] holds over them.
class NoteViewport extends LeafRenderObjectWidget {
  const NoteViewport({
    super.key,
    required this.offset,
    required this.layout,
    required this.marks,
    required this.padding,
  });

  final ViewportOffset offset;
  final NoteLayout layout;
  final NoteMarks marks;
  final EdgeInsets padding;

  @override
  RenderNote createRenderObject(BuildContext context) =>
      RenderNote(offset: offset, noteLayout: layout, marks: marks, padding: padding);

  @override
  void updateRenderObject(BuildContext context, RenderNote renderObject) {
    renderObject
      ..offset = offset
      ..noteLayout = layout
      ..marks = marks
      ..padding = padding;
  }
}

typedef _IndexedPassage = ({int order, int from, int to, Color color});
typedef _PeerRange = ({int from, int to, Color color});

class RenderNote extends RenderBox {
  RenderNote({required this._offset, required NoteLayout noteLayout, required this._marks, required this._padding})
    : _layout = noteLayout;

  /// How far beyond the view lines are laid out, so that scrolling a little
  /// shows lines already measured.
  static const _cache = 400.0;

  ViewportOffset _offset;
  NoteLayout _layout;
  NoteMarks _marks;
  EdgeInsets _padding;

  /// The anchor line's top at the last layout: where it moved since is how
  /// far the view must follow.
  double? _anchorTop;
  var _first = 0, _last = -1;
  final _labels = <(String, Color), TextPainter>{};
  TextScaler? _labelScaler;

  final _fillPaint = Paint();
  final _underlinePaint = Paint()..strokeWidth = 1;
  final _boxStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5;
  final _checkPaint = Paint()
    ..color = const Color(0xFFFFFFFF)
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  List<Passage>? _indexedPassages;
  var _indexedPassagesLength = 0;
  var _sortedPassages = <_IndexedPassage>[];
  var _treeMaxTo = const <int>[];
  final _visiblePassages = <_IndexedPassage>[];
  final _activePassages = <_IndexedPassage>[];
  final _visiblePeers = <_PeerRange>[];

  set offset(ViewportOffset value) {
    if (value == _offset) return;
    if (attached) _offset.removeListener(markNeedsLayout);
    _offset = value;
    if (attached) _offset.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  set noteLayout(NoteLayout value) {
    if (value == _layout) return;
    if (attached) _layout.removeListener(markNeedsLayout);
    _layout = value;
    _anchorTop = null;
    if (attached) _layout.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  set marks(NoteMarks value) {
    if (value == _marks) return;
    if (attached) _marks.removeListener(markNeedsPaint);
    _marks = value;
    if (attached) _marks.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  set padding(EdgeInsets value) {
    if (value == _padding) return;
    _padding = value;
    markNeedsLayout();
  }

  EdgeInsets get padding => _padding;

  /// The scroll offset of the top of the view, in the coordinates of the
  /// column of lines.
  double get _viewTop => _offset.pixels - _padding.top;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _offset.addListener(markNeedsLayout);
    _layout.addListener(markNeedsLayout);
    _marks.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _offset.removeListener(markNeedsLayout);
    _layout.removeListener(markNeedsLayout);
    _marks.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    for (final label in _labels.values) {
      label.dispose();
    }
    _indexedPassages = null;
    _sortedPassages = const [];
    _treeMaxTo = const [];
    _visiblePassages.clear();
    _activePassages.clear();
    _visiblePeers.clear();
    super.dispose();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void performLayout() {
    _layout.width = math.max(0, size.width - _padding.horizontal);
    _offset.applyViewportDimension(size.height);
    for (var round = 0; round < 8; round++) {
      _fill();
      final extent = _layout.height + _padding.vertical;
      if (_offset.applyContentDimensions(0, math.max(0, extent - size.height))) break;
    }
  }

  /// Lays out the lines in view, keeping the anchor line where it was on
  /// screen when lines above it changed height.
  void _fill() {
    final known = _anchorTop;
    if (known != null) {
      final moved = _layout.top(_layout.anchor) - known;
      if (moved != 0) _offset.correctBy(moved);
    }
    final top = _viewTop;
    final anchor = _layout.lineAtY(top);
    final anchorTop = _layout.top(anchor);
    final count = _layout.text.lineCount;
    var last = anchor;
    while (last < count) {
      _layout.view(last);
      if (_layout.top(last + 1) > top + size.height + _cache) break;
      last++;
    }
    var first = anchor;
    while (first > 0 && _layout.top(first) > top - _cache) {
      _layout.view(--first);
    }
    final moved = _layout.top(anchor) - anchorTop;
    if (moved != 0) _offset.correctBy(moved);
    _layout.anchor = anchor;
    _anchorTop = _layout.top(anchor);
    _first = first;
    _last = math.min(last, count - 1);
    _layout.forget(_first, _last);
  }

  /// The offset of the text nearest to [local], a point of this box.
  int offsetAt(Offset local) => _layout.offsetAt(local - Offset(_padding.left, -_viewTop));

  /// The offset of the box of a task at [local], a point of this box, or
  /// null; within a square of [target] centered on the box.
  int? taskAt(Offset local, {required double target}) =>
      _layout.taskAt(local - Offset(_padding.left, -_viewTop), target: target);

  /// The link or picture at [local], a point of this box, or null.
  NoteLink? linkAt(Offset local) => _layout.linkAt(local - Offset(_padding.left, -_viewTop));

  /// The caret before [offset], in the coordinates of this box.
  Rect caretRect(int offset) => _layout.caretRect(offset).shift(Offset(_padding.left, -_viewTop));

  /// The caret before [offset], in the coordinates of the scrolled content.
  Rect contentCaretRect(int offset) => _layout.caretRect(offset).shift(Offset(_padding.left, _padding.top));

  void _indexPassages(List<Passage> passages) {
    if (identical(_indexedPassages, passages) && _indexedPassagesLength == passages.length) return;
    _indexedPassages = passages;
    _indexedPassagesLength = passages.length;
    if (passages.isEmpty) {
      _sortedPassages = const [];
      _treeMaxTo = const [];
      return;
    }
    final entries = <_IndexedPassage>[];
    var sorted = true;
    var prevFrom = -1;
    for (var i = 0; i < passages.length; i++) {
      final p = passages[i];
      if (p.from >= p.to) continue;
      if (p.from < prevFrom) sorted = false;
      prevFrom = p.from;
      entries.add((order: i, from: p.from, to: p.to, color: p.color));
    }
    if (entries.isEmpty) {
      _sortedPassages = const [];
      _treeMaxTo = const [];
      return;
    }
    if (!sorted) {
      entries.sort((a, b) {
        final c = a.from.compareTo(b.from);
        return c != 0 ? c : a.order.compareTo(b.order);
      });
    }
    _sortedPassages = entries;
    final n = entries.length;
    if (_treeMaxTo.length < n * 4 || _treeMaxTo.length > n * 8) {
      _treeMaxTo = List<int>.filled(n * 4, 0);
    }
    _buildMaxTo(1, 0, n - 1);
  }

  void _buildMaxTo(int node, int l, int r) {
    if (l == r) {
      _treeMaxTo[node] = _sortedPassages[l].to;
      return;
    }
    final mid = (l + r) >> 1;
    _buildMaxTo(node * 2, l, mid);
    _buildMaxTo(node * 2 + 1, mid + 1, r);
    _treeMaxTo[node] = math.max(_treeMaxTo[node * 2], _treeMaxTo[node * 2 + 1]);
  }

  void _queryPassages(int node, int l, int r, int visStart, int visEnd) {
    if (_treeMaxTo[node] < visStart || _sortedPassages[l].from > visEnd) return;
    if (l == r) {
      _visiblePassages.add(_sortedPassages[l]);
      return;
    }
    final mid = (l + r) >> 1;
    _queryPassages(node * 2, l, mid, visStart, visEnd);
    _queryPassages(node * 2 + 1, mid + 1, r, visStart, visEnd);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final text = _layout.text;
    final theme = _layout.theme;
    final top = _viewTop;
    final bottom = top + size.height;
    canvas
      ..save()
      ..clipRect(offset & size)
      ..translate(offset.dx + _padding.left, offset.dy - top);
    final width = _layout.width;
    final s = _marks;
    var visFirst = _first;
    while (visFirst <= _last && _layout.top(visFirst) + _layout.lineHeight(visFirst) < top) {
      visFirst++;
    }
    var visLast = visFirst - 1;
    while (visLast + 1 <= _last && _layout.top(visLast + 1) <= bottom) {
      visLast++;
    }
    if (visFirst <= visLast) {
      final visStart = text.lineStart(visFirst);
      final visEnd = text.lineEnd(visLast);
      _indexPassages(s.passages);
      _visiblePassages.clear();
      if (_sortedPassages.isNotEmpty) {
        _queryPassages(1, 0, _sortedPassages.length - 1, visStart, visEnd);
      }
      _activePassages.clear();
      _visiblePeers.clear();
      for (final peer in s.peers) {
        if (peer.base == peer.extent) continue;
        final from = math.min(peer.base, peer.extent), to = math.max(peer.base, peer.extent);
        if (to < visStart || from > visEnd) continue;
        _visiblePeers.add((from: from, to: to, color: theme.peer(peer.sid).withValues(alpha: 0.2)));
      }
      var pCursor = 0;
      final hasSelection = s.base != s.extent;
      final hasComposing = s.composing.isValid && !s.composing.isCollapsed;
      final composingColor = theme.text.color ?? const Color(0xFF000000);
      for (var i = visFirst; i <= visLast; i++) {
        final y = _layout.top(i);
        final h = _layout.lineHeight(i);
        final view = _layout.view(i);
        final start = text.lineStart(i), end = text.lineEnd(i);
        final callout = _layout.syntax.line(i).callout;
        if (callout != null) {
          _fillPaint.color = theme.callouts[callout.index].withValues(alpha: 0.12);
          canvas.drawRect(Rect.fromLTWH(-8, y, width + 16, h), _fillPaint);
        } else if (_layout.syntax.inBlock(i) && view is! FigureView) {
          _fillPaint.color = theme.codeBackground;
          canvas.drawRect(Rect.fromLTWH(-8, y, width + 16, h), _fillPaint);
        }
        if (_activePassages.isNotEmpty) {
          var w = 0;
          for (var r = 0; r < _activePassages.length; r++) {
            final p = _activePassages[r];
            if (p.to >= start) _activePassages[w++] = p;
          }
          _activePassages.length = w;
        }
        var lastOrder = _activePassages.isEmpty ? -1 : _activePassages.last.order;
        var needSort = false;
        while (pCursor < _visiblePassages.length && _visiblePassages[pCursor].from <= end) {
          final p = _visiblePassages[pCursor++];
          if (p.to >= start) {
            if (p.order < lastOrder) needSort = true;
            lastOrder = p.order;
            _activePassages.add(p);
          }
        }
        if (needSort) _activePassages.sort((a, b) => a.order.compareTo(b.order));
        for (final p in _activePassages) {
          _fillPaint.color = p.color;
          _range(canvas, i, y, start, end, p.from, p.to, _fillPaint);
        }
        for (final peer in _visiblePeers) {
          _fillPaint.color = peer.color;
          _range(canvas, i, y, start, end, peer.from, peer.to, _fillPaint);
        }
        if (hasSelection) {
          _fillPaint.color = theme.selection;
          _range(canvas, i, y, start, end, s.start, s.end, _fillPaint);
        }
        view.paint(canvas, Offset(0, y));
        for (final o in view.ornaments) {
          _ornament(canvas, o, o.rect.shift(Offset(0, y)), y, h, theme, callout);
        }
        if (hasComposing) {
          _underline(canvas, i, y, start, end, s.composing, composingColor);
        }
      }
    }
    if (_first <= _last && s.peers.isNotEmpty) {
      final firstStart = text.lineStart(_first);
      final lastEnd = text.lineEnd(_last);
      for (final peer in s.peers) {
        if (peer.extent < firstStart || peer.extent > lastEnd) continue;
        _peerCaret(canvas, _layout.caretRect(peer.extent), theme.peer(peer.sid), peer.name);
      }
    }
    if (s.caret && s.base == s.extent) {
      final caret = _layout.caretRect(s.extent);
      if (!caret.isEmpty) {
        _fillPaint.color = theme.caret;
        canvas.drawRect(caret, _fillPaint);
      }
    }
    canvas.restore();
  }

  /// Fills what [from] to [to] covers of line [i]; a selection going on past
  /// the line's end covers a space's width after it, standing for its "\n".
  void _range(Canvas canvas, int i, double y, int start, int end, int from, int to, Paint paint) {
    if (from >= to || to < start || from > end) return;
    for (final box in _layout.boxes(i, math.max(from, start) - start, math.min(to, end) - start)) {
      canvas.drawRect(box.shift(Offset(0, y)), paint);
    }
    if (to > end) {
      final caret = _layout.caretRect(end);
      if (!caret.isEmpty) canvas.drawRect(Rect.fromLTWH(caret.left, caret.top, caret.height / 3, caret.height), paint);
    }
  }

  void _underline(Canvas canvas, int i, double y, int start, int end, TextRange range, Color color) {
    if (range.end < start || range.start > end) return;
    _underlinePaint.color = color;
    for (final box in _layout.boxes(i, math.max(range.start, start) - start, math.min(range.end, end) - start)) {
      final r = box.shift(Offset(0, y));
      canvas.drawLine(r.bottomLeft.translate(0, -1), r.bottomRight.translate(0, -1), _underlinePaint);
    }
  }

  /// The box of a task, the bar of a quote, a rule or a picture, over
  /// [rect]; a bar runs the height of the line, from [y] for [h].
  void _ornament(Canvas canvas, Ornament o, Rect rect, double y, double h, BrefTheme theme, CalloutKind? callout) {
    final kind = o.kind;
    switch (kind) {
      case SwapKind.formula || SwapKind.display:
        final formula = o.formula;
        formula?.paint(canvas, Offset(rect.left, rect.top + formula.height));
      case SwapKind.picture:
        final info = _layout.cache?.picture(o.text);
        if (info != null) {
          paintImage(
            canvas: canvas,
            rect: rect,
            image: info.image,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.medium,
          );
        }
      case SwapKind.bar:
        _fillPaint.color = callout == null ? theme.markup : theme.callouts[callout.index];
        canvas.drawRect(Rect.fromLTWH(rect.left + 1, y, 3, h), _fillPaint);
      case SwapKind.rule:
        _fillPaint.color = theme.markup;
        canvas.drawRect(Rect.fromLTWH(rect.left, rect.center.dy - 0.5, rect.width, 1), _fillPaint);
      case SwapKind.box || SwapKind.doneBox:
        final side = math.min(rect.width, rect.height) * 0.8;
        final box = RRect.fromRectAndRadius(
          Rect.fromCenter(center: rect.center, width: side, height: side),
          Radius.circular(side / 5),
        );
        if (kind == SwapKind.box) {
          _boxStrokePaint.color = theme.markup;
          canvas.drawRRect(box, _boxStrokePaint);
          break;
        }
        _fillPaint.color = theme.accent;
        canvas.drawRRect(box, _fillPaint);
        final check = Path()
          ..moveTo(box.left + side * 0.22, box.top + side * 0.52)
          ..lineTo(box.left + side * 0.42, box.top + side * 0.72)
          ..lineTo(box.left + side * 0.78, box.top + side * 0.3);
        _checkPaint.strokeWidth = side / 8;
        canvas.drawPath(check, _checkPaint);
      default:
    }
  }

  /// Someone's caret, with their name on a tag above it.
  void _peerCaret(Canvas canvas, Rect caret, Color color, String name) {
    if (caret.isEmpty) return;
    _fillPaint.color = color;
    canvas.drawRect(caret, _fillPaint);
    if (name.isEmpty) return;
    final scaler = _layout.scaler;
    if (scaler != _labelScaler) {
      for (final label in _labels.values) {
        label.dispose();
      }
      _labels.clear();
      _labelScaler = scaler;
    }
    final ink = BrefTheme.onPeer(color);
    final label = _labels[(name, ink)] ??= TextPainter(
      text: TextSpan(
        text: name,
        style: TextStyle(color: ink, fontSize: 11, fontWeight: FontWeight.w600, height: 1.2),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: scaler.scale(160));
    final tag = Rect.fromLTWH(caret.left, caret.top - label.height - 4, label.width + 8, label.height + 4);
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        tag,
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
        bottomRight: const Radius.circular(3),
      ),
      _fillPaint,
    );
    label.paint(canvas, tag.topLeft + const Offset(4, 2));
  }
}
