import 'dart:typed_data';

import 'package:bref/src/host.dart';
import 'package:bref/src/strings.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _Plain extends BrefHost {
  const _Plain();
}

class _Web extends BrefHost {
  const _Web();

  @override
  Set<String> get schemes => const {'user'};
}

class _French extends BrefStrings {
  @override
  String get comments => 'Commentaires';
}

void main() {
  const host = _Plain();

  test('a host has defaults that offer nothing', () async {
    expect(host.mentions, isEmpty);
    expect(host.commands, isEmpty);
    expect(host.schemes, isEmpty);
    expect(host.image(Uri.parse('https://x/a.png')), isNull);
    expect(await host.describe(Uri.parse('user:1')), isNull);
    expect(host.preview(Uri.parse('user:1')), isNull);
    expect(await host.versions(), isEmpty);
    expect(() => host.open(Uri.parse('user:1')), returnsNormally);
  });

  test('upload and version are unsupported by default', () {
    expect(
      () => host.upload(Uint8List(0), 'a.png', 'image/png'),
      throwsUnsupportedError,
    );
    expect(() => host.version('v1'), throwsUnsupportedError);
  });

  test('values keep what they are given', () {
    final m = Mention('@Alice', Uri(path: 'a'), detail: 'alice@x');
    expect(m.text, '@Alice');
    expect(m.detail, 'alice@x');
    expect(m.icon, isNull);
    expect(Answer.step('…'.toString()).done, isFalse);
    expect(Answer.done('ok'.toString()).done, isTrue);
    expect(Answer.done('ok'.toString()).text, 'ok');
    const c = Command('tasks');
    expect(c.keyword, 'tasks');
    expect(c.search, isNull);
    expect(c.answer, isNull);
    expect(const LinkLabel('Alice').icon, isNull);
    final v = NoteVersion(id: 'v', at: DateTime(2026));
    expect(v.authors, isEmpty);
    expect(v.size, 0);
  });

  test('a wiki uri is the path of the note, with its fragment', () {
    expect(wikiUri('Note'), Uri(path: 'Note'));
    final uri = wikiUri('Note#Part');
    expect(uri.path, 'Note');
    expect(uri.fragment, 'Part');
  });

  test('a link leads to the web, relative paths and the host schemes only', () {
    const web = _Web();
    expect(
      linkUri(web, 'https://x.org', wiki: false),
      Uri.parse('https://x.org'),
    );
    expect(linkUri(web, 'mailto:a@b.c', wiki: false), isNotNull);
    expect(linkUri(web, 'rel/path', wiki: false), Uri.parse('rel/path'));
    expect(linkUri(web, 'user:7', wiki: false), Uri.parse('user:7'));
    expect(linkUri(web, 'file:7', wiki: false), isNull);
    expect(linkUri(host, 'user:7', wiki: false), isNull);
    expect(linkUri(web, 'http://[', wiki: false), isNull);
    expect(linkUri(host, 'file:7', wiki: true), Uri(path: 'file:7'));
  });

  test('strings read in English and are overridden by the app', () {
    const s = BrefStrings();
    expect(s.commentsRegion, 'Comments');
    expect(s.historyRegion, 'History');
    expect(s.suggestionsRegion, 'Suggestions');
    expect(s.resolvedLabel, 'Resolved');
    expect(s.diffAdded, 'Added');
    expect(s.diffRemoved, 'Removed');
    expect(s.diffContext, 'Unchanged');
    expect(s.back, 'Back');
    expect(s.openLink, 'Open link');
    expect(s.toggleTask, 'Toggle task');
    expect(s.editorLabel, 'Note editor');
    expect(s.replies(1), '1 reply');
    expect(s.replies(3), '3 replies');
    expect(s.date(DateTime(2026, 3, 4, 5, 6)), '2026-03-04 05:06');
    expect(s.searchIn('tasks'), 'Search in tasks…');
    expect(s.questionFor('assistant'), 'Your question for assistant…');
    expect(s.heading(2), 'Heading 2');
    expect(s.column(3), 'Column 3');
    expect(s.series(2), 'Series 2');
    expect(s.step(4), 'Step 4');
    expect(_French().commentsRegion, 'Commentaires');
  });

  test('every plain getter of the strings is a non-empty text', () {
    const s = BrefStrings();
    final all = [
      s.comments,
      s.comment,
      s.noComments,
      s.noCommentsHint,
      s.startConversation,
      s.replyHint,
      s.post,
      s.cancel,
      s.save,
      s.close,
      s.resolved,
      s.reopen,
      s.resolveThread,
      s.editComment,
      s.deleteComment,
      s.deleteThread,
      s.moreActions,
      s.commentedTextGone,
      s.unknownAuthor,
      s.authorship,
      s.history,
      s.noVersions,
      s.restore,
      s.noChanges,
      s.unreadable,
      s.retry,
      s.ask,
      s.askHint,
      s.writeQuestion,
      s.thinking,
      s.noResult,
      s.searchFailed,
      s.quote,
      s.divider,
      s.table,
      s.codeBlock,
      s.bulletedList,
      s.numberedList,
      s.todoList,
      s.calloutNote,
      s.calloutTip,
      s.calloutWarning,
      s.calloutDanger,
      s.formula,
      s.inlineFormula,
      s.barChart,
      s.lineChart,
      s.areaChart,
      s.pieChart,
      s.scatterChart,
      s.chartTitle,
      s.category,
      s.flowchart,
      s.sequenceDiagram,
      s.message,
      s.link,
      s.linkText,
      s.today,
    ];
    expect(all.every((t) => t.isNotEmpty), isTrue);
    expect(all.toSet(), hasLength(all.length));
  });

  test('a mention keeps its icon widget', () {
    const icon = SizedBox();
    expect(Mention('a', Uri(), icon: icon).icon, same(icon));
  });
}
