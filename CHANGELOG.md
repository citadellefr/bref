# Changelog

## 1.0.0 — 2026-12-03

First stable release.

- Go and Dart public APIs are frozen: compatibility tests check at compile time
  the Go API of v0.10.1 and the Dart API of v0.12.0, including all 72 members
  of `BrefStrings`.
- Backward compatible with 0.12: no exported identifier is removed or changed.

## 0.14.0 — 2026-12-03

- Go: built on trame v0.6.0: `OnSave` and `OnLinks` run once the save has
  succeeded (`SavedFile`), and the authors passed to `OnSave` are those at the
  moment of encoding.
- Dart: offline drafts are flushed or cleared by `DocSession.dispose`; diagrams
  survive a change of width.
- CI: Go and Dart coverage thresholds at 95 %, the Dart benchmark, the Web
  build and a `dart format` check; Dart code is formatted at 120 columns.
- Docs: README, `dart/README.md` and `docs/carte.md` rewritten for 1.0;
  compatibility with the v0.10.1 Go API is checked at compile time.

## 0.13.0 — 2026-12-03

- Dart: `mermaid` and `diagram` code blocks are drawn as diagrams in pure Dart,
  from a subset of Mermaid: `flowchart` / `graph` with its directions, and
  `sequenceDiagram`. A diagram wider than the note is scaled down to fit, and
  a block whose source is invalid stays as plain code.
- Dart: the `/` menu offers a flowchart and a sequence diagram (`figure: true`
  blocks), labelled by the new `BrefStrings` members `flowchart`,
  `sequenceDiagram`, `step(n)` and `message`, with English defaults.

## 0.12.0 — 2026-12-03

- Dart: long notes stay responsive: `NoteLayout` lays out incrementally,
  forgets deleted lines and bounds the chart cache with LRU eviction,
  `NoteSyntax` re-parses only what an edit touches, `RenderNote.paint` walks
  only the visible lines, and authorship is tracked incrementally.
- Dart: accessibility: light and dark `BrefTheme`, translatable labels through
  `BrefStrings`, `Semantics` for the editor and peer labels, a keyboard exit
  (`Escape` then `Tab`) that no longer traps focus, `Ctrl+Enter` opens links
  and toggles task boxes outside code blocks, and minimum touch targets.

## 0.11.0 — 2026-12-02

- Go: `ReadMeta` and comment reconciliation strictly validate and clamp offsets,
  UTF-16 surrogates, and thread/message IDs so malformed metadata cannot panic,
  and `comment()` enforces generous caps on threads, messages, and anchors.
  Rejected edits no longer credit their author to `OnSave`, and saving without
  body changes skips re-parsing Markdown for `OnLinks`.
- Go (`md`): `safeURL` strips spaces and ASCII control characters before
  checking schemes and restricts `data:` to well-formed PNG/GIF/JPEG/WebP
  images; pathological unclosed HTML comments now parse in linear time without
  changing the AST.
- Dart: word navigation (`wordAt`, `nextWord`, `previousWord`) handles UTF-16
  surrogate pairs without splitting emojis or non-BMP math symbols; `HostCache`
  bounds pictures and labels with LRU eviction, retries transient failures, and
  reloads pictures on `ImageConfiguration` (`devicePixelRatio`) changes; math
  formulas dispose their native `ui.Paragraph` resources on eviction and layout
  disposal.
- Dart: undoing the deletion of a commented passage re-attaches its thread;
  `CommentsPane` keeps per-thread reply drafts across switches and purges
  deleted keys; `HistoryPane` follows live edits (`didUpdateWidget`,
  `ListView.builder`) and `lineDiff` runs in linear space.
- Dart: external `session.undo()`/`redo()`/`restoreText` reposition the caret
  and publish selection; `Cut` avoids clipboard race conditions; the IME
  window stays bounded on `Ctrl+A`; multi-delta input with newlines,
  synchronous `Command.answer` errors, `didUpdateWidget` (`session`, `focusNode`,
  `theme`), `MentionMenu` scroll dismissal, touch handle auto-scroll/follow/context
  menu, and hidden-line peer carets are hardened.

## 0.10.2 — 2026-11-11

- trame 0.5.1: a Dart session that was disposed no longer starts its
  presence timer again and no longer saves a draft.

## 0.10.1 — 2026-10-15

- trame 0.5.0: the hub beats with every ping, and the Dart session takes a
  link that beat and then stayed quiet for 65 s for gone and reconnects,
  where a link the network dropped without a word looked open for minutes.
  Reconnection delays are spread so that the clients a cut dropped do not
  all come back in the same second.

## 0.10.0 — 2026-10-11

- Dart: typing `/` proposes the blocks the editor writes — headings, lists,
  quote, divider, table, code, callouts, formulas, the five charts, link,
  today's date — narrowed by the words typed after it. A block is written
  as Markdown where the `/` was, apart from the text around when it needs
  lines of its own, its placeholder selected. `BrefEditor.blocks` gives
  another list; `BrefStrings` names them. The menu scrolls.

## 0.9.0 — 2026-10-10

- Dart: a block of code named `chart` is drawn as a chart: `type` (`bar`,
  `line`, `area`, `pie`, `scatter`), `title`, `x`, `y` and `stacked`, then a
  table whose first column names the rows and each other column is a
  series. It shows alone, and under its source while the caret is in it; a
  block with no data stays as written. `BrefTheme.series` are its colors.
- Dart: math is set as TeX sets it. `$…$` and `$$…$$` in a line show their
  formula on the baseline of the text, in table cells too; a block between
  `$$` shows it alone, centered and narrowed to the note, and under its
  source while the caret is in it. Bref reads the TeX itself (fractions,
  roots, scripts and limits, `\left…\right` and `\big`, accents, braces and
  arrows that stretch, matrices, `aligned`, `cases`, alphabets, text,
  colors) and lays it out with the glyphs and the `MATH` table of Latin
  Modern Math, shipped as an asset of the package (GUST Font License) and
  read when a note first shows math. What it does not know is shown as
  written, in red. Blocks of math held in a quote or a list stay as written.
- Dart: in a browser, Ctrl+V pastes what the browser hands the page, without
  reading the clipboard: Firefox no longer asks to confirm with its own
  « Paste » button. The paste of the menu still reads it.
- Dart: `BrefHost.preview` is the card shown over a link while it is pointed
  at; on a touch screen a tap shows it, and the card is what opens the link.
- Dart: `BrefHost.commands` are the keywords `@` starts beside what it
  mentions. A `Command` with a `search` proposes what to mention for the text
  typed after it (`@tasks bread`); one with an `answer` takes the rest of the
  line as a question, says what it is doing, and its answer takes the place
  of both — the note is held from here meanwhile
  (`BrefEditorState.answering`), Escape gives up. A search that fails says so
  in the menu.
- Dart: a click in the editor takes the focus from a text field of the same
  page; the field being left used to take it back.
- Dart: `localNote` is the session of a note the app alone holds, with no
  hub behind it — a message being written, a form — and `noteText` reads its
  Markdown. `BrefEditorState.insert` writes where the caret is. `DocSession`
  is exported. Also released as 0.8.1, on 0.8.0.
- Comments and authorship, kept beside the file when the host's store is a
  `trame.MetaStore`: threads are `thread` nodes holding `msg` nodes, the
  passage of a thread carries the attribute `c.<thread>`. The server dates
  messages and only their author edits or deletes them. When the file was
  changed by someone else, passages are found again by their words.
- Dart: `BrefComments` (the threads of a note, the one open, the passage
  being commented, who-wrote-what on or off), `CommentsPane` beside the
  editor, `BrefEditor(comments:, strings:)` marking the passages and opening
  a thread at the caret; Ctrl+Alt+M or the selection menu starts a comment.
  `BrefStrings` holds the words the editor says.
- Dart: `BrefFollow` makes the view follow the caret of a peer until this
  person clicks, types or scrolls. `BrefHost.versions` and `version` give
  the history of a note to `HistoryPane`, which shows what restoring a
  version would change and restores it as one edit (`DocSession.restoreText`).
  Drafts are trame's: `DocSession(drafts:)`.
- `Options.OnSave` is given each version of a note with those who edited it.
- Footnotes, in `md` and its Dart port: `[^label]: text` (a block of its own,
  its lines indented by four spaces to go on) and `[^label]` where the
  footnote is defined; `md.HTML` numbers them and lists them at the end.
  Autolinks no longer decode the entities in their address.
- Dart: a `> [!note] Title` quote reads as a callout in the color of its
  kind; fenced code and front matter are colored by language (JavaScript and
  TypeScript, Python, Go, Rust, C and C++, Java, C#, Kotlin, Swift, Dart,
  Zig, Ruby, shell, SQL, JSON, YAML, CSS, HTML and XML); the front matter is a
  panel of properties.
- Dart: tables read as a grid whose columns line up from row to row,
  narrowed to the note when they are wider, and are edited in it: Tab and
  Shift+Tab go from cell to cell, Enter to the cell below, and a row is
  added past the end. The delimiter row shows as written only when the
  caret is on it. `BrefTheme` gained `tokens` and `callouts`.

## 0.8.0 — 2026-10-05

- On trame 0.3.0. The characters of a note carry `by`, the ID of who wrote
  them: the editor signs what it writes, and the hub signs again what was
  not signed by its author, such as text whose deletion is undone.
  `bref.NewHub` takes `bref.Options`; `bref.Open` gives way to
  `bref.Format(opt)`.
- `Options.OnLinks` is told, as a note is saved, of the links, mentions and
  pictures added since the last save, each with who wrote most of it.
- `md.Links` lists the links and pictures of a document, `md.Plain` the
  text of a node; `md.Renderer` renders HTML whose links and pictures lead
  where the host says.
- Dart: `BrefHost`, what the app provides. Typing a trigger, `@` or `[[`,
  proposes what the host has, written `[@Alice](user:42)`. Lines read as
  they render show the host's pictures and its labels of links; a click
  opens a link where the host goes, never to a scheme it does not know.
  `BrefEditorState.insertPicture` uploads a picture and writes it where the
  caret was.

## 0.7.0 — 2026-10-05

- The Go package serves `.md` notes on trame's hub: a note is its text, written
  back as it was read; its characters carry no attributes.
- Dart: `BrefEditor` edits the Markdown source, marked as it is typed
  (headings, emphasis, code, links, lists, tasks, quotes, tables, math, fenced
  blocks and front matter), with the carets of others, the keys of text
  editors, lists and quotes going on with Enter, and only the lines in view
  laid out. On touch screens, a long press selects a word whose ends move
  with the platform's handles, under a menu kept clear of them.
- Package `md`, in Go and in Dart: Markdown read as CommonMark and GitHub
  read it, with front matter, math, highlights and wiki links; each node
  knows where it lies and which of its characters are syntax. Both parsers
  pass the examples of the two specifications and find the same trees,
  checked against `testdata/md/vectors.json`.
- Dart: the editor reads its note with this parser, again only from the
  last line before an edit where nothing was open. Live preview, on by
  default: lines read as they render, their syntax hidden, bullets, task
  boxes, quote bars and rules drawn, fences and heading underlines folded,
  but for the lines being edited, shown as written. A click on a task box
  ticks it.

Versions 0.1.0 to 0.6.0 of `github.com/citadellefr/bref` were those of
L'Office, now `github.com/citadellefr/loffice`.
