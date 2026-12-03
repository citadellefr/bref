import 'spec.dart';

/// Parses [source] into a [DiagramSpec], returning `null` on any invalid,
/// unsupported, or out-of-bounds input. Never throws.
DiagramSpec? parseDiagram(String source) {
  if (source.isEmpty || source.length > DiagramSpec.maxSourceLength) return null;

  final lines = _splitLines(source);
  if (lines.length > DiagramSpec.maxLines) return null;

  var firstIdx = -1;
  var headerRaw = '';
  for (var i = 0; i < lines.length; i++) {
    final cleaned = _stripComment(lines[i]).trim();
    if (cleaned.isEmpty) continue;
    firstIdx = i;
    headerRaw = cleaned;
    break;
  }
  if (firstIdx < 0) return null;

  if (headerRaw == 'sequenceDiagram') {
    return _parseSequence(lines, firstIdx + 1);
  }

  final headerParts = _splitStatements(headerRaw);
  if (headerParts.isEmpty) return null;
  final dir = _parseFlowHeader(headerParts.first);
  if (dir != null) {
    final extra = headerParts.length > 1 ? headerParts.sublist(1) : const <String>[];
    return _parseFlowchart(dir, extra, lines, firstIdx + 1);
  }

  return null;
}

List<String> _splitLines(String source) {
  final result = <String>[];
  var start = 0;
  for (var i = 0; i < source.length; i++) {
    final c = source.codeUnitAt(i);
    if (c == 0x0A) {
      final end = i > start && source.codeUnitAt(i - 1) == 0x0D ? i - 1 : i;
      result.add(source.substring(start, end));
      start = i + 1;
      if (result.length > DiagramSpec.maxLines) return result;
    } else if (c == 0x0D) {
      if (i + 1 < source.length && source.codeUnitAt(i + 1) == 0x0A) continue;
      result.add(source.substring(start, i));
      start = i + 1;
      if (result.length > DiagramSpec.maxLines) return result;
    }
  }
  result.add(source.substring(start));
  return result;
}

/// Strips a `%% ...` comment outside double-quoted strings.
String _stripComment(String line) {
  var inQuote = false;
  for (var i = 0; i < line.length; i++) {
    final c = line.codeUnitAt(i);
    if (inQuote) {
      if (c == 0x5C && i + 1 < line.length) {
        i++;
      } else if (c == 0x22) {
        inQuote = false;
      }
      continue;
    }
    if (c == 0x22) {
      inQuote = true;
    } else if (c == 0x25 && i + 1 < line.length && line.codeUnitAt(i + 1) == 0x25) {
      return line.substring(0, i);
    }
  }
  return line;
}

/// Splits a flowchart line on `;` outside quotes and node delimiters.
List<String> _splitStatements(String line) {
  final parts = <String>[];
  var start = 0;
  var inQuote = false;
  var bracketDepth = 0;
  var parenDepth = 0;
  var braceDepth = 0;
  for (var i = 0; i < line.length; i++) {
    final c = line.codeUnitAt(i);
    if (inQuote) {
      if (c == 0x5C && i + 1 < line.length) {
        i++;
      } else if (c == 0x22) {
        inQuote = false;
      }
      continue;
    }
    switch (c) {
      case 0x22:
        inQuote = true;
      case 0x5B:
        bracketDepth++;
      case 0x5D:
        if (bracketDepth > 0) bracketDepth--;
      case 0x28:
        parenDepth++;
      case 0x29:
        if (parenDepth > 0) parenDepth--;
      case 0x7B:
        braceDepth++;
      case 0x7D:
        if (braceDepth > 0) braceDepth--;
      case 0x3B:
        if (bracketDepth == 0 && parenDepth == 0 && braceDepth == 0) {
          final seg = line.substring(start, i).trim();
          if (seg.isNotEmpty) parts.add(seg);
          start = i + 1;
        }
    }
  }
  final tail = line.substring(start).trim();
  if (tail.isNotEmpty) parts.add(tail);
  return parts;
}

FlowDirection? _parseFlowHeader(String header) {
  final tokens = _splitWhitespace(header);
  if (tokens.isEmpty) return null;
  if (tokens.first != 'flowchart' && tokens.first != 'graph') return null;
  if (tokens.length == 1) return FlowDirection.td;
  if (tokens.length > 2) return null;
  return switch (tokens[1]) {
    'TD' => FlowDirection.td,
    'TB' => FlowDirection.tb,
    'LR' => FlowDirection.lr,
    'BT' => FlowDirection.bt,
    'RL' => FlowDirection.rl,
    _ => null,
  };
}

List<String> _splitWhitespace(String s) {
  final out = <String>[];
  var start = -1;
  for (var i = 0; i < s.length; i++) {
    final ws = _isSpace(s.codeUnitAt(i));
    if (!ws && start < 0) {
      start = i;
    } else if (ws && start >= 0) {
      out.add(s.substring(start, i));
      start = -1;
    }
  }
  if (start >= 0) out.add(s.substring(start));
  return out;
}

bool _isSpace(int c) => c == 0x20 || c == 0x09;

bool _isIdStart(int c) =>
    (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || (c >= 0x30 && c <= 0x39) || c == 0x5F;

bool _isValidId(String s) {
  if (s.isEmpty || s.length > DiagramSpec.maxIdLength) return false;
  if (!_isIdStart(s.codeUnitAt(0))) return false;
  for (var i = 1; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (_isIdStart(c)) continue;
    if (c == 0x2D && i + 1 < s.length && _isIdStart(s.codeUnitAt(i + 1))) continue;
    return false;
  }
  return true;
}

String? _unquote(String s) {
  if (s.length < 2 || !s.startsWith('"') || !s.endsWith('"')) return null;
  final buf = StringBuffer();
  for (var i = 1; i < s.length - 1; i++) {
    final c = s.codeUnitAt(i);
    if (c == 0x5C && i + 1 < s.length - 1) {
      final next = s.codeUnitAt(i + 1);
      if (next == 0x22 || next == 0x5C) {
        buf.writeCharCode(next);
        i++;
        continue;
      }
    } else if (c == 0x22) {
      return null;
    }
    buf.writeCharCode(c);
  }
  return buf.toString();
}

// ---------------------------------------------------------------------------
// Flowchart parser
// ---------------------------------------------------------------------------

class _NodeBuilder {
  _NodeBuilder(this.id, this.label, this.shape);

  final String id;
  String label;
  FlowNodeShape shape;
}

class _SubgraphBuilder {
  _SubgraphBuilder({required this.id, required this.title, this.parentId});

  final String id;
  final String title;
  final String? parentId;
  final nodeIds = <String>[];
  final _seen = <String>{};

  void addNode(String nodeId) {
    if (_seen.add(nodeId)) nodeIds.add(nodeId);
  }
}

FlowchartSpec? _parseFlowchart(
  FlowDirection direction,
  List<String> extraStatements,
  List<String> lines,
  int startLine,
) {
  final nodes = <_NodeBuilder>[];
  final nodeById = <String, _NodeBuilder>{};
  final edges = <FlowEdge>[];
  final subgraphs = <_SubgraphBuilder>[];
  final openSubgraphs = <_SubgraphBuilder>[];
  final usedSubgraphIds = <String>{};

  bool ensureNode(String id, String? label, FlowNodeShape? shape) {
    final existing = nodeById[id];
    if (existing != null) {
      if (label != null && shape != null) {
        existing.label = label;
        existing.shape = shape;
      }
    } else {
      if (nodes.length >= DiagramSpec.maxFlowNodes) return false;
      final created = _NodeBuilder(id, label ?? id, shape ?? FlowNodeShape.rectangle);
      nodes.add(created);
      nodeById[id] = created;
    }
    for (final sg in openSubgraphs) {
      sg.addNode(id);
    }
    return true;
  }

  bool handleStatement(String stmt) {
    if (stmt == 'end') {
      if (openSubgraphs.isEmpty) return false;
      openSubgraphs.removeLast();
      return true;
    }

    if (stmt == 'subgraph' ||
        stmt.startsWith('subgraph ') ||
        stmt.startsWith('subgraph\t')) {
      if (subgraphs.length >= DiagramSpec.maxSubgraphs) return false;
      if (openSubgraphs.length >= DiagramSpec.maxBlockDepth) return false;
      final rest = stmt.length > 8 ? stmt.substring(8).trim() : '';
      if (rest.isEmpty) return false;
      final parsed = _parseSubgraphHeader(rest, subgraphs.length);
      if (parsed == null) return false;
      var sgId = parsed.id;
      if (!usedSubgraphIds.add(sgId)) {
        sgId = '_sg${subgraphs.length}';
        usedSubgraphIds.add(sgId);
      }
      final sg = _SubgraphBuilder(
        id: sgId,
        title: parsed.title,
        parentId: openSubgraphs.isEmpty ? null : openSubgraphs.last.id,
      );
      subgraphs.add(sg);
      openSubgraphs.add(sg);
      return true;
    }

    final scanner = _FlowScanner(stmt);
    final first = scanner.readNode();
    if (first == null) return false;
    if (!ensureNode(first.id, first.label, first.shape)) return false;

    var prevId = first.id;
    while (true) {
      scanner.skipSpaces();
      if (scanner.eof) break;

      final edge = scanner.readEdge();
      if (edge == null) return false;

      scanner.skipSpaces();
      final next = scanner.readNode();
      if (next == null) return false;
      if (!ensureNode(next.id, next.label, next.shape)) return false;

      if (edges.length >= DiagramSpec.maxFlowEdges) return false;
      edges.add(
        FlowEdge(
          from: prevId,
          to: next.id,
          style: edge.style,
          hasArrow: edge.hasArrow,
          label: edge.label,
        ),
      );
      prevId = next.id;
    }
    return true;
  }

  for (final stmt in extraStatements) {
    if (!handleStatement(stmt)) return null;
  }

  for (var i = startLine; i < lines.length; i++) {
    final cleaned = _stripComment(lines[i]).trim();
    if (cleaned.isEmpty) continue;
    for (final stmt in _splitStatements(cleaned)) {
      if (!handleStatement(stmt)) return null;
    }
  }

  if (openSubgraphs.isNotEmpty || nodes.isEmpty) return null;

  return FlowchartSpec(
    direction: direction,
    nodes: [for (final n in nodes) FlowNode(id: n.id, label: n.label, shape: n.shape)],
    edges: edges,
    subgraphs: [
      for (final sg in subgraphs)
        FlowSubgraph(
          id: sg.id,
          title: sg.title,
          nodeIds: sg.nodeIds,
          parentId: sg.parentId,
        ),
    ],
  );
}

({String id, String title})? _parseSubgraphHeader(String rest, int index) {
  if (rest.startsWith('"')) {
    final title = _unquote(rest);
    if (title == null || title.isEmpty || title.length > DiagramSpec.maxLabelLength) return null;
    return (id: '_sg$index', title: title);
  }

  final openBracket = rest.indexOf('[');
  if (openBracket > 0) {
    if (!rest.endsWith(']')) return null;
    final id = rest.substring(0, openBracket).trim();
    if (!_isValidId(id)) return null;
    var rawTitle = rest.substring(openBracket + 1, rest.length - 1).trim();
    if (rawTitle.startsWith('"')) {
      final unquoted = _unquote(rawTitle);
      if (unquoted == null) return null;
      rawTitle = unquoted;
    }
    if (rawTitle.isEmpty || rawTitle.length > DiagramSpec.maxLabelLength) return null;
    return (id: id, title: rawTitle);
  }

  if (rest.length > DiagramSpec.maxLabelLength) return null;
  final id = _isValidId(rest) ? rest : '_sg$index';
  return (id: id, title: rest);
}

typedef _ParsedNode = ({String id, String? label, FlowNodeShape? shape});
typedef _ParsedEdge = ({FlowEdgeStyle style, bool hasArrow, String label});

class _FlowScanner {
  _FlowScanner(this.input);

  final String input;
  var pos = 0;

  bool get eof => pos >= input.length;

  void skipSpaces() {
    while (pos < input.length && _isSpace(input.codeUnitAt(pos))) {
      pos++;
    }
  }

  bool _startsWith(String s) => input.startsWith(s, pos);

  _ParsedNode? readNode() {
    skipSpaces();
    if (eof || !_isIdStart(input.codeUnitAt(pos))) return null;
    final idStart = pos;
    pos++;
    while (pos < input.length) {
      final c = input.codeUnitAt(pos);
      if (_isIdStart(c)) {
        pos++;
        continue;
      }
      if (c == 0x2D && pos + 1 < input.length && _isIdStart(input.codeUnitAt(pos + 1))) {
        pos++;
        continue;
      }
      break;
    }
    final id = input.substring(idStart, pos);
    if (id.length > DiagramSpec.maxIdLength) return null;

    if (eof) return (id: id, label: null, shape: null);

    String? opener;
    String? closer;
    FlowNodeShape? shape;

    if (_startsWith('([')) {
      opener = '([';
      closer = '])';
      shape = FlowNodeShape.stadium;
    } else if (_startsWith('[(')) {
      opener = '[(';
      closer = ')]';
      shape = FlowNodeShape.cylinder;
    } else if (_startsWith('((')) {
      opener = '((';
      closer = '))';
      shape = FlowNodeShape.circle;
    } else if (_startsWith('[')) {
      opener = '[';
      closer = ']';
      shape = FlowNodeShape.rectangle;
    } else if (_startsWith('(')) {
      opener = '(';
      closer = ')';
      shape = FlowNodeShape.rounded;
    } else if (_startsWith('{')) {
      opener = '{';
      closer = '}';
      shape = FlowNodeShape.diamond;
    }

    if (opener == null || closer == null || shape == null) {
      return (id: id, label: null, shape: null);
    }

    pos += opener.length;
    final label = _readDelimitedLabel(closer);
    if (label == null || label.isEmpty || label.length > DiagramSpec.maxLabelLength) return null;
    return (id: id, label: label, shape: shape);
  }

  String? _readDelimitedLabel(String closer) {
    final start = pos;
    skipSpaces();
    if (!eof && input.codeUnitAt(pos) == 0x22) {
      pos++;
      final buf = StringBuffer();
      var closed = false;
      while (pos < input.length) {
        final c = input.codeUnitAt(pos);
        if (c == 0x5C && pos + 1 < input.length) {
          final next = input.codeUnitAt(pos + 1);
          if (next == 0x22 || next == 0x5C) {
            buf.writeCharCode(next);
            pos += 2;
            continue;
          }
        }
        if (c == 0x22) {
          pos++;
          closed = true;
          break;
        }
        buf.writeCharCode(c);
        pos++;
      }
      if (!closed) return null;
      skipSpaces();
      if (!_startsWith(closer)) return null;
      pos += closer.length;
      return buf.toString();
    }

    pos = start;
    final closeIdx = input.indexOf(closer, pos);
    if (closeIdx < 0) return null;
    final raw = input.substring(pos, closeIdx).trim();
    pos = closeIdx + closer.length;
    return raw;
  }

  _ParsedEdge? readEdge() {
    skipSpaces();
    if (eof) return null;

    if (_startsWith('-->')) {
      pos += 3;
      return _withPipeLabel(FlowEdgeStyle.solid, true);
    }
    if (_startsWith('---')) {
      pos += 3;
      return _withPipeLabel(FlowEdgeStyle.solid, false);
    }
    if (_startsWith('-.->')) {
      pos += 4;
      return _withPipeLabel(FlowEdgeStyle.dotted, true);
    }
    if (_startsWith('-.-')) {
      pos += 3;
      return _withPipeLabel(FlowEdgeStyle.dotted, false);
    }
    if (_startsWith('==>')) {
      pos += 3;
      return _withPipeLabel(FlowEdgeStyle.thick, true);
    }
    if (_startsWith('===')) {
      pos += 3;
      return _withPipeLabel(FlowEdgeStyle.thick, false);
    }

    if (_startsWith('--')) {
      pos += 2;
      return _readInlineLabel(FlowEdgeStyle.solid, '-->', '---');
    }
    if (_startsWith('-.')) {
      pos += 2;
      return _readInlineLabel(FlowEdgeStyle.dotted, '.->', '.-');
    }
    if (_startsWith('==')) {
      pos += 2;
      return _readInlineLabel(FlowEdgeStyle.thick, '==>', '===');
    }

    return null;
  }

  _ParsedEdge? _withPipeLabel(FlowEdgeStyle style, bool hasArrow) {
    final saved = pos;
    skipSpaces();
    if (eof || input.codeUnitAt(pos) != 0x7C) {
      pos = saved;
      return (style: style, hasArrow: hasArrow, label: '');
    }
    pos++;
    final endPipe = input.indexOf('|', pos);
    if (endPipe < 0) return null;
    var label = input.substring(pos, endPipe).trim();
    if (label.startsWith('"')) {
      final unquoted = _unquote(label);
      if (unquoted == null) return null;
      label = unquoted;
    }
    if (label.length > DiagramSpec.maxLabelLength) return null;
    pos = endPipe + 1;
    return (style: style, hasArrow: hasArrow, label: label);
  }

  _ParsedEdge? _readInlineLabel(FlowEdgeStyle style, String arrowEnd, String plainEnd) {
    final arrowIdx = input.indexOf(arrowEnd, pos);
    final plainIdx = input.indexOf(plainEnd, pos);
    int endIdx;
    bool hasArrow;
    int endLen;

    if (arrowIdx >= 0 && (plainIdx < 0 || arrowIdx <= plainIdx)) {
      endIdx = arrowIdx;
      hasArrow = true;
      endLen = arrowEnd.length;
    } else if (plainIdx >= 0) {
      endIdx = plainIdx;
      hasArrow = false;
      endLen = plainEnd.length;
    } else {
      return null;
    }

    var label = input.substring(pos, endIdx).trim();
    if (label.startsWith('"')) {
      final unquoted = _unquote(label);
      if (unquoted == null) return null;
      label = unquoted;
    }
    if (label.isEmpty || label.length > DiagramSpec.maxLabelLength) return null;
    pos = endIdx + endLen;
    return (style: style, hasArrow: hasArrow, label: label);
  }
}

// ---------------------------------------------------------------------------
// SequenceDiagram parser
// ---------------------------------------------------------------------------

class _ParticipantBuilder {
  _ParticipantBuilder({required this.id, required this.label, required this.isActor});

  final String id;
  String label;
  bool isActor;
}

class _BranchBuilder {
  _BranchBuilder(this.label);

  final String label;
  final items = <SequenceItem>[];
}

class _BlockBuilder {
  _BlockBuilder(this.kind, String label) : branches = [_BranchBuilder(label)];

  final SequenceBlockKind kind;
  final List<_BranchBuilder> branches;
}

const _seqArrows = <(String, bool, SequenceArrowHead)>[
  ('-->>', true, SequenceArrowHead.filled),
  ('--x', true, SequenceArrowHead.cross),
  ('--)', true, SequenceArrowHead.open),
  ('-->', true, SequenceArrowHead.line),
  ('->>', false, SequenceArrowHead.filled),
  ('-x', false, SequenceArrowHead.cross),
  ('-)', false, SequenceArrowHead.open),
  ('->', false, SequenceArrowHead.line),
];

SequenceSpec? _parseSequence(List<String> lines, int startLine) {
  final participants = <_ParticipantBuilder>[];
  final participantMap = <String, _ParticipantBuilder>{};
  final rootItems = <SequenceItem>[];
  final blockStack = <_BlockBuilder>[];
  var itemCount = 0;

  List<SequenceItem> currentItems() =>
      blockStack.isEmpty ? rootItems : blockStack.last.branches.last.items;

  bool countItem() {
    itemCount++;
    return itemCount <= DiagramSpec.maxSequenceItems;
  }

  bool ensureParticipant(String id, {String? label, bool? isActor}) {
    if (id.isEmpty || id.length > DiagramSpec.maxIdLength) return false;
    if (label != null && (label.isEmpty || label.length > DiagramSpec.maxLabelLength)) {
      return false;
    }
    final existing = participantMap[id];
    if (existing != null) {
      if (label != null) existing.label = label;
      if (isActor != null) existing.isActor = isActor;
      return true;
    }
    if (participants.length >= DiagramSpec.maxParticipants) return false;
    final created = _ParticipantBuilder(id: id, label: label ?? id, isActor: isActor ?? false);
    participants.add(created);
    participantMap[id] = created;
    return true;
  }

  for (var i = startLine; i < lines.length; i++) {
    final line = _stripComment(lines[i]).trim();
    if (line.isEmpty) continue;

    if (line == 'end') {
      if (blockStack.isEmpty) return null;
      final completed = blockStack.removeLast();
      currentItems().add(
        SequenceBlock(
          kind: completed.kind,
          branches: [
            for (final b in completed.branches) SequenceBranch(label: b.label, items: b.items),
          ],
        ),
      );
      continue;
    }

    if (line == 'else' || line.startsWith('else ') || line.startsWith('else\t')) {
      if (blockStack.isEmpty || blockStack.last.kind != SequenceBlockKind.alt) return null;
      final label = line.length > 4 ? line.substring(4).trim() : '';
      if (label.length > DiagramSpec.maxLabelLength || !countItem()) return null;
      blockStack.last.branches.add(_BranchBuilder(label));
      continue;
    }

    final blockStart = _matchBlockStart(line);
    if (blockStart != null) {
      if (blockStack.length >= DiagramSpec.maxBlockDepth) return null;
      if (blockStart.label.length > DiagramSpec.maxLabelLength || !countItem()) return null;
      blockStack.add(_BlockBuilder(blockStart.kind, blockStart.label));
      continue;
    }

    final decl = _matchParticipantDecl(line);
    if (decl != null) {
      if (!ensureParticipant(decl.id, label: decl.label, isActor: decl.isActor)) return null;
      continue;
    }

    final activation = _matchActivation(line);
    if (activation != null) {
      if (!ensureParticipant(activation.id) || !countItem()) return null;
      currentItems().add(
        SequenceActivation(participantId: activation.id, activate: activation.activate),
      );
      continue;
    }

    if (_startsWithKeywordIgnoreCase(line, 'note')) {
      final note = _parseSequenceNote(line);
      if (note == null || !countItem()) return null;
      for (final p in note.participants) {
        if (!ensureParticipant(p)) return null;
      }
      currentItems().add(note);
      continue;
    }

    final msg = _parseSequenceMessage(line);
    if (msg == null || !countItem()) return null;
    if (!ensureParticipant(msg.from) || !ensureParticipant(msg.to)) return null;
    currentItems().add(msg);
  }

  if (blockStack.isNotEmpty || participants.isEmpty) return null;

  return SequenceSpec(
    participants: [
      for (final p in participants)
        SequenceParticipant(id: p.id, label: p.label, isActor: p.isActor),
    ],
    items: rootItems,
  );
}

bool _startsWithKeywordIgnoreCase(String line, String kw) {
  if (line.length <= kw.length) return false;
  if (line.substring(0, kw.length).toLowerCase() != kw) return false;
  return _isSpace(line.codeUnitAt(kw.length));
}

({SequenceBlockKind kind, String label})? _matchBlockStart(String line) {
  if (line == 'alt' || line.startsWith('alt ') || line.startsWith('alt\t')) {
    return (kind: SequenceBlockKind.alt, label: line.length > 3 ? line.substring(3).trim() : '');
  }
  if (line == 'opt' || line.startsWith('opt ') || line.startsWith('opt\t')) {
    return (kind: SequenceBlockKind.opt, label: line.length > 3 ? line.substring(3).trim() : '');
  }
  if (line == 'loop' || line.startsWith('loop ') || line.startsWith('loop\t')) {
    return (kind: SequenceBlockKind.loop, label: line.length > 4 ? line.substring(4).trim() : '');
  }
  return null;
}

({String id, String label, bool isActor})? _matchParticipantDecl(String line) {
  bool isActor;
  String rest;
  if (line.startsWith('participant ') || line.startsWith('participant\t')) {
    isActor = false;
    rest = line.substring(11).trim();
  } else if (line.startsWith('actor ') || line.startsWith('actor\t')) {
    isActor = true;
    rest = line.substring(5).trim();
  } else {
    return null;
  }
  if (rest.isEmpty) return null;

  final asIdx = _findAsSeparator(rest);
  if (asIdx >= 0) {
    final id = rest.substring(0, asIdx).trim();
    final label = rest.substring(asIdx + 4).trim();
    if (id.isEmpty || label.isEmpty) return null;
    return (id: id, label: label, isActor: isActor);
  }
  return (id: rest, label: rest, isActor: isActor);
}

int _findAsSeparator(String s) {
  for (var i = 0; i + 3 < s.length; i++) {
    if (_isSpace(s.codeUnitAt(i)) &&
        s.codeUnitAt(i + 1) == 0x61 &&
        s.codeUnitAt(i + 2) == 0x73 &&
        _isSpace(s.codeUnitAt(i + 3))) {
      return i;
    }
  }
  return -1;
}

({String id, bool activate})? _matchActivation(String line) {
  if (line.startsWith('activate ') || line.startsWith('activate\t')) {
    final id = line.substring(8).trim();
    return id.isEmpty ? null : (id: id, activate: true);
  }
  if (line.startsWith('deactivate ') || line.startsWith('deactivate\t')) {
    final id = line.substring(10).trim();
    return id.isEmpty ? null : (id: id, activate: false);
  }
  return null;
}

SequenceNote? _parseSequenceNote(String line) {
  final rest = line.substring(4).trim();
  final lower = rest.toLowerCase();
  SequenceNotePosition pos;
  String afterPos;

  if (lower.startsWith('left of ') || lower.startsWith('left of\t')) {
    pos = SequenceNotePosition.leftOf;
    afterPos = rest.substring(7).trim();
  } else if (lower.startsWith('right of ') || lower.startsWith('right of\t')) {
    pos = SequenceNotePosition.rightOf;
    afterPos = rest.substring(8).trim();
  } else if (lower.startsWith('over ') || lower.startsWith('over\t')) {
    pos = SequenceNotePosition.over;
    afterPos = rest.substring(4).trim();
  } else {
    return null;
  }

  final colon = afterPos.indexOf(':');
  if (colon < 0) return null;
  final targetStr = afterPos.substring(0, colon).trim();
  final text = afterPos.substring(colon + 1).trim();
  if (targetStr.isEmpty || text.isEmpty || text.length > DiagramSpec.maxLabelLength) return null;

  if (pos == SequenceNotePosition.over) {
    final parts = [for (final p in targetStr.split(',')) p.trim()];
    if (parts.isEmpty || parts.length > 2 || parts.any((p) => p.isEmpty)) return null;
    return SequenceNote(position: pos, participants: parts, text: text);
  }

  if (targetStr.contains(',')) return null;
  return SequenceNote(position: pos, participants: [targetStr], text: text);
}

SequenceMessage? _parseSequenceMessage(String line) {
  final colon = line.indexOf(':');
  if (colon < 0) return null;
  final header = line.substring(0, colon);
  final label = line.substring(colon + 1).trim();
  if (label.length > DiagramSpec.maxLabelLength) return null;

  for (final (op, dotted, head) in _seqArrows) {
    final idx = header.indexOf(op);
    if (idx <= 0) continue;
    final from = header.substring(0, idx).trim();
    var after = header.substring(idx + op.length);
    var activateTarget = false;
    var deactivateSource = false;
    if (after.startsWith('+')) {
      activateTarget = true;
      after = after.substring(1);
    } else if (after.startsWith('-')) {
      deactivateSource = true;
      after = after.substring(1);
    }
    final to = after.trim();
    if (from.isEmpty || to.isEmpty) return null;
    return SequenceMessage(
      from: from,
      to: to,
      label: label,
      dotted: dotted,
      head: head,
      activateTarget: activateTarget,
      deactivateSource: deactivateSource,
    );
  }
  return null;
}
