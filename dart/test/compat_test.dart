// ignore_for_file: omit_local_variable_types
import 'dart:async';
import 'dart:typed_data';

import 'package:bref/bref.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';

/// Every member of BrefStrings as of v0.12.0, with its signature of the time:
/// an app translates them all, so none may be renamed, removed or retyped.
class _Strings extends BrefStrings {
  const _Strings();

  @override
  String get comments => 'fr comments';
  @override
  String get comment => 'fr comment';
  @override
  String get noComments => 'fr noComments';
  @override
  String get noCommentsHint => 'fr noCommentsHint';
  @override
  String get startConversation => 'fr startConversation';
  @override
  String get replyHint => 'fr replyHint';
  @override
  String get post => 'fr post';
  @override
  String get cancel => 'fr cancel';
  @override
  String get save => 'fr save';
  @override
  String get close => 'fr close';
  @override
  String get resolved => 'fr resolved';
  @override
  String get reopen => 'fr reopen';
  @override
  String get resolveThread => 'fr resolveThread';
  @override
  String get editComment => 'fr editComment';
  @override
  String get deleteComment => 'fr deleteComment';
  @override
  String get deleteThread => 'fr deleteThread';
  @override
  String get moreActions => 'fr moreActions';
  @override
  String get commentedTextGone => 'fr commentedTextGone';
  @override
  String get unknownAuthor => 'fr unknownAuthor';
  @override
  String get authorship => 'fr authorship';
  @override
  String get history => 'fr history';
  @override
  String get noVersions => 'fr noVersions';
  @override
  String get restore => 'fr restore';
  @override
  String get noChanges => 'fr noChanges';
  @override
  String get unreadable => 'fr unreadable';
  @override
  String get retry => 'fr retry';
  @override
  String get ask => 'fr ask';
  @override
  String get askHint => 'fr askHint';
  @override
  String get writeQuestion => 'fr writeQuestion';
  @override
  String get thinking => 'fr thinking';
  @override
  String get noResult => 'fr noResult';
  @override
  String get searchFailed => 'fr searchFailed';
  @override
  String searchIn(String keyword) => 'fr searchIn $keyword';
  @override
  String questionFor(String keyword) => 'fr questionFor $keyword';
  @override
  String heading(int level) => 'fr heading $level';
  @override
  String get bulletedList => 'fr bulletedList';
  @override
  String get numberedList => 'fr numberedList';
  @override
  String get todoList => 'fr todoList';
  @override
  String get quote => 'fr quote';
  @override
  String get divider => 'fr divider';
  @override
  String get table => 'fr table';
  @override
  String column(int n) => 'fr column $n';
  @override
  String get codeBlock => 'fr codeBlock';
  @override
  String get calloutNote => 'fr calloutNote';
  @override
  String get calloutTip => 'fr calloutTip';
  @override
  String get calloutWarning => 'fr calloutWarning';
  @override
  String get calloutDanger => 'fr calloutDanger';
  @override
  String get formula => 'fr formula';
  @override
  String get inlineFormula => 'fr inlineFormula';
  @override
  String get barChart => 'fr barChart';
  @override
  String get lineChart => 'fr lineChart';
  @override
  String get areaChart => 'fr areaChart';
  @override
  String get pieChart => 'fr pieChart';
  @override
  String get scatterChart => 'fr scatterChart';
  @override
  String get chartTitle => 'fr chartTitle';
  @override
  String get category => 'fr category';
  @override
  String series(int n) => 'fr series $n';
  @override
  String get link => 'fr link';
  @override
  String get linkText => 'fr linkText';
  @override
  String get today => 'fr today';
  @override
  String replies(int n) => 'fr replies $n';
  @override
  String date(DateTime at) => 'fr date ${at.year}';
  @override
  String get back => 'fr back';
  @override
  String get commentsRegion => 'fr commentsRegion';
  @override
  String get historyRegion => 'fr historyRegion';
  @override
  String get suggestionsRegion => 'fr suggestionsRegion';
  @override
  String get diffAdded => 'fr diffAdded';
  @override
  String get diffRemoved => 'fr diffRemoved';
  @override
  String get diffContext => 'fr diffContext';
  @override
  String get resolvedLabel => 'fr resolvedLabel';
  @override
  String get openLink => 'fr openLink';
  @override
  String get toggleTask => 'fr toggleTask';
  @override
  String get editorLabel => 'fr editorLabel';
}

class _Host extends BrefHost {
  const _Host();

  @override
  Map<String, MentionSource> get mentions => {
    '@': (query) async => [Mention(query, Uri(path: query))],
  };
  @override
  List<Command> get commands => [
    Command('ask', answer: (question, {required before, required after}) => Stream.value(Answer.done(question))),
  ];
  @override
  Set<String> get schemes => const {'app'};
  @override
  Future<Uri> upload(Uint8List bytes, String name, String type) async => Uri(path: name);
  @override
  ImageProvider? image(Uri uri) => null;
  @override
  Future<LinkLabel?> describe(Uri uri) async => LinkLabel(uri.path, icon: Icons.link);
  @override
  Widget? preview(Uri uri) => null;
  @override
  void open(Uri uri) {}
  @override
  Future<List<NoteVersion>> versions() async => [
    NoteVersion(id: '1', at: DateTime(2026), authors: const ['a'], size: 1),
  ];
  @override
  Future<String> version(String id) async => 'old';
}

class _Drafts implements DocDrafts {
  @override
  Future<String?> load() async => null;
  @override
  Future<void> save(String draft) async {}
  @override
  Future<void> clear() async {}
}

void main() {
  const strings = _Strings();

  test('BrefStrings keeps its defaults for what an app does not translate', () {
    expect(const BrefStrings().comments, 'Comments');
    expect(const BrefStrings().heading(2), 'Heading 2');
    expect(const BrefStrings().replies(1), '1 reply');
    expect(const BrefStrings().editorLabel, 'Note editor');
    expect(const BrefStrings().commentsRegion, 'Comments');
  });

  test('blocks takes the strings of the app', () {
    final List<Block> list = blocks(strings, now: DateTime(2026, 1, 2));
    expect(list.map((b) => b.name), containsAll(['fr heading 1', 'fr formula', 'fr barChart', 'fr link']));
    expect(list.where((b) => b.placement == Placement.inline), isNotEmpty);
    expect(
      const Block('n', Icons.link, '[', selected: 's', after: ']', placement: Placement.line, figure: true).figure,
      isTrue,
    );
  });

  test('the public API keeps its signatures', () async {
    final DocSession session = localNote('# Hi');
    addTearDown(session.dispose);
    final String Function(DocSession) text = noteText;
    final DocSession Function(String) local = localNote;
    expect(local, isNotNull);
    expect(text(session), isA<String>());

    final comments = BrefComments(session);
    addTearDown(comments.dispose);
    final List<Object> threads = comments.threads;
    final String? selected = comments.selected;
    final TextRange? draft = comments.draft;
    final bool authorship = comments.authorship;
    comments.authorship = !authorship;
    final void Function(String?) select = comments.select;
    final void Function(TextRange) startDraft = comments.startDraft;
    final void Function() cancelDraft = comments.cancelDraft;
    final bool Function(String) post = comments.post;
    expect([threads, selected, draft, select, startDraft, cancelDraft, post], hasLength(7));

    final follow = BrefFollow();
    addTearDown(follow.dispose);
    final int? sid = follow.sid;
    final void Function(int?) following = follow.follow;
    final void Function() stop = follow.stop;
    expect([sid, following, stop], hasLength(3));

    const BrefTheme theme = BrefTheme(
      text: TextStyle(),
      monospace: TextStyle(),
      markup: Colors.grey,
      accent: Colors.blue,
      muted: Colors.grey,
      codeBackground: Colors.grey,
      highlight: Colors.yellow,
      selection: Colors.blue,
      caret: Colors.black,
      peers: [Colors.red],
      tokens: [Colors.red],
      callouts: [Colors.red],
      headings: [1.5],
      series: [Colors.red],
    );
    final BrefTheme Function(BuildContext) of = BrefTheme.of;
    final Color Function(int) peer = theme.peer;
    expect([theme.text, theme.monospace, theme.series, theme.headings, of, peer], hasLength(6));

    final Mention mention = Mention('t', Uri(), detail: 'd', icon: Icon(Icons.link));
    const Answer step = Answer.step('s');
    const Answer done = Answer.done('d');
    const Command command = Command('k', icon: Icons.link, search: null, answer: null);
    const LinkLabel label = LinkLabel('l', icon: Icons.link);
    final NoteVersion version = NoteVersion(id: 'i', at: DateTime(2026));
    expect(
      [mention.text, step.done, done.done, command.keyword, label.text, version.size],
      ['t', false, true, 'k', 'l', 0],
    );
    const host = _Host();
    expect(await host.versions(), hasLength(1));
    expect((await host.describe(Uri(path: 'x')))?.text, 'x');

    final BrefHost plain = const _Host();
    expect(plain.schemes, {'app'});
  });

  testWidgets('BrefEditor takes its documented parameters and exposes its state', (tester) async {
    final hub = FakeHub('Bonjour');
    final session = DocSession(hub.connect, drafts: _Drafts())..start();
    addTearDown(session.dispose);
    final comments = BrefComments(session);
    addTearDown(comments.dispose);
    final follow = BrefFollow();
    addTearDown(follow.dispose);
    final key = GlobalKey<BrefEditorState>();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrefEditor(
            key: key,
            session: session,
            host: const _Host(),
            theme: null,
            padding: const EdgeInsets.all(8),
            width: 600,
            focusNode: focus,
            autofocus: true,
            preview: false,
            blocks: blocks(strings),
            comments: comments,
            follow: follow,
            strings: strings,
          ),
        ),
      ),
    );
    await tester.runAsync(hub.settle);
    await tester.pump();

    final BrefEditorState state = key.currentState!;
    final void Function(String) insert = state.insert;
    final Future<void> Function(Uint8List, String, String) insertPicture = state.insertPicture;
    expect(insertPicture, isNotNull);
    expect(state.answering, isFalse);
    insert('Oh, ');
    await tester.pump();
    expect(noteText(session), startsWith('Oh, '));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('the panes show the strings of the subclass of BrefStrings', (tester) async {
    final hub = FakeHub('Bonjour');
    final session = DocSession(hub.connect)..start();
    addTearDown(session.dispose);
    final comments = BrefComments(session);
    addTearDown(comments.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              Expanded(
                child: CommentsPane(comments: comments, strings: strings, onClose: () {}),
              ),
              Expanded(
                child: HistoryPane(session: session, host: const _Host(), strings: strings, onClose: () {}),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.runAsync(hub.settle);
    await tester.pump();
    expect(find.text(strings.noComments), findsOneWidget);
    expect(find.text(strings.history), findsOneWidget);
    expect(find.text('Comments'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
