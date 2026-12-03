import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'render.dart';

/// The handles a finger moves the ends of a selection with, drawn as the
/// platform draws them.
class SelectionHandles extends StatefulWidget {
  const SelectionHandles({
    super.key,
    required this.marks,
    required this.scroll,
    required this.note,
    required this.onMoved,
    this.onDragStart,
  });

  final NoteMarks marks;
  final ScrollController scroll;
  final RenderNote? Function() note;

  /// Called with the new ends of the selection as a handle moves.
  final void Function(int base, int extent) onMoved;

  /// Called when the user starts dragging a handle.
  final VoidCallback? onDragStart;

  @override
  State<SelectionHandles> createState() => _SelectionHandlesState();
}

class _SelectionHandlesState extends State<SelectionHandles> {
  static const _edge = 36.0;

  /// Where the finger holds the handle being dragged, on the line it points
  /// at, which handle it is, and the end of the selection that stays.
  Offset? _at;
  bool? _dragging;
  var _fixed = 0;
  Timer? _autoScroll;

  TextSelectionControls get _controls =>
      const {TargetPlatform.iOS, TargetPlatform.macOS}.contains(defaultTargetPlatform)
      ? cupertinoTextSelectionHandleControls
      : materialTextSelectionHandleControls;

  @override
  void dispose() {
    _autoScroll?.cancel();
    super.dispose();
  }

  void _stopDrag() {
    _autoScroll?.cancel();
    _autoScroll = null;
    _at = null;
    _dragging = null;
  }

  void _scrollWhileDragging() {
    final at = _at;
    final note = widget.note();
    if (at == null || note == null || !note.hasSize || !widget.scroll.hasClients) return;
    final height = note.size.height;
    final edge = math.min(_edge, height / 4);
    final by = at.dy < edge ? at.dy - edge : (at.dy > height - edge ? at.dy - (height - edge) : 0.0);
    if (by == 0) return;
    final position = widget.scroll.position;
    final target = (position.pixels + by / 3).clamp(position.minScrollExtent, position.maxScrollExtent);
    if (target == position.pixels) return;
    position.jumpTo(target);
    widget.onMoved(_fixed, note.offsetAt(at));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.marks, widget.scroll]),
      builder: (context, _) {
        final note = widget.note();
        final marks = widget.marks;
        if (note == null || !note.hasSize || (_at == null && marks.start == marks.end)) return const SizedBox.shrink();
        return Stack(
          children: [
            _handle(context, note, TextSelectionHandleType.left, marks.start, start: true),
            _handle(context, note, TextSelectionHandleType.right, marks.end, start: false),
          ],
        );
      },
    );
  }

  Widget _handle(
    BuildContext context,
    RenderNote note,
    TextSelectionHandleType type,
    int offset, {
    required bool start,
  }) {
    final caret = note.caretRect(offset);
    final active = _dragging == start;
    if (!active && (caret.isEmpty || caret.bottom < 0 || caret.top > note.size.height)) return const SizedBox.shrink();
    final height = caret.height;
    final anchor = _controls.getHandleAnchor(type, height);
    final size = _controls.getHandleSize(height);
    final point = Offset(caret.left, caret.bottom);
    return Positioned(
      left: point.dx - anchor.dx,
      top: point.dy - anchor.dy,
      width: size.width,
      height: size.height,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {
          if (_dragging != null) return;
          _at = point - Offset(0, height / 2);
          _fixed = start ? widget.marks.end : widget.marks.start;
          _dragging = start;
          widget.onDragStart?.call();
        },
        onPointerMove: (e) {
          final at = _at;
          final current = widget.note();
          if (_dragging != start || at == null || current == null || !current.hasSize) return;
          widget.onMoved(_fixed, current.offsetAt(_at = at + e.delta));
          _autoScroll ??= Timer.periodic(const Duration(milliseconds: 16), (_) => _scrollWhileDragging());
        },
        onPointerUp: (_) {
          if (_dragging == start) setState(_stopDrag);
        },
        onPointerCancel: (_) {
          if (_dragging == start) setState(_stopDrag);
        },
        child: _controls.buildHandle(context, type, height),
      ),
    );
  }
}
