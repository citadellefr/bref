import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'spec.dart';

/// Factory used by layout engines to construct and track [TextPainter]s.
typedef DiagramTextFactory = TextPainter Function(
  String text, {
  required double scale,
  required double maxWidth,
  FontWeight fontWeight,
  Color? color,
  int maxLines,
  TextAlign align,
});

// ---------------------------------------------------------------------------
// Flowchart layout
// ---------------------------------------------------------------------------

/// One straight or cubic Bezier segment of a routed edge.
class EdgeSegment {
  const EdgeSegment.line(this.p0, this.p1)
      : c1 = p0,
        c2 = p1,
        isCubic = false;

  const EdgeSegment.cubic(this.p0, this.c1, this.c2, this.p1) : isCubic = true;

  final Offset p0;
  final Offset c1;
  final Offset c2;
  final Offset p1;
  final bool isCubic;

  EdgeSegment shift(Offset d) => isCubic
      ? EdgeSegment.cubic(p0 + d, c1 + d, c2 + d, p1 + d)
      : EdgeSegment.line(p0 + d, p1 + d);

  Offset get midpoint => isCubic
      ? p0 * 0.125 + c1 * 0.375 + c2 * 0.375 + p1 * 0.125
      : (p0 + p1) * 0.5;

  double get endAngle {
    final dx = isCubic ? p1.dx - c2.dx : p1.dx - p0.dx;
    final dy = isCubic ? p1.dy - c2.dy : p1.dy - p0.dy;
    if (dx.abs() > 1e-4 || dy.abs() > 1e-4) return math.atan2(dy, dx);
    final fx = p1.dx - p0.dx;
    final fy = p1.dy - p0.dy;
    return (fx.abs() > 1e-4 || fy.abs() > 1e-4) ? math.atan2(fy, fx) : 0.0;
  }
}

class PlacedSubgraph {
  const PlacedSubgraph({
    required this.rect,
    required this.title,
    required this.titleAt,
    required this.depth,
  });

  final Rect rect;
  final TextPainter title;
  final Offset titleAt;
  final int depth;
}

class PlacedFlowNode {
  const PlacedFlowNode({
    required this.node,
    required this.rect,
    required this.label,
    required this.labelAt,
  });

  final FlowNode node;
  final Rect rect;
  final TextPainter label;
  final Offset labelAt;
}

class PlacedFlowEdge {
  const PlacedFlowEdge({
    required this.edge,
    required this.segment,
    this.label,
    this.labelBg,
    this.labelAt,
  });

  final FlowEdge edge;
  final EdgeSegment segment;
  final TextPainter? label;
  final Rect? labelBg;
  final Offset? labelAt;
}

class FlowchartLayout {
  const FlowchartLayout({
    required this.size,
    required this.subgraphs,
    required this.nodes,
    required this.edges,
  });

  final Size size;
  final List<PlacedSubgraph> subgraphs;
  final List<PlacedFlowNode> nodes;
  final List<PlacedFlowEdge> edges;
}

/// Computes a deterministic, bounded 4-pass Sugiyama layout for [spec].
FlowchartLayout layoutFlowchart(
  FlowchartSpec spec, {
  required DiagramTextFactory makeText,
  required double textScale,
}) {
  final n = spec.nodes.length;
  final indexById = <String, int>{
    for (var i = 0; i < n; i++) spec.nodes[i].id: i,
  };

  final labelMaxWidth = math.max(180.0, 180.0 * textScale);
  final nodePainters = <TextPainter>[];
  final nodeSizes = <Size>[];

  for (final node in spec.nodes) {
    final tp = makeText(
      node.label,
      scale: 0.88,
      maxWidth: labelMaxWidth,
      maxLines: 3,
      align: TextAlign.center,
    );
    nodePainters.add(tp);
    nodeSizes.add(_nodeSize(node.shape, tp.size));
  }

  final edgePainters = <TextPainter?>[
    for (final e in spec.edges)
      e.label.isEmpty
          ? null
          : makeText(
              e.label,
              scale: 0.78,
              maxWidth: math.max(150.0, 150.0 * textScale),
              maxLines: 1,
              align: TextAlign.center,
            ),
  ];

  // Pass 1: Cycle breaking via deterministic DFS.
  final edgeCount = spec.edges.length;
  final edgeFrom = List<int>.filled(edgeCount, 0);
  final edgeTo = List<int>.filled(edgeCount, 0);
  final selfLoop = List<bool>.filled(edgeCount, false);
  final reversed = List<bool>.filled(edgeCount, false);
  final rawOut = List<List<int>>.generate(n, (_) => <int>[]);

  for (var i = 0; i < edgeCount; i++) {
    final u = indexById[spec.edges[i].from]!;
    final v = indexById[spec.edges[i].to]!;
    edgeFrom[i] = u;
    edgeTo[i] = v;
    if (u == v) {
      selfLoop[i] = true;
    } else {
      rawOut[u].add(i);
    }
  }

  final state = List<int>.filled(n, 0);
  void dfs(int u) {
    state[u] = 1;
    for (final ei in rawOut[u]) {
      final v = edgeTo[ei];
      if (state[v] == 1) {
        reversed[ei] = true;
      } else if (state[v] == 0) {
        dfs(v);
      }
    }
    state[u] = 2;
  }

  for (var i = 0; i < n; i++) {
    if (state[i] == 0) dfs(i);
  }

  // Build DAG adjacency (reversing back-edges logically).
  final dagOut = List<List<int>>.generate(n, (_) => <int>[]);
  final dagIn = List<List<int>>.generate(n, (_) => <int>[]);
  final inDeg = List<int>.filled(n, 0);

  for (var i = 0; i < edgeCount; i++) {
    if (selfLoop[i]) continue;
    final u = reversed[i] ? edgeTo[i] : edgeFrom[i];
    final v = reversed[i] ? edgeFrom[i] : edgeTo[i];
    dagOut[u].add(v);
    dagIn[v].add(u);
    inDeg[v]++;
  }

  // Pass 2: Layer assignment via topological longest path.
  final remIn = List<int>.of(inDeg);
  final queue = <int>[
    for (var i = 0; i < n; i++)
      if (remIn[i] == 0) i,
  ];
  final topo = <int>[];
  var head = 0;
  while (head < queue.length) {
    final u = queue[head++];
    topo.add(u);
    for (final v in dagOut[u]) {
      remIn[v]--;
      if (remIn[v] == 0) queue.add(v);
    }
  }
  // Defensive fallback if any node were somehow unvisited.
  if (topo.length < n) {
    final seen = topo.toSet();
    for (var i = 0; i < n; i++) {
      if (!seen.contains(i)) topo.add(i);
    }
  }

  final layer = List<int>.filled(n, 0);
  for (final u in topo) {
    for (final v in dagOut[u]) {
      if (layer[v] < layer[u] + 1) layer[v] = layer[u] + 1;
    }
  }
  // Pull pure sources closer to their shallowest child.
  for (var u = 0; u < n; u++) {
    if (inDeg[u] == 0 && dagOut[u].isNotEmpty) {
      var minChild = layer[dagOut[u].first];
      for (final v in dagOut[u]) {
        if (layer[v] < minChild) minChild = layer[v];
      }
      if (minChild > 0) layer[u] = minChild - 1;
    }
  }

  var maxLayer = 0;
  for (final l in layer) {
    if (l > maxLayer) maxLayer = l;
  }
  final layers = List<List<int>>.generate(maxLayer + 1, (_) => <int>[]);
  for (var i = 0; i < n; i++) {
    layers[layer[i]].add(i);
  }

  // Map each node to its innermost subgraph index for grouping tie-breaks.
  final nodeSubgraph = List<int>.filled(n, -1);
  for (var s = 0; s < spec.subgraphs.length; s++) {
    for (final id in spec.subgraphs[s].nodeIds) {
      final idx = indexById[id];
      if (idx != null) nodeSubgraph[idx] = s;
    }
  }

  // Pass 3: Crossing reduction via bounded barycenter sweeps.
  final order = List<int>.filled(n, 0);
  void refreshOrder() {
    for (final row in layers) {
      for (var pos = 0; pos < row.length; pos++) {
        order[row[pos]] = pos;
      }
    }
  }

  refreshOrder();
  const sweeps = 6;
  for (var sweep = 0; sweep < sweeps; sweep++) {
    final downward = sweep.isEven;
    if (downward) {
      for (var l = 1; l < layers.length; l++) {
        _sortLayerByBarycenter(layers[l], dagIn, layer, l - 1, order, nodeSubgraph);
        refreshOrder();
      }
    } else {
      for (var l = layers.length - 2; l >= 0; l--) {
        _sortLayerByBarycenter(layers[l], dagOut, layer, l + 1, order, nodeSubgraph);
        refreshOrder();
      }
    }
  }

  // Pass 4: Coordinate assignment.
  final isVertical = spec.direction == FlowDirection.td ||
      spec.direction == FlowDirection.tb ||
      spec.direction == FlowDirection.bt;
  final flipPrimary =
      spec.direction == FlowDirection.bt || spec.direction == FlowDirection.rl;

  double primaryExtent(int i) => isVertical ? nodeSizes[i].height : nodeSizes[i].width;
  double crossExtent(int i) => isVertical ? nodeSizes[i].width : nodeSizes[i].height;

  final layerDepth = List<double>.filled(layers.length, 0);
  for (var l = 0; l < layers.length; l++) {
    var d = 0.0;
    for (final u in layers[l]) {
      d = math.max(d, primaryExtent(u));
    }
    layerDepth[l] = d;
  }

  // Compute extra gap between consecutive layers when edge labels or subgraph headers intervene.
  final baseLayerGap = isVertical ? 48.0 : 58.0;
  final nodeGap = isVertical ? 32.0 : 28.0;
  final layerGaps = List<double>.filled(math.max(0, layers.length - 1), baseLayerGap);

  for (var i = 0; i < edgeCount; i++) {
    if (selfLoop[i] || reversed[i]) continue;
    final tp = edgePainters[i];
    if (tp == null) continue;
    final lu = layer[edgeFrom[i]];
    final lv = layer[edgeTo[i]];
    if (lv == lu + 1 && lu < layerGaps.length) {
      final needed = (isVertical ? tp.height : tp.width) + 28.0;
      layerGaps[lu] = math.max(layerGaps[lu], needed);
    }
  }

  // Subgraph start layer padding so titles do not overlap preceding layer.
  final sgStartLayer = <int>{};
  for (final sg in spec.subgraphs) {
    if (sg.nodeIds.isEmpty) continue;
    var minL = layers.length;
    for (final id in sg.nodeIds) {
      final idx = indexById[id];
      if (idx != null && layer[idx] < minL) minL = layer[idx];
    }
    if (minL > 0 && minL < layers.length) sgStartLayer.add(minL);
  }
  for (final startL in sgStartLayer) {
    layerGaps[startL - 1] = math.max(layerGaps[startL - 1], baseLayerGap + 24.0);
  }

  final uCenter = List<double>.filled(layers.length, 0);
  var cursorU = 0.0;
  for (var l = 0; l < layers.length; l++) {
    uCenter[l] = cursorU + layerDepth[l] / 2;
    cursorU += layerDepth[l];
    if (l < layerGaps.length) cursorU += layerGaps[l];
  }
  final totalPrimary = cursorU;

  // Initial cross-axis placement centered per layer.
  final vCenter = List<double>.filled(n, 0);
  var maxSpan = 0.0;
  final layerSpans = List<double>.filled(layers.length, 0);
  for (var l = 0; l < layers.length; l++) {
    final row = layers[l];
    var span = 0.0;
    for (var k = 0; k < row.length; k++) {
      if (k > 0) span += nodeGap;
      span += crossExtent(row[k]);
    }
    layerSpans[l] = span;
    maxSpan = math.max(maxSpan, span);
  }

  for (var l = 0; l < layers.length; l++) {
    final row = layers[l];
    var cursorV = (maxSpan - layerSpans[l]) / 2;
    for (final u in row) {
      final ext = crossExtent(u);
      vCenter[u] = cursorV + ext / 2;
      cursorV += ext + nodeGap;
    }
  }

  // Gentle 2-pass cross-axis alignment toward neighbor centers while enforcing nodeGap.
  for (var pass = 0; pass < 2; pass++) {
    for (var l = 1; l < layers.length; l++) {
      _alignLayerCross(layers[l], dagIn, vCenter, crossExtent, nodeGap);
    }
    for (var l = layers.length - 2; l >= 0; l--) {
      _alignLayerCross(layers[l], dagOut, vCenter, crossExtent, nodeGap);
    }
  }

  // Build node rectangles in screen coordinates.
  final nodeRects = List<Rect>.generate(n, (i) {
    final u = flipPrimary ? totalPrimary - uCenter[layer[i]] : uCenter[layer[i]];
    final v = vCenter[i];
    final center = isVertical ? Offset(v, u) : Offset(u, v);
    return Rect.fromCenter(center: center, width: nodeSizes[i].width, height: nodeSizes[i].height);
  });

  // Compute subgraph depths and bounding boxes bottom-up.
  final sgById = <String, int>{
    for (var i = 0; i < spec.subgraphs.length; i++) spec.subgraphs[i].id: i,
  };
  final sgDepth = List<int>.filled(spec.subgraphs.length, 0);
  for (var i = 0; i < spec.subgraphs.length; i++) {
    var d = 0;
    var p = spec.subgraphs[i].parentId;
    while (p != null && d < DiagramSpec.maxBlockDepth) {
      d++;
      final pi = sgById[p];
      p = pi == null ? null : spec.subgraphs[pi].parentId;
    }
    sgDepth[i] = d;
  }

  final sgTitlePainters = <TextPainter>[
    for (final sg in spec.subgraphs)
      makeText(
        sg.title,
        scale: 0.82,
        maxWidth: math.max(220.0, 220.0 * textScale),
        fontWeight: FontWeight.w600,
        maxLines: 1,
        align: TextAlign.left,
      ),
  ];

  // Process deepest subgraphs first so parent boxes enclose child boxes cleanly.
  final sgOrderDesc = List<int>.generate(spec.subgraphs.length, (i) => i)
    ..sort((a, b) => sgDepth[b].compareTo(sgDepth[a]));
  final sgRects = List<Rect?>.filled(spec.subgraphs.length, null);

  for (final s in sgOrderDesc) {
    final sg = spec.subgraphs[s];
    Rect? bounds;
    for (final id in sg.nodeIds) {
      final idx = indexById[id];
      if (idx == null) continue;
      bounds = bounds == null ? nodeRects[idx] : bounds.expandToInclude(nodeRects[idx]);
    }
    for (var c = 0; c < spec.subgraphs.length; c++) {
      if (spec.subgraphs[c].parentId == sg.id && sgRects[c] != null) {
        bounds = bounds == null ? sgRects[c]! : bounds.expandToInclude(sgRects[c]!);
      }
    }
    if (bounds == null) continue;
    final titleTp = sgTitlePainters[s];
    const padX = 16.0;
    const padBottom = 14.0;
    final padTop = titleTp.height + 16.0;
    var rect = Rect.fromLTRB(
      bounds.left - padX,
      bounds.top - padTop,
      bounds.right + padX,
      bounds.bottom + padBottom,
    );
    final minWidth = titleTp.width + 2 * padX;
    if (rect.width < minWidth) {
      final extra = (minWidth - rect.width) / 2;
      rect = Rect.fromLTRB(rect.left - extra, rect.top, rect.right + extra, rect.bottom);
    }
    sgRects[s] = rect;
  }

  // Count parallel edges between identical directed pairs to fan them slightly.
  final pairTotals = <(int, int), int>{};
  for (var i = 0; i < edgeCount; i++) {
    if (selfLoop[i]) continue;
    final key = (edgeFrom[i], edgeTo[i]);
    pairTotals[key] = (pairTotals[key] ?? 0) + 1;
  }
  final pairSeen = <(int, int), int>{};

  // Route edges.
  final rawEdges = <({
    FlowEdge edge,
    EdgeSegment segment,
    TextPainter? label,
    Rect? labelBg,
    Offset? labelAt,
  })>[];

  var backEdgeLane = 0;
  for (var i = 0; i < edgeCount; i++) {
    final u = edgeFrom[i];
    final v = edgeTo[i];
    final ru = nodeRects[u];
    final rv = nodeRects[v];
    final tp = edgePainters[i];

    EdgeSegment segment;
    if (selfLoop[i]) {
      final dy = math.min(10.0, ru.height * 0.22);
      final inset = spec.nodes[u].shape == FlowNodeShape.diamond ? 5.0 : 0.0;
      final p0 = Offset(ru.right - inset, ru.center.dy - dy);
      final p1 = Offset(ru.right - inset, ru.center.dy + dy);
      const loopW = 42.0;
      segment = EdgeSegment.cubic(
        p0,
        Offset(ru.right + loopW, p0.dy - 14.0),
        Offset(ru.right + loopW, p1.dy + 14.0),
        p1,
      );
    } else if (reversed[i] || layer[v] <= layer[u]) {
      final lane = backEdgeLane++;
      final loL = math.min(layer[u], layer[v]);
      final hiL = math.max(layer[u], layer[v]);
      if (isVertical) {
        var maxRight = math.max(ru.right, rv.right);
        for (var l = loL; l <= hiL; l++) {
          for (final w in layers[l]) {
            maxRight = math.max(maxRight, nodeRects[w].right);
          }
        }
        final outX = maxRight + 32.0 + lane * 20.0;
        final p0 = Offset(ru.right, ru.center.dy);
        final p1 = Offset(rv.right, rv.center.dy);
        segment = EdgeSegment.cubic(p0, Offset(outX, p0.dy), Offset(outX, p1.dy), p1);
      } else {
        var maxBottom = math.max(ru.bottom, rv.bottom);
        for (var l = loL; l <= hiL; l++) {
          for (final w in layers[l]) {
            maxBottom = math.max(maxBottom, nodeRects[w].bottom);
          }
        }
        final outY = maxBottom + 32.0 + lane * 20.0;
        final p0 = Offset(ru.center.dx, ru.bottom);
        final p1 = Offset(rv.center.dx, rv.bottom);
        segment = EdgeSegment.cubic(p0, Offset(p0.dx, outY), Offset(p1.dx, outY), p1);
      }
    } else {
      final key = (u, v);
      final total = pairTotals[key] ?? 1;
      final k = pairSeen[key] ?? 0;
      pairSeen[key] = k + 1;
      final fan = (k - (total - 1) / 2) * 18.0;

      if (isVertical) {
        final p0 = Offset(ru.center.dx, flipPrimary ? ru.top : ru.bottom);
        final p1 = Offset(rv.center.dx, flipPrimary ? rv.bottom : rv.top);
        var bend = fan;
        if (layer[v] > layer[u] + 1 && bend.abs() < 1) {
          bend = _longEdgeDetour(
            nodeRects,
            layers,
            layer[u] + 1,
            layer[v] - 1,
            math.min(p0.dx, p1.dx),
            math.max(p0.dx, p1.dx),
            true,
          );
        }
        if ((p0.dx - p1.dx).abs() < 1.0 && bend.abs() < 1.0) {
          segment = EdgeSegment.line(p0, p1);
        } else {
          final midY = (p0.dy + p1.dy) / 2;
          segment = EdgeSegment.cubic(
            p0,
            Offset(p0.dx + bend, midY),
            Offset(p1.dx + bend, midY),
            p1,
          );
        }
      } else {
        final p0 = Offset(flipPrimary ? ru.left : ru.right, ru.center.dy);
        final p1 = Offset(flipPrimary ? rv.right : rv.left, rv.center.dy);
        var bend = fan;
        if (layer[v] > layer[u] + 1 && bend.abs() < 1) {
          bend = _longEdgeDetour(
            nodeRects,
            layers,
            layer[u] + 1,
            layer[v] - 1,
            math.min(p0.dy, p1.dy),
            math.max(p0.dy, p1.dy),
            false,
          );
        }
        if ((p0.dy - p1.dy).abs() < 1.0 && bend.abs() < 1.0) {
          segment = EdgeSegment.line(p0, p1);
        } else {
          final midX = (p0.dx + p1.dx) / 2;
          segment = EdgeSegment.cubic(
            p0,
            Offset(midX, p0.dy + bend),
            Offset(midX, p1.dy + bend),
            p1,
          );
        }
      }
    }

    Rect? labelBg;
    Offset? labelAt;
    if (tp != null) {
      final mid = segment.midpoint;
      final bgW = tp.width + 10.0;
      final bgH = tp.height + 4.0;
      labelBg = Rect.fromCenter(center: mid, width: bgW, height: bgH);
      labelAt = Offset(mid.dx - tp.width / 2, mid.dy - tp.height / 2);
    }

    rawEdges.add((
      edge: spec.edges[i],
      segment: segment,
      label: tp,
      labelBg: labelBg,
      labelAt: labelAt,
    ));
  }

  // Compute global bounding box and normalize to positive coordinates with margin.
  var minX = double.infinity;
  var minY = double.infinity;
  var maxX = double.negativeInfinity;
  var maxY = double.negativeInfinity;

  void includeRect(Rect r) {
    minX = math.min(minX, r.left);
    minY = math.min(minY, r.top);
    maxX = math.max(maxX, r.right);
    maxY = math.max(maxY, r.bottom);
  }

  void includePoint(Offset p) {
    minX = math.min(minX, p.dx);
    minY = math.min(minY, p.dy);
    maxX = math.max(maxX, p.dx);
    maxY = math.max(maxY, p.dy);
  }

  for (final r in nodeRects) {
    includeRect(r);
  }
  for (final r in sgRects) {
    if (r != null) includeRect(r);
  }
  for (final e in rawEdges) {
    includePoint(e.segment.p0);
    includePoint(e.segment.p1);
    if (e.segment.isCubic) {
      includePoint(e.segment.c1);
      includePoint(e.segment.c2);
      includePoint(e.segment.midpoint);
    }
    if (e.labelBg != null) includeRect(e.labelBg!);
  }

  const outerPad = 16.0;
  final shift = Offset(outerPad - minX, outerPad - minY);
  final totalWidth = math.max(1.0, (maxX - minX) + 2 * outerPad);
  final totalHeight = math.max(1.0, (maxY - minY) + 2 * outerPad);

  final placedSubgraphs = <PlacedSubgraph>[];
  final sgOrderAsc = List<int>.generate(spec.subgraphs.length, (i) => i)
    ..sort((a, b) => sgDepth[a].compareTo(sgDepth[b]));
  for (final s in sgOrderAsc) {
    final rect = sgRects[s];
    if (rect == null) continue;
    final shifted = rect.shift(shift);
    placedSubgraphs.add(
      PlacedSubgraph(
        rect: shifted,
        title: sgTitlePainters[s],
        titleAt: Offset(shifted.left + 12.0, shifted.top + 6.0),
        depth: sgDepth[s],
      ),
    );
  }

  final placedNodes = <PlacedFlowNode>[
    for (var i = 0; i < n; i++)
      () {
        final rect = nodeRects[i].shift(shift);
        final tp = nodePainters[i];
        final yOffset = spec.nodes[i].shape == FlowNodeShape.cylinder ? 4.0 : 0.0;
        return PlacedFlowNode(
          node: spec.nodes[i],
          rect: rect,
          label: tp,
          labelAt: Offset(
            rect.center.dx - tp.width / 2,
            rect.center.dy - tp.height / 2 + yOffset,
          ),
        );
      }(),
  ];

  final placedEdges = <PlacedFlowEdge>[
    for (final e in rawEdges)
      PlacedFlowEdge(
        edge: e.edge,
        segment: e.segment.shift(shift),
        label: e.label,
        labelBg: e.labelBg?.shift(shift),
        labelAt: e.labelAt == null ? null : e.labelAt! + shift,
      ),
  ];

  return FlowchartLayout(
    size: Size(totalWidth, totalHeight),
    subgraphs: placedSubgraphs,
    nodes: placedNodes,
    edges: placedEdges,
  );
}

Size _nodeSize(FlowNodeShape shape, Size textSize) {
  final tw = textSize.width;
  final th = textSize.height;
  return switch (shape) {
    FlowNodeShape.rectangle || FlowNodeShape.rounded =>
      Size(math.max(64.0, tw + 28.0), math.max(36.0, th + 18.0)),
    FlowNodeShape.stadium =>
      Size(math.max(72.0, tw + 36.0), math.max(36.0, th + 18.0)),
    FlowNodeShape.cylinder =>
      Size(math.max(72.0, tw + 28.0), math.max(48.0, th + 28.0)),
    FlowNodeShape.diamond => Size(
        math.max(74.0, (tw + 14.0) * 1.5 + (th + 12.0) * 0.9),
        math.max(54.0, (th + 12.0) * 1.5 + (tw + 14.0) * 0.35),
      ),
    FlowNodeShape.circle => () {
        final d = math.max(48.0, math.sqrt(math.pow(tw + 16.0, 2) + math.pow(th + 16.0, 2)) + 6.0);
        return Size(d, d);
      }(),
  };
}

void _sortLayerByBarycenter(
  List<int> row,
  List<List<int>> adj,
  List<int> layer,
  int refLayer,
  List<int> order,
  List<int> nodeSubgraph,
) {
  if (row.length <= 1) return;
  final scores = <int, double>{};
  for (final u in row) {
    var sum = 0.0;
    var count = 0;
    for (final v in adj[u]) {
      if (layer[v] == refLayer) {
        sum += order[v];
        count++;
      }
    }
    scores[u] = count > 0 ? sum / count : order[u].toDouble();
  }
  row.sort((a, b) {
    final cmp = scores[a]!.compareTo(scores[b]!);
    if (cmp != 0) return cmp;
    final sgCmp = nodeSubgraph[a].compareTo(nodeSubgraph[b]);
    if (sgCmp != 0) return sgCmp;
    return order[a].compareTo(order[b]);
  });
}

void _alignLayerCross(
  List<int> row,
  List<List<int>> adj,
  List<double> vCenter,
  double Function(int) crossExtent,
  double nodeGap,
) {
  if (row.isEmpty) return;
  final target = List<double>.filled(row.length, 0);
  for (var k = 0; k < row.length; k++) {
    final u = row[k];
    var sum = 0.0;
    var count = 0;
    for (final nb in adj[u]) {
      sum += vCenter[nb];
      count++;
    }
    target[k] = count > 0 ? (vCenter[u] + sum / count) / 2 : vCenter[u];
  }
  // Enforce non-overlap left-to-right.
  for (var k = 1; k < row.length; k++) {
    final minAllowed =
        target[k - 1] + (crossExtent(row[k - 1]) + crossExtent(row[k])) / 2 + nodeGap;
    if (target[k] < minAllowed) target[k] = minAllowed;
  }
  for (var k = 0; k < row.length; k++) {
    vCenter[row[k]] = target[k];
  }
}

double _longEdgeDetour(
  List<Rect> nodeRects,
  List<List<int>> layers,
  int fromL,
  int toL,
  double bandLo,
  double bandHi,
  bool isVertical,
) {
  var obstructed = false;
  var maxSide = bandHi;
  for (var l = fromL; l <= toL; l++) {
    for (final w in layers[l]) {
      final r = nodeRects[w];
      final lo = isVertical ? r.left : r.top;
      final hi = isVertical ? r.right : r.bottom;
      if (hi >= bandLo - 6.0 && lo <= bandHi + 6.0) {
        obstructed = true;
        maxSide = math.max(maxSide, hi);
      }
    }
  }
  if (!obstructed) return 0.0;
  return (maxSide - bandLo) + 26.0;
}

// ---------------------------------------------------------------------------
// SequenceDiagram layout
// ---------------------------------------------------------------------------

class PlacedParticipant {
  const PlacedParticipant({
    required this.participant,
    required this.x,
    required this.headerRect,
    required this.lifelineTop,
    required this.lifelineBottom,
    required this.label,
    required this.labelAt,
  });

  final SequenceParticipant participant;
  final double x;
  final Rect headerRect;
  final double lifelineTop;
  final double lifelineBottom;
  final TextPainter label;
  final Offset labelAt;
}

class PlacedActivation {
  const PlacedActivation(this.rect);

  final Rect rect;
}

class PlacedBlockDivider {
  const PlacedBlockDivider({
    required this.y,
    this.label,
    this.labelAt,
  });

  final double y;
  final TextPainter? label;
  final Offset? labelAt;
}

class PlacedSequenceBlock {
  const PlacedSequenceBlock({
    required this.kind,
    required this.rect,
    required this.tagRect,
    required this.tagLabel,
    required this.tagLabelAt,
    required this.dividers,
    this.conditionLabel,
    this.conditionLabelAt,
  });

  final SequenceBlockKind kind;
  final Rect rect;
  final Rect tagRect;
  final TextPainter tagLabel;
  final Offset tagLabelAt;
  final TextPainter? conditionLabel;
  final Offset? conditionLabelAt;
  final List<PlacedBlockDivider> dividers;
}

class PlacedSequenceMessage {
  const PlacedSequenceMessage({
    required this.message,
    required this.isSelf,
    required this.y,
    required this.xFrom,
    required this.xTo,
    required this.selfLoopWidth,
    required this.selfLoopHeight,
    this.label,
    this.labelAt,
  });

  final SequenceMessage message;
  final bool isSelf;
  final double y;
  final double xFrom;
  final double xTo;
  final double selfLoopWidth;
  final double selfLoopHeight;
  final TextPainter? label;
  final Offset? labelAt;
}

class PlacedSequenceNote {
  const PlacedSequenceNote({
    required this.rect,
    required this.text,
    required this.textAt,
  });

  final Rect rect;
  final TextPainter text;
  final Offset textAt;
}

class SequenceLayout {
  const SequenceLayout({
    required this.size,
    required this.participants,
    required this.activations,
    required this.blocks,
    required this.messages,
    required this.notes,
  });

  final Size size;
  final List<PlacedParticipant> participants;
  final List<PlacedActivation> activations;
  final List<PlacedSequenceBlock> blocks;
  final List<PlacedSequenceMessage> messages;
  final List<PlacedSequenceNote> notes;
}

/// Computes a deterministic layout for a Mermaid `sequenceDiagram`.
SequenceLayout layoutSequence(
  SequenceSpec spec, {
  required DiagramTextFactory makeText,
  required double textScale,
}) {
  final pCount = spec.participants.length;
  final pIndex = <String, int>{
    for (var i = 0; i < pCount; i++) spec.participants[i].id: i,
  };

  final headerMaxW = math.max(140.0, 140.0 * textScale);
  final pLabels = <TextPainter>[];
  final pBoxSizes = <Size>[];
  var maxHeaderH = 0.0;

  for (final p in spec.participants) {
    final tp = makeText(
      p.label,
      scale: 0.86,
      maxWidth: headerMaxW,
      fontWeight: FontWeight.w600,
      maxLines: 2,
      align: TextAlign.center,
    );
    pLabels.add(tp);
    final sz = p.isActor
        ? Size(math.max(64.0, tp.width + 16.0), math.max(54.0, 32.0 + tp.height + 6.0))
        : Size(math.max(76.0, tp.width + 24.0), math.max(34.0, tp.height + 16.0));
    pBoxSizes.add(sz);
    maxHeaderH = math.max(maxHeaderH, sz.height);
  }

  // Pre-measure message labels to expand adjacent participant gaps cleanly.
  final msgLabelMaxW = math.max(180.0, 180.0 * textScale);
  final msgPainters = <SequenceMessage, TextPainter>{};
  final notePainters = <SequenceNote, TextPainter>{};
  final noteMaxW = math.max(180.0, 180.0 * textScale);

  final gaps = List<double>.generate(
    math.max(0, pCount - 1),
    (i) => math.max(116.0, (pBoxSizes[i].width + pBoxSizes[i + 1].width) / 2 + 28.0),
  );

  void measureItems(List<SequenceItem> items) {
    for (final item in items) {
      switch (item) {
        case SequenceMessage():
          if (item.label.isNotEmpty) {
            final tp = makeText(
              item.label,
              scale: 0.80,
              maxWidth: msgLabelMaxW,
              maxLines: 2,
              align: TextAlign.center,
            );
            msgPainters[item] = tp;
            final a = pIndex[item.from]!;
            final b = pIndex[item.to]!;
            if (a != b) {
              final lo = math.min(a, b);
              final hi = math.max(a, b);
              final needed = tp.width + 32.0;
              var current = 0.0;
              for (var k = lo; k < hi; k++) {
                current += gaps[k];
              }
              if (needed > current) {
                final extra = (needed - current) / (hi - lo);
                for (var k = lo; k < hi; k++) {
                  gaps[k] += extra;
                }
              }
            } else if (a < gaps.length) {
              final needed = 36.0 + 8.0 + tp.width + 24.0;
              if (needed > gaps[a]) gaps[a] = needed;
            }
          }
        case SequenceNote():
          notePainters[item] = makeText(
            item.text,
            scale: 0.78,
            maxWidth: noteMaxW,
            maxLines: 4,
            align: TextAlign.left,
          );
        case SequenceBlock():
          for (final b in item.branches) {
            measureItems(b.items);
          }
        case SequenceActivation():
          break;
      }
    }
  }

  measureItems(spec.items);

  // Assign provisional X centers for participants.
  final px = List<double>.filled(pCount, 0);
  var curX = pBoxSizes.first.width / 2;
  for (var i = 0; i < pCount; i++) {
    px[i] = curX;
    if (i < gaps.length) curX += gaps[i];
  }

  final leftBoundBase = px.first - pBoxSizes.first.width / 2;
  final rightBoundBase = px.last + pBoxSizes.last.width / 2;

  // Walk items top-to-bottom.
  final openBars = List<List<double>>.generate(pCount, (_) => <double>[]);
  final rawActivations = <Rect>[];
  final rawMessages = <PlacedSequenceMessage>[];
  final rawNotes = <PlacedSequenceNote>[];
  final rawBlocks = <PlacedSequenceBlock>[];

  const barWidth = 10.0;
  var y = maxHeaderH + 22.0;

  double barCenterX(int p, int depth) => px[p] + math.max(0, depth - 1) * 4.0;

  void emitActivation(int p, int depth, double yStart, double yEnd) {
    final cx = barCenterX(p, depth);
    rawActivations.add(
      Rect.fromLTRB(cx - barWidth / 2, yStart, cx + barWidth / 2, math.max(yEnd, yStart + 12.0)),
    );
  }

  void walk(List<SequenceItem> items, int depth) {
    for (final item in items) {
      switch (item) {
        case SequenceActivation():
          final p = pIndex[item.participantId]!;
          if (item.activate) {
            openBars[p].add(y);
          } else if (openBars[p].isNotEmpty) {
            final d = openBars[p].length;
            final startY = openBars[p].removeLast();
            emitActivation(p, d, startY, y);
          }
        case SequenceMessage():
          final a = pIndex[item.from]!;
          final b = pIndex[item.to]!;
          final tp = msgPainters[item];
          if (a == b) {
            const loopW = 36.0;
            final loopH = math.max(24.0, (tp?.height ?? 0) + 8.0);
            final startX = openBars[a].isNotEmpty
                ? barCenterX(a, openBars[a].length) + barWidth / 2
                : px[a];
            final arrowY = y + 6.0;
            if (item.activateTarget) openBars[a].add(arrowY);
            final labelAt = tp == null
                ? null
                : Offset(startX + loopW + 8.0, arrowY + (loopH - tp.height) / 2);
            rawMessages.add(
              PlacedSequenceMessage(
                message: item,
                isSelf: true,
                y: arrowY,
                xFrom: startX,
                xTo: startX,
                selfLoopWidth: loopW,
                selfLoopHeight: loopH,
                label: tp,
                labelAt: labelAt,
              ),
            );
            y = arrowY + loopH + 16.0;
            if (item.deactivateSource && openBars[a].isNotEmpty) {
              final d = openBars[a].length;
              final startY = openBars[a].removeLast();
              emitActivation(a, d, startY, arrowY + loopH);
            }
          } else {
            final labelH = tp == null ? 0.0 : tp.height + 5.0;
            final arrowY = y + math.max(10.0, labelH);
            if (item.activateTarget) openBars[b].add(arrowY);
            final dir = b > a ? 1.0 : -1.0;
            final xFrom = openBars[a].isNotEmpty
                ? barCenterX(a, openBars[a].length) + dir * barWidth / 2
                : px[a];
            final xTo = openBars[b].isNotEmpty
                ? barCenterX(b, openBars[b].length) - dir * barWidth / 2
                : px[b];
            final midX = (xFrom + xTo) / 2;
            final labelAt = tp == null ? null : Offset(midX - tp.width / 2, arrowY - tp.height - 5.0);
            rawMessages.add(
              PlacedSequenceMessage(
                message: item,
                isSelf: false,
                y: arrowY,
                xFrom: xFrom,
                xTo: xTo,
                selfLoopWidth: 0,
                selfLoopHeight: 0,
                label: tp,
                labelAt: labelAt,
              ),
            );
            if (item.deactivateSource && openBars[a].isNotEmpty) {
              final d = openBars[a].length;
              final startY = openBars[a].removeLast();
              emitActivation(a, d, startY, arrowY);
            }
            y = arrowY + 20.0;
          }
        case SequenceNote():
          final tp = notePainters[item]!;
          final w = math.max(64.0, tp.width + 22.0);
          final h = math.max(28.0, tp.height + 14.0);
          Rect rect;
          switch (item.position) {
            case SequenceNotePosition.leftOf:
              final p = pIndex[item.participants.first]!;
              rect = Rect.fromLTWH(px[p] - 14.0 - w, y, w, h);
            case SequenceNotePosition.rightOf:
              final p = pIndex[item.participants.first]!;
              rect = Rect.fromLTWH(px[p] + 14.0, y, w, h);
            case SequenceNotePosition.over:
              if (item.participants.length == 2) {
                final a = pIndex[item.participants[0]]!;
                final b = pIndex[item.participants[1]]!;
                final lo = math.min(px[a], px[b]) - 24.0;
                final hi = math.max(px[a], px[b]) + 24.0;
                final spanW = math.max(w, hi - lo);
                final mid = (lo + hi) / 2;
                rect = Rect.fromLTWH(mid - spanW / 2, y, spanW, h);
              } else {
                final p = pIndex[item.participants.first]!;
                rect = Rect.fromLTWH(px[p] - w / 2, y, w, h);
              }
          }
          rawNotes.add(
            PlacedSequenceNote(
              rect: rect,
              text: tp,
              textAt: Offset(rect.left + 9.0, rect.top + (rect.height - tp.height) / 2),
            ),
          );
          y += h + 14.0;
        case SequenceBlock():
          final topY = y;
          final tagText = item.kind.name;
          final tagTp = makeText(
            tagText,
            scale: 0.74,
            maxWidth: 80.0,
            fontWeight: FontWeight.w700,
            maxLines: 1,
            align: TextAlign.left,
          );
          final tagW = tagTp.width + 22.0;
          final tagH = math.max(20.0, tagTp.height + 6.0);
          final firstLabel = item.branches.first.label;
          final condTp = firstLabel.isEmpty
              ? null
              : makeText(
                  '[$firstLabel]',
                  scale: 0.76,
                  maxWidth: math.max(200.0, rightBoundBase - leftBoundBase),
                  fontWeight: FontWeight.w600,
                  maxLines: 1,
                  align: TextAlign.left,
                );
          final inset = depth * 8.0;
          final frameLeft = leftBoundBase - 14.0 + inset;
          final frameRight = math.max(
            frameLeft + tagW + (condTp?.width ?? 0) + 28.0,
            rightBoundBase + 14.0 - inset,
          );
          final tagRect = Rect.fromLTWH(frameLeft, topY, tagW, tagH);
          y = topY + tagH + 10.0;

          final dividers = <PlacedBlockDivider>[];
          for (var bi = 0; bi < item.branches.length; bi++) {
            final branch = item.branches[bi];
            if (bi > 0) {
              final divY = y;
              final elseTp = branch.label.isEmpty
                  ? null
                  : makeText(
                      '[${branch.label}]',
                      scale: 0.76,
                      maxWidth: math.max(160.0, frameRight - frameLeft - 24.0),
                      fontWeight: FontWeight.w600,
                      maxLines: 1,
                      align: TextAlign.left,
                    );
              dividers.add(
                PlacedBlockDivider(
                  y: divY,
                  label: elseTp,
                  labelAt: elseTp == null ? null : Offset(frameLeft + 10.0, divY + 4.0),
                ),
              );
              y = divY + (elseTp == null ? 10.0 : elseTp.height + 12.0);
            }
            final before = y;
            walk(branch.items, depth + 1);
            if (y == before) y += 16.0;
          }

          final bottomY = y + 6.0;
          rawBlocks.add(
            PlacedSequenceBlock(
              kind: item.kind,
              rect: Rect.fromLTRB(frameLeft, topY, frameRight, bottomY),
              tagRect: tagRect,
              tagLabel: tagTp,
              tagLabelAt: Offset(tagRect.left + 8.0, tagRect.top + (tagH - tagTp.height) / 2),
              conditionLabel: condTp,
              conditionLabelAt: condTp == null
                  ? null
                  : Offset(tagRect.right + 8.0, topY + (tagH - condTp.height) / 2),
              dividers: dividers,
            ),
          );
          y = bottomY + 12.0;
      }
    }
  }

  walk(spec.items, 0);

  final lifelineBottom = math.max(maxHeaderH + 44.0, y + 6.0);
  // Close any activation bars left open.
  for (var p = 0; p < pCount; p++) {
    while (openBars[p].isNotEmpty) {
      final d = openBars[p].length;
      final startY = openBars[p].removeLast();
      emitActivation(p, d, startY, lifelineBottom - 6.0);
    }
  }

  // Compute horizontal bounds across headers, notes, blocks, self-messages.
  var minX = leftBoundBase;
  var maxX = rightBoundBase;
  for (final n in rawNotes) {
    minX = math.min(minX, n.rect.left);
    maxX = math.max(maxX, n.rect.right);
  }
  for (final b in rawBlocks) {
    minX = math.min(minX, b.rect.left);
    maxX = math.max(maxX, b.rect.right);
  }
  for (final m in rawMessages) {
    if (m.isSelf) {
      maxX = math.max(maxX, m.xFrom + m.selfLoopWidth + 6.0);
    }
    if (m.label != null && m.labelAt != null) {
      minX = math.min(minX, m.labelAt!.dx);
      maxX = math.max(maxX, m.labelAt!.dx + m.label!.width);
    }
  }

  const outerPad = 16.0;
  final dx = outerPad - minX;
  const dy = outerPad;
  final shift = Offset(dx, dy);
  final totalWidth = math.max(1.0, (maxX - minX) + 2 * outerPad);
  final totalHeight = math.max(1.0, lifelineBottom + 2 * outerPad);

  final placedParticipants = <PlacedParticipant>[
    for (var i = 0; i < pCount; i++)
      () {
        final sz = pBoxSizes[i];
        final cx = px[i] + dx;
        final top = dy + (maxHeaderH - sz.height);
        final headerRect = Rect.fromLTWH(cx - sz.width / 2, top, sz.width, sz.height);
        final tp = pLabels[i];
        final labelAt = spec.participants[i].isActor
            ? Offset(cx - tp.width / 2, headerRect.bottom - tp.height - 2.0)
            : Offset(cx - tp.width / 2, headerRect.center.dy - tp.height / 2);
        return PlacedParticipant(
          participant: spec.participants[i],
          x: cx,
          headerRect: headerRect,
          lifelineTop: dy + maxHeaderH,
          lifelineBottom: dy + lifelineBottom,
          label: tp,
          labelAt: labelAt,
        );
      }(),
  ];

  final placedActivations = [for (final r in rawActivations) PlacedActivation(r.shift(shift))];

  final placedBlocks = [
    for (final b in rawBlocks)
      PlacedSequenceBlock(
        kind: b.kind,
        rect: b.rect.shift(shift),
        tagRect: b.tagRect.shift(shift),
        tagLabel: b.tagLabel,
        tagLabelAt: b.tagLabelAt + shift,
        conditionLabel: b.conditionLabel,
        conditionLabelAt: b.conditionLabelAt == null ? null : b.conditionLabelAt! + shift,
        dividers: [
          for (final d in b.dividers)
            PlacedBlockDivider(
              y: d.y + dy,
              label: d.label,
              labelAt: d.labelAt == null ? null : d.labelAt! + shift,
            ),
        ],
      ),
  ];

  final placedMessages = [
    for (final m in rawMessages)
      PlacedSequenceMessage(
        message: m.message,
        isSelf: m.isSelf,
        y: m.y + dy,
        xFrom: m.xFrom + dx,
        xTo: m.xTo + dx,
        selfLoopWidth: m.selfLoopWidth,
        selfLoopHeight: m.selfLoopHeight,
        label: m.label,
        labelAt: m.labelAt == null ? null : m.labelAt! + shift,
      ),
  ];

  final placedNotes = [
    for (final n in rawNotes)
      PlacedSequenceNote(
        rect: n.rect.shift(shift),
        text: n.text,
        textAt: n.textAt + shift,
      ),
  ];

  return SequenceLayout(
    size: Size(totalWidth, totalHeight),
    participants: placedParticipants,
    activations: placedActivations,
    blocks: placedBlocks,
    messages: placedMessages,
    notes: placedNotes,
  );
}
