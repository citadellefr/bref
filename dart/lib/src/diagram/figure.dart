import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../line_view.dart' show Figure;
import '../theme.dart';
import 'layout.dart';
import 'spec.dart';

/// Pure Dart/Canvas renderer for a parsed Mermaid [DiagramSpec].
class DiagramFigure extends Figure {
  DiagramFigure(
    this.spec,
    this.theme, {
    TextScaler textScaler = TextScaler.noScaling,
  }) : _scaler = textScaler {
    final baseSize = theme.text.fontSize ?? 16.0;
    final textScale = (textScaler.scale(baseSize) / baseSize).clamp(0.5, 4.0);
    switch (spec) {
      case final FlowchartSpec flow:
        _flow = layoutFlowchart(flow, makeText: _makeText, textScale: textScale);
        size = _flow!.size;
      case final SequenceSpec seq:
        _sequence = layoutSequence(seq, makeText: _makeText, textScale: textScale);
        size = _sequence!.size;
    }
  }

  final DiagramSpec spec;
  final BrefTheme theme;
  final TextScaler _scaler;

  final _painters = <TextPainter>[];
  FlowchartLayout? _flow;
  SequenceLayout? _sequence;
  var _disposed = false;

  @override
  late final Size size;

  Color get _fg => theme.text.color ?? const Color(0xFF1F2328);

  bool get _isDark => _fg.computeLuminance() > 0.5;

  Color get _nodeFill => theme.codeBackground;

  Color get _nodeStroke => theme.accent.withValues(alpha: _isDark ? 0.80 : 0.75);

  Color get _decisionFill => Color.alphaBlend(
        theme.accent.withValues(alpha: _isDark ? 0.18 : 0.10),
        theme.codeBackground,
      );

  Color get _subgraphFill => theme.codeBackground.withValues(alpha: _isDark ? 0.35 : 0.45);

  Color get _subgraphStroke => theme.muted.withValues(alpha: 0.55);

  Color get _edgeColor => theme.muted;

  Color get _labelBg => theme.codeBackground.withValues(alpha: 0.94);

  Color get _noteFill => theme.highlight;

  Color get _noteStroke =>
      theme.callouts.length > 2 ? theme.callouts[2].withValues(alpha: 0.72) : theme.muted;

  Color get _activationFill => Color.alphaBlend(
        theme.accent.withValues(alpha: _isDark ? 0.30 : 0.18),
        theme.codeBackground,
      );

  Color get _blockTagFill => Color.alphaBlend(
        theme.accent.withValues(alpha: _isDark ? 0.26 : 0.14),
        theme.codeBackground,
      );

  TextPainter _makeText(
    String text, {
    required double scale,
    required double maxWidth,
    FontWeight fontWeight = FontWeight.normal,
    Color? color,
    int maxLines = 1,
    TextAlign align = TextAlign.center,
  }) {
    final baseFontSize = theme.text.fontSize ?? 16.0;
    final style = theme.text.copyWith(
      fontSize: baseFontSize * scale,
      fontWeight: fontWeight,
      height: 1.25,
      color: color ?? _fg,
    );
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: align,
      textScaler: _scaler,
      maxLines: maxLines,
      ellipsis: '…',
    )..layout(maxWidth: math.max(1.0, maxWidth));
    _painters.add(tp);
    return tp;
  }

  @override
  void paint(Canvas canvas, Offset at) {
    if (_disposed) return;
    canvas
      ..save()
      ..translate(at.dx, at.dy);
    if (_flow != null) {
      _paintFlowchart(canvas, _flow!);
    } else if (_sequence != null) {
      _paintSequence(canvas, _sequence!);
    }
    canvas.restore();
  }

  // -------------------------------------------------------------------------
  // Flowchart painting
  // -------------------------------------------------------------------------

  void _paintFlowchart(Canvas canvas, FlowchartLayout layout) {
    final sgFill = Paint()..color = _subgraphFill;
    final sgStroke = Paint()
      ..color = _subgraphStroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    for (final sg in layout.subgraphs) {
      final rr = RRect.fromRectAndRadius(sg.rect, const Radius.circular(8));
      canvas
        ..drawRRect(rr, sgFill)
        ..drawRRect(rr, sgStroke);
      sg.title.paint(canvas, sg.titleAt);
    }

    for (final e in layout.edges) {
      _paintFlowEdge(canvas, e);
    }

    for (final n in layout.nodes) {
      _paintFlowNode(canvas, n);
    }

    for (final e in layout.edges) {
      _paintFlowEdgeLabel(canvas, e);
    }
  }

  void _paintFlowEdge(Canvas canvas, PlacedFlowEdge placed) {
    final seg = placed.segment;
    final path = Path()..moveTo(seg.p0.dx, seg.p0.dy);
    if (seg.isCubic) {
      path.cubicTo(seg.c1.dx, seg.c1.dy, seg.c2.dx, seg.c2.dy, seg.p1.dx, seg.p1.dy);
    } else {
      path.lineTo(seg.p1.dx, seg.p1.dy);
    }

    final strokeWidth = switch (placed.edge.style) {
      FlowEdgeStyle.thick => 2.8,
      FlowEdgeStyle.solid || FlowEdgeStyle.dotted => 1.6,
    };
    final stroke = Paint()
      ..color = _edgeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (placed.edge.style == FlowEdgeStyle.dotted) {
      _drawDashedPath(canvas, path, stroke);
    } else {
      canvas.drawPath(path, stroke);
    }

    if (placed.edge.hasArrow) {
      final arrowLen = placed.edge.style == FlowEdgeStyle.thick ? 10.5 : 8.5;
      final arrowHalf = placed.edge.style == FlowEdgeStyle.thick ? 5.2 : 4.2;
      _drawFilledArrowhead(canvas, seg.p1, seg.endAngle, arrowLen, arrowHalf, _edgeColor);
    }
  }

  void _paintFlowEdgeLabel(Canvas canvas, PlacedFlowEdge placed) {
    final tp = placed.label;
    final bg = placed.labelBg;
    final labelAt = placed.labelAt;
    if (tp == null || bg == null || labelAt == null) return;
    final rr = RRect.fromRectAndRadius(bg, const Radius.circular(4));
    canvas
      ..drawRRect(rr, Paint()..color = _labelBg)
      ..drawRRect(
        rr,
        Paint()
          ..color = theme.markup.withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
    tp.paint(canvas, labelAt);
  }

  void _paintFlowNode(Canvas canvas, PlacedFlowNode placed) {
    final r = placed.rect;
    final fill = Paint()
      ..color = placed.node.shape == FlowNodeShape.diamond ? _decisionFill : _nodeFill;
    final stroke = Paint()
      ..color = _nodeStroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    switch (placed.node.shape) {
      case FlowNodeShape.rectangle:
        final rr = RRect.fromRectAndRadius(r, const Radius.circular(4));
        canvas
          ..drawRRect(rr, fill)
          ..drawRRect(rr, stroke);
      case FlowNodeShape.rounded:
        final rr = RRect.fromRectAndRadius(r, const Radius.circular(10));
        canvas
          ..drawRRect(rr, fill)
          ..drawRRect(rr, stroke);
      case FlowNodeShape.stadium:
        final rr = RRect.fromRectAndRadius(r, Radius.circular(r.height / 2));
        canvas
          ..drawRRect(rr, fill)
          ..drawRRect(rr, stroke);
      case FlowNodeShape.diamond:
        final path = Path()
          ..moveTo(r.center.dx, r.top)
          ..lineTo(r.right, r.center.dy)
          ..lineTo(r.center.dx, r.bottom)
          ..lineTo(r.left, r.center.dy)
          ..close();
        canvas
          ..drawPath(path, fill)
          ..drawPath(path, stroke);
      case FlowNodeShape.circle:
        canvas
          ..drawOval(r, fill)
          ..drawOval(r, stroke);
      case FlowNodeShape.cylinder:
        _paintCylinder(canvas, r, fill, stroke);
    }

    placed.label.paint(canvas, placed.labelAt);
  }

  void _paintCylinder(Canvas canvas, Rect r, Paint fill, Paint stroke) {
    final capH = math.min(12.0, r.height * 0.24);
    final topOval = Rect.fromLTWH(r.left, r.top, r.width, capH);
    final bottomOval = Rect.fromLTWH(r.left, r.bottom - capH, r.width, capH);
    final body = Path()
      ..moveTo(r.left, r.top + capH / 2)
      ..lineTo(r.left, r.bottom - capH / 2)
      ..arcTo(bottomOval, math.pi, -math.pi, false)
      ..lineTo(r.right, r.top + capH / 2)
      ..arcTo(topOval, 0, -math.pi, false)
      ..close();

    canvas.drawPath(body, fill);
    final rim = Path()
      ..moveTo(r.left, r.top + capH / 2)
      ..lineTo(r.left, r.bottom - capH / 2)
      ..arcTo(bottomOval, math.pi, -math.pi, false)
      ..lineTo(r.right, r.top + capH / 2);
    canvas
      ..drawPath(rim, stroke)
      ..drawOval(topOval, fill)
      ..drawOval(topOval, stroke);
  }

  // -------------------------------------------------------------------------
  // SequenceDiagram painting
  // -------------------------------------------------------------------------

  void _paintSequence(Canvas canvas, SequenceLayout layout) {
    final lifelinePaint = Paint()
      ..color = theme.markup
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    for (final p in layout.participants) {
      final path = Path()
        ..moveTo(p.x, p.lifelineTop)
        ..lineTo(p.x, p.lifelineBottom);
      _drawDashedPath(canvas, path, lifelinePaint, dash: 5, gap: 4);
    }

    for (final b in layout.blocks) {
      _paintSequenceBlock(canvas, b);
    }

    final actFill = Paint()..color = _activationFill;
    final actStroke = Paint()
      ..color = _nodeStroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (final a in layout.activations) {
      canvas
        ..drawRect(a.rect, actFill)
        ..drawRect(a.rect, actStroke);
    }

    for (final p in layout.participants) {
      _paintParticipant(canvas, p);
    }

    for (final m in layout.messages) {
      _paintSequenceMessage(canvas, m);
    }

    for (final n in layout.notes) {
      _paintSequenceNote(canvas, n);
    }
  }

  void _paintParticipant(Canvas canvas, PlacedParticipant placed) {
    final r = placed.headerRect;
    final stroke = Paint()
      ..color = _nodeStroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    if (placed.participant.isActor) {
      final top = r.top + 2.0;
      final cx = placed.x;
      canvas
        ..drawCircle(Offset(cx, top + 5.5), 5.0, Paint()..color = _nodeFill)
        ..drawCircle(Offset(cx, top + 5.5), 5.0, stroke)
        ..drawLine(Offset(cx, top + 10.5), Offset(cx, top + 20.5), stroke)
        ..drawLine(Offset(cx - 8.0, top + 14.0), Offset(cx + 8.0, top + 14.0), stroke)
        ..drawLine(Offset(cx, top + 20.5), Offset(cx - 6.5, top + 28.0), stroke)
        ..drawLine(Offset(cx, top + 20.5), Offset(cx + 6.5, top + 28.0), stroke);
    } else {
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(5));
      canvas
        ..drawRRect(rr, Paint()..color = _nodeFill)
        ..drawRRect(rr, stroke);
    }
    placed.label.paint(canvas, placed.labelAt);
  }

  void _paintSequenceBlock(Canvas canvas, PlacedSequenceBlock block) {
    final frameFill = Paint()..color = _subgraphFill.withValues(alpha: _isDark ? 0.18 : 0.22);
    final frameStroke = Paint()
      ..color = _subgraphStroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    canvas
      ..drawRect(block.rect, frameFill)
      ..drawRect(block.rect, frameStroke);

    final tr = block.tagRect;
    final cut = math.min(6.0, tr.height * 0.35);
    final tagPath = Path()
      ..moveTo(tr.left, tr.top)
      ..lineTo(tr.right, tr.top)
      ..lineTo(tr.right, tr.bottom - cut)
      ..lineTo(tr.right - cut, tr.bottom)
      ..lineTo(tr.left, tr.bottom)
      ..close();
    canvas
      ..drawPath(tagPath, Paint()..color = _blockTagFill)
      ..drawPath(tagPath, frameStroke);

    block.tagLabel.paint(canvas, block.tagLabelAt);
    if (block.conditionLabel != null && block.conditionLabelAt != null) {
      block.conditionLabel!.paint(canvas, block.conditionLabelAt!);
    }

    for (final div in block.dividers) {
      final divPath = Path()
        ..moveTo(block.rect.left, div.y)
        ..lineTo(block.rect.right, div.y);
      _drawDashedPath(canvas, divPath, frameStroke, dash: 5, gap: 4);
      if (div.label != null && div.labelAt != null) {
        div.label!.paint(canvas, div.labelAt!);
      }
    }
  }

  void _paintSequenceMessage(Canvas canvas, PlacedSequenceMessage placed) {
    final stroke = Paint()
      ..color = _fg.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    late final Path path;
    late final Offset tip;
    late final double angle;

    if (placed.isSelf) {
      final x0 = placed.xFrom;
      final y0 = placed.y;
      final x1 = x0 + placed.selfLoopWidth;
      final y1 = y0 + placed.selfLoopHeight;
      path = Path()
        ..moveTo(x0, y0)
        ..lineTo(x1, y0)
        ..lineTo(x1, y1)
        ..lineTo(placed.xTo, y1);
      tip = Offset(placed.xTo, y1);
      angle = math.pi;
    } else {
      path = Path()
        ..moveTo(placed.xFrom, placed.y)
        ..lineTo(placed.xTo, placed.y);
      tip = Offset(placed.xTo, placed.y);
      angle = placed.xTo >= placed.xFrom ? 0.0 : math.pi;
    }

    if (placed.message.dotted) {
      _drawDashedPath(canvas, path, stroke, dash: 6, gap: 4);
    } else {
      canvas.drawPath(path, stroke);
    }

    final color = stroke.color;
    switch (placed.message.head) {
      case SequenceArrowHead.filled:
        _drawFilledArrowhead(canvas, tip, angle, 9.0, 4.5, color);
      case SequenceArrowHead.open:
        _drawOpenArrowhead(canvas, tip, angle, 9.0, 4.5, stroke);
      case SequenceArrowHead.cross:
        _drawCrossHead(canvas, tip, angle, 4.5, stroke);
      case SequenceArrowHead.line:
        break;
    }

    if (placed.label != null && placed.labelAt != null) {
      placed.label!.paint(canvas, placed.labelAt!);
    }
  }

  void _paintSequenceNote(Canvas canvas, PlacedSequenceNote note) {
    final r = note.rect;
    const fold = 8.0;
    final body = Path()
      ..moveTo(r.left, r.top)
      ..lineTo(r.right - fold, r.top)
      ..lineTo(r.right, r.top + fold)
      ..lineTo(r.right, r.bottom)
      ..lineTo(r.left, r.bottom)
      ..close();
    final crease = Path()
      ..moveTo(r.right - fold, r.top)
      ..lineTo(r.right - fold, r.top + fold)
      ..lineTo(r.right, r.top + fold);

    final stroke = Paint()
      ..color = _noteStroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeJoin = StrokeJoin.round;

    canvas
      ..drawPath(body, Paint()..color = _noteFill)
      ..drawPath(body, stroke)
      ..drawPath(crease, stroke);
    note.text.paint(canvas, note.textAt);
  }

  // -------------------------------------------------------------------------
  // Vector primitives
  // -------------------------------------------------------------------------

  void _drawDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    double dash = 6,
    double gap = 4,
  }) {
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        final end = math.min(d + dash, metric.length);
        canvas.drawPath(metric.extractPath(d, end), paint);
        d += dash + gap;
      }
    }
  }

  void _drawFilledArrowhead(
    Canvas canvas,
    Offset tip,
    double angle,
    double length,
    double halfWidth,
    Color color,
  ) {
    final cos = math.cos(angle);
    final sin = math.sin(angle);
    final base = Offset(tip.dx - cos * length, tip.dy - sin * length);
    final perp = Offset(-sin * halfWidth, cos * halfWidth);
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(base.dx + perp.dx, base.dy + perp.dy)
      ..lineTo(base.dx - perp.dx, base.dy - perp.dy)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _drawOpenArrowhead(
    Canvas canvas,
    Offset tip,
    double angle,
    double length,
    double halfWidth,
    Paint stroke,
  ) {
    final cos = math.cos(angle);
    final sin = math.sin(angle);
    final base = Offset(tip.dx - cos * length, tip.dy - sin * length);
    final perp = Offset(-sin * halfWidth, cos * halfWidth);
    final path = Path()
      ..moveTo(base.dx + perp.dx, base.dy + perp.dy)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(base.dx - perp.dx, base.dy - perp.dy);
    canvas.drawPath(path, stroke);
  }

  void _drawCrossHead(
    Canvas canvas,
    Offset tip,
    double angle,
    double radius,
    Paint stroke,
  ) {
    final cos = math.cos(angle);
    final sin = math.sin(angle);
    final center = Offset(tip.dx - cos * (radius + 1.0), tip.dy - sin * (radius + 1.0));
    canvas
      ..drawLine(
        Offset(center.dx - radius, center.dy - radius),
        Offset(center.dx + radius, center.dy + radius),
        stroke,
      )
      ..drawLine(
        Offset(center.dx - radius, center.dy + radius),
        Offset(center.dx + radius, center.dy - radius),
        stroke,
      );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final tp in _painters) {
      tp.dispose();
    }
    _painters.clear();
  }
}
