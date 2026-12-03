import 'package:flutter/material.dart';
import 'package:trame/trame.dart';

import 'history.dart';
import 'host.dart';
import 'note_text.dart';
import 'strings.dart';
import 'theme.dart';

/// The earlier versions of a note beside it: pick one to see what restoring
/// it would change, and restore it as an edit like any other.
class HistoryPane extends StatefulWidget {
  const HistoryPane({
    super.key,
    required this.session,
    required this.host,
    this.strings = const BrefStrings(),
    this.onClose,
  });

  final DocSession session;
  final BrefHost host;
  final BrefStrings strings;

  /// Shows a close button when given.
  final VoidCallback? onClose;

  @override
  State<HistoryPane> createState() => _HistoryPaneState();
}

class _HistoryPaneState extends State<HistoryPane> {
  static const _minTarget = BoxConstraints(minWidth: 44, minHeight: 44);
  static const _minButton = ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(44, 44)));

  List<NoteVersion>? _versions;
  Object? _failure;
  NoteVersion? _picked;
  String? _text;
  Object? _readFailure;
  String? _diffNow;
  String? _diffText;
  bool? _diffReadOnly;
  List<DiffLine?> _diffLines = const [];
  var _diffChanged = false;

  BrefStrings get _s => widget.strings;

  String _now() => widget.session.document[noteBody]?.text?.text ?? '\n';

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_sessionChanged);
    _load();
  }

  @override
  void didUpdateWidget(HistoryPane old) {
    super.didUpdateWidget(old);
    if (old.session != widget.session) {
      old.session.removeListener(_sessionChanged);
      widget.session.addListener(_sessionChanged);
      _clearDiff();
    }
    if (old.host != widget.host) {
      _versions = null;
      _failure = null;
      _picked = null;
      _text = null;
      _readFailure = null;
      _clearDiff();
      _load();
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_sessionChanged);
    super.dispose();
  }

  void _clearDiff() {
    _diffNow = null;
    _diffText = null;
    _diffReadOnly = null;
    _diffLines = const [];
    _diffChanged = false;
  }

  void _sessionChanged() {
    if (_picked == null || _text == null) return;
    if (_now() == _diffNow && widget.session.readOnly == _diffReadOnly) return;
    setState(() {});
  }

  Future<void> _load() async {
    final host = widget.host;
    if (_failure != null) setState(() => _failure = null);
    try {
      final versions = await host.versions();
      if (mounted && widget.host == host) setState(() => _versions = versions);
    } on Object catch (error) {
      if (mounted && widget.host == host) setState(() => _failure = error);
    }
  }

  Future<void> _pick(NoteVersion version) async {
    final host = widget.host;
    setState(() {
      _picked = version;
      _text = null;
      _readFailure = null;
      _clearDiff();
    });
    try {
      final text = await host.version(version.id);
      if (mounted && widget.host == host && _picked == version) setState(() => _text = text);
    } on Object catch (error) {
      if (mounted && widget.host == host && _picked == version) setState(() => _readFailure = error);
    }
  }

  void _restore() {
    final text = _text;
    if (text == null) return;
    setState(() {
      _picked = null;
      _text = null;
      _clearDiff();
    });
    widget.session.restoreText(text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bref = BrefTheme.of(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: _s.historyRegion,
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
              child: Row(
                children: [
                  if (_picked != null)
                    IconButton(
                      iconSize: 18,
                      constraints: _minTarget,
                      tooltip: _s.back,
                      onPressed: () => setState(() {
                        _picked = null;
                        _text = null;
                        _clearDiff();
                      }),
                      icon: const Icon(Icons.arrow_back),
                    ),
                  Icon(Icons.history, size: 18, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _picked == null ? _s.history : _s.date(_picked!.at),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  if (widget.onClose != null)
                    IconButton(
                      tooltip: _s.close,
                      constraints: _minTarget,
                      iconSize: 18,
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(child: _picked == null ? _list(theme) : _preview(theme, bref)),
          ],
        ),
      ),
    );
  }

  Widget _message(ThemeData theme, String text, {VoidCallback? retry}) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(text, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
          ),
          if (retry != null) TextButton(style: _minButton, onPressed: retry, child: Text(_s.retry)),
        ],
      ),
    ),
  );

  Widget _list(ThemeData theme) {
    if (_failure != null) return _message(theme, '$_failure', retry: _load);
    final versions = _versions;
    if (versions == null) return const Center(child: CircularProgressIndicator());
    if (versions.isEmpty) return _message(theme, _s.noVersions);
    return ListView.builder(
      itemCount: versions.length,
      itemBuilder: (context, i) {
        final v = versions[i];
        final selected = _picked?.id == v.id;
        return Semantics(
          selected: selected,
          child: ListTile(
            minTileHeight: 48,
            selected: selected,
            title: Text(_s.date(v.at), maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: v.authors.isEmpty
                ? null
                : Text(v.authors.join(', '), maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => _pick(v),
          ),
        );
      },
    );
  }

  Widget _preview(ThemeData theme, BrefTheme bref) {
    if (_readFailure != null) return _message(theme, '$_readFailure', retry: () => _pick(_picked!));
    final text = _text;
    if (text == null) return const Center(child: CircularProgressIndicator());
    final now = _now();
    if (now != _diffNow || text != _diffText) {
      final before = now.endsWith('\n') ? now.substring(0, now.length - 1) : now;
      final then = flowOf(text);
      final diff = lineDiff(before.split('\n'), then.substring(0, then.length - 1).split('\n'));
      _diffNow = now;
      _diffText = text;
      _diffChanged = diff.any((l) => l.kind != DiffKind.same);
      _diffLines = _diffChanged ? _context(diff) : const [];
    }
    _diffReadOnly = widget.session.readOnly;
    final lines = _diffLines;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: !_diffChanged
              ? _message(theme, _s.noChanges)
              : ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: lines.length,
                  itemBuilder: (context, i) => _line(theme, bref, lines[i]),
                ),
        ),
        if (_diffChanged && !widget.session.readOnly)
          Padding(
            padding: const EdgeInsets.all(8),
            child: FilledButton.icon(
              style: _minButton,
              onPressed: _restore,
              icon: const Icon(Icons.restore, size: 18),
              label: Text(_s.restore, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ),
      ],
    );
  }

  /// The changes with two lines around each; the rest is left out.
  static List<DiffLine?> _context(List<DiffLine> diff) {
    final keep = List<bool>.filled(diff.length, false);
    for (var i = 0; i < diff.length; i++) {
      if (diff[i].kind == DiffKind.same) continue;
      for (var k = i - 2; k <= i + 2; k++) {
        if (k >= 0 && k < diff.length) keep[k] = true;
      }
    }
    final out = <DiffLine?>[];
    for (var i = 0; i < diff.length; i++) {
      if (keep[i]) {
        out.add(diff[i]);
      } else if (out.isNotEmpty && out.last != null) {
        out.add(null);
      }
    }
    return out;
  }

  Widget _line(ThemeData theme, BrefTheme bref, DiffLine? line) {
    if (line == null) return Text('…', style: theme.textTheme.bodySmall);
    final (color, mark, kindLabel) = switch (line.kind) {
      DiffKind.added => (bref.diffAdded, '+', _s.diffAdded),
      DiffKind.removed => (bref.diffRemoved, '−', _s.diffRemoved),
      DiffKind.same => (Colors.transparent, ' ', _s.diffContext),
    };
    return Semantics(
      container: true,
      label: '$kindLabel: ${line.text}',
      child: ExcludeSemantics(
        child: Container(
          color: color,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          child: Text('$mark ${line.text}', style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace')),
        ),
      ),
    );
  }
}
