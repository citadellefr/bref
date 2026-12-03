/// What the editor says besides the note; the app translates by overriding
/// what it shows.
class BrefStrings {
  const BrefStrings();

  String get comments => 'Comments';
  String get comment => 'Comment';
  String get noComments => 'No comments';
  String get noCommentsHint => 'Select a passage and choose Comment.';
  String get startConversation => 'Write a comment';
  String get replyHint => 'Reply';
  String get post => 'Post';
  String get cancel => 'Cancel';
  String get save => 'Save';
  String get close => 'Close';
  String get resolved => 'Resolved';
  String get reopen => 'Reopen';
  String get resolveThread => 'Resolve';
  String get editComment => 'Edit';
  String get deleteComment => 'Delete comment';
  String get deleteThread => 'Delete thread';
  String get moreActions => 'More';
  String get commentedTextGone => 'The commented text was deleted.';
  String get unknownAuthor => 'Someone';
  String get authorship => 'Who wrote what';
  String get history => 'History';
  String get noVersions => 'No earlier versions';
  String get restore => 'Restore this version';
  String get noChanges => 'Same as the note now';
  String get unreadable => 'The version could not be read';
  String get retry => 'Retry';
  String get ask => 'Ask';
  String get askHint => 'The answer takes the place of the question';
  String get writeQuestion => 'Write your question, then Enter';
  String get thinking => 'Thinking…';
  String get noResult => 'No result';
  String get searchFailed => 'The search failed';
  String searchIn(String keyword) => 'Search in $keyword…';
  String questionFor(String keyword) => 'Your question for $keyword…';
  String heading(int level) => 'Heading $level';
  String get bulletedList => 'Bulleted list';
  String get numberedList => 'Numbered list';
  String get todoList => 'To-do list';
  String get quote => 'Quote';
  String get divider => 'Divider';
  String get table => 'Table';
  String column(int n) => 'Column $n';
  String get codeBlock => 'Code block';
  String get calloutNote => 'Note';
  String get calloutTip => 'Tip';
  String get calloutWarning => 'Warning';
  String get calloutDanger => 'Danger';
  String get formula => 'Formula';
  String get inlineFormula => 'Inline formula';
  String get barChart => 'Bar chart';
  String get lineChart => 'Line chart';
  String get areaChart => 'Area chart';
  String get pieChart => 'Pie chart';
  String get scatterChart => 'Scatter chart';
  String get chartTitle => 'Title';
  String get category => 'Category';
  String series(int n) => 'Series $n';
  String get flowchart => 'Flowchart';
  String get sequenceDiagram => 'Sequence diagram';
  String step(int n) => 'Step $n';
  String get message => 'Message';
  String get link => 'Link';
  String get linkText => 'text';
  String get today => 'Today';
  String replies(int n) => n == 1 ? '1 reply' : '$n replies';
  String date(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${at.year}-${two(at.month)}-${two(at.day)} ${two(at.hour)}:${two(at.minute)}';
  }

  String get back => 'Back';
  String get commentsRegion => comments;
  String get historyRegion => history;
  String get suggestionsRegion => 'Suggestions';
  String get diffAdded => 'Added';
  String get diffRemoved => 'Removed';
  String get diffContext => 'Unchanged';
  String get resolvedLabel => resolved;
  String get openLink => 'Open link';
  String get toggleTask => 'Toggle task';
  String get editorLabel => 'Note editor';
}
