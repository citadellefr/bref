import 'parser.dart';

/// Base specification of a parsed Mermaid diagram.
sealed class DiagramSpec {
  const DiagramSpec();

  /// Anti-DoS bounds enforced by [parse].
  static const maxSourceLength = 16384;
  static const maxLines = 250;
  static const maxLabelLength = 200;
  static const maxIdLength = 64;
  static const maxBlockDepth = 8;

  static const maxFlowNodes = 80;
  static const maxFlowEdges = 160;
  static const maxSubgraphs = 16;

  static const maxParticipants = 30;
  static const maxSequenceItems = 120;

  /// Parses [source] as a supported Mermaid diagram (`flowchart`/`graph` or
  /// `sequenceDiagram`), returning `null` on empty, unknown, malformed, or
  /// out-of-bounds input. Never throws.
  static DiagramSpec? parse(String source) => parseDiagram(source);
}

/// Flow direction of a `flowchart` or `graph` diagram.
enum FlowDirection { td, tb, lr, bt, rl }

/// Visual shape of a flowchart node.
enum FlowNodeShape { rectangle, rounded, stadium, diamond, circle, cylinder }

/// Line style of a flowchart edge.
enum FlowEdgeStyle { solid, dotted, thick }

/// A node in a flowchart diagram.
class FlowNode {
  const FlowNode({
    required this.id,
    required this.label,
    required this.shape,
  });

  final String id;
  final String label;
  final FlowNodeShape shape;
}

/// A directed or undirected edge between two flowchart nodes.
class FlowEdge {
  const FlowEdge({
    required this.from,
    required this.to,
    required this.style,
    required this.hasArrow,
    this.label = '',
  });

  final String from;
  final String to;
  final FlowEdgeStyle style;
  final bool hasArrow;
  final String label;
}

/// A grouping box (`subgraph ... end`) in a flowchart diagram.
class FlowSubgraph {
  const FlowSubgraph({
    required this.id,
    required this.title,
    required this.nodeIds,
    this.parentId,
  });

  final String id;
  final String title;
  final List<String> nodeIds;
  final String? parentId;
}

/// Parsed specification of a Mermaid `flowchart` / `graph`.
class FlowchartSpec extends DiagramSpec {
  const FlowchartSpec({
    required this.direction,
    required this.nodes,
    required this.edges,
    required this.subgraphs,
  });

  final FlowDirection direction;
  final List<FlowNode> nodes;
  final List<FlowEdge> edges;
  final List<FlowSubgraph> subgraphs;
}

/// A participant or actor in a `sequenceDiagram`.
class SequenceParticipant {
  const SequenceParticipant({
    required this.id,
    required this.label,
    this.isActor = false,
  });

  final String id;
  final String label;
  final bool isActor;
}

/// Arrowhead style of a sequence message.
enum SequenceArrowHead { line, filled, cross, open }

/// Control block kind in a `sequenceDiagram`.
enum SequenceBlockKind { alt, opt, loop }

/// Note placement relative to participant lifeline(s).
enum SequenceNotePosition { leftOf, rightOf, over }

/// An event or block inside a `sequenceDiagram`.
sealed class SequenceItem {
  const SequenceItem();
}

/// A message arrow between two participants (or self-message when `from == to`).
class SequenceMessage extends SequenceItem {
  const SequenceMessage({
    required this.from,
    required this.to,
    required this.label,
    required this.dotted,
    required this.head,
    this.activateTarget = false,
    this.deactivateSource = false,
  });

  final String from;
  final String to;
  final String label;
  final bool dotted;
  final SequenceArrowHead head;
  final bool activateTarget;
  final bool deactivateSource;
}

/// A note attached to one or two participants.
class SequenceNote extends SequenceItem {
  const SequenceNote({
    required this.position,
    required this.participants,
    required this.text,
  });

  final SequenceNotePosition position;
  final List<String> participants;
  final String text;
}

/// Explicit `activate` or `deactivate` directive on a participant lifeline.
class SequenceActivation extends SequenceItem {
  const SequenceActivation({
    required this.participantId,
    required this.activate,
  });

  final String participantId;
  final bool activate;
}

/// One branch of a [SequenceBlock] (`alt`/`else`, `opt`, or `loop`).
class SequenceBranch {
  const SequenceBranch({
    required this.label,
    required this.items,
  });

  final String label;
  final List<SequenceItem> items;
}

/// A control frame (`alt`/`else`/`end`, `opt`/`end`, `loop`/`end`).
class SequenceBlock extends SequenceItem {
  const SequenceBlock({
    required this.kind,
    required this.branches,
  });

  final SequenceBlockKind kind;
  final List<SequenceBranch> branches;
}

/// Parsed specification of a Mermaid `sequenceDiagram`.
class SequenceSpec extends DiagramSpec {
  const SequenceSpec({
    required this.participants,
    required this.items,
  });

  final List<SequenceParticipant> participants;
  final List<SequenceItem> items;
}
