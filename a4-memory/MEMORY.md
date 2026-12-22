# Mémoire du projet (export a4)

Vue générée par a4 — ne pas éditer (outils remember / forget, `a4 mem`, panneau Mémoire).

## convention

### dart/
- **m54** Dans bref, les builds, tests et analyses passent par forge (demande de l'humain du 2026-12-06). Toutes les commandes se lancent depuis la racine du dépôt ou du worktree, et ce sont aussi les lignes check:. Go (~25 s) : `forge run -- nix shell nixpkgs#go nixpkgs#gcc -c sh -c 'GOWORK=off go vet . ./md && GOWORK=off go test -race . ./md'`. Dart, analyse et tests (~1 min ; prévoir un timeout de 600000 ms) : `forge run -- nix shell nixpkgs#flutter -c sh -c 'cd dart && flutter analyze && flutter test test -r failures-only'`. Format : `forge run -- nix shell nixpkgs#flutter -c sh -c 'cd dart && dart format --output=none --set-exit-if-changed .'`. Pour cibler un seul test, écrire le chemin avant les options (`flutter test test/x_test.dart -r failures-only`) et lister `. ./md` plutôt que `./...` : test_guard refuse les autres formes. Un `go build` lancé sur forge depuis un worktree demande `-buildvcs=false`. — _orchestra_

### dart/lib/src/editor.dart
- **m13** BrefEditor distingue ses propres édits (_local autour de _edit/_replaceAll), les édits distants (flux synchrone _session.authored -> _remoteEdit) et les édits locaux externes (session.undo/redo/restoreText résolus dans _sessionChanged via _pending) ; _pending n'est posé que si le texte de noteBody a effectivement changé (splice != null), évitant tout _select intempestif sur les édits d'attributs seuls ou de fils de commentaires. — _ag6, t6_

### dart/lib/src/layout.dart
- **m31** layout.dart : les figures en cache par source (charts, diagrammes) passent par NoteLayout._cached(map, source, make) (LRU borné _maxFigures=100, dispose + _dropFigure des vues). Le setter `width` ne vide que les charts (_clearCharts : ChartFigure se construit à la largeur) ; les restyles passent par _clearFigures (charts et diagrammes). Une nouvelle sorte de figure ajoute sa map, son wrapper Figure (dispose no-op, la cache possède la figure) et un cas dans _usesFigure. — _ag1, t14_

### dart/lib/src/syntax.dart
- **m28** bref/dart : dans LineSyntax, les swaps (start/end) sont relatifs au début de la ligne. Pour trouver la case d'une tâche d'une ligne en tenant compte des blocs de code, filtrer `_syntax.line(i).swaps` sur SwapKind.box/doneBox : la position dans le document est text.lineStart(i) + swap.start. — _ag1, t13_

### dart/test/
- **m40** (à_revérifier) La CI exige 95 % de couverture totale en Go et en Dart (ci.yml). La couverture s'obtient par des tests de comportement (dart/test/*_test.dart, md/html_test.go) sans modifier lib/ : par exemple md/inline.go insertAfter est couverte à 100 % par TestInlineHTML (md/html_test.go). Dans comments_test, le tearDown passe par addTearDown dans open(), ce qui permet des tests purs. — _a4, t15_

### dart/test/a11y_editor_test.dart
- **m23** bref/dart tests : pour simuler une session en lecture seule avec FakeHub (trame/testing), envelopper le DocTransport de hub.connect et ajouter 'ro': true au message 'hello' (voir _ReadOnly dans dart/test/a11y_editor_test.dart). — _ag1, t11_
- **m27** bref/dart tests avec un canvas espion : pour vérifier la couleur d'un texte peint par TextPainter, transmettre drawParagraph au canvas réel, recadrer la Picture (translate + drawPicture), puis toImageSync et `await tester.runAsync(image.toByteData)` (la police de test FlutterTest peint des glyphes pleins, donc la couleur exacte apparaît dans les pixels). Pour vérifier qu'une Figure est disposée sans hook de test, peindre la LineView sur un faux Canvas (implements Canvas + noSuchMethod qui note les appels, cf. `_Calls` dans diagram_editor_test.dart) : une DiagramFigure disposée ne fait plus aucun draw*. — _ag1, t13_

## piège

### bref.go
- **m4** Dans trame, room.flush appelle File.Encode(doc.Clone()) hors r.mu (sous saveMu), en concurrence avec Follow, puis Saved(doc, data) : dans bref.go report, un simple drapeau bodyDirty remis à false peut manquer un édit appliqué entre Clone() et Encode() s'il n'est pas couplé à une empreinte du contenu encodé (bodyHash = maphash.Bytes(hashSeed, data)). — _ag2, t2_

### dart/lib/src/editor.dart
- **m9** Dans CommentsPane._sendReply (comments_pane.dart), ne vider _reply que si _opened == thread.id après session.reply() : BrefComments.selected peut changer de façon synchrone pendant l'appel, car tout édit de texte de noteBody non émis par l'éditeur passe par BrefEditor._sessionChanged → _select → _openThreadAt ; les édits d'attributs ou de fils seuls ne sélectionnent plus rien. — _ag5, t5_
- **m19** BrefEditor (editor.dart) maintient les runs d'auteur (`_authorship`, `_AuthorshipRuns`) incrémentalement depuis les Deltas de `session.changes`, car Node.text de trame matérialise tout le Delta du Flow à chaque accès après un édit (1 Mo à chaque frappe) ; attention, `Op.retain(n, {'by': ''})` supprime l'attribut `by`. RenderNote.paint (render.dart) n'interroge que l'index des passages triés par `from` (arbre de segments `_treeMaxTo`) sur la plage visible. — _ag2, t8_
- **m22** bref/dart : flutter/material.dart n'exporte pas SemanticsBinding ; il faut importer package:flutter/semantics.dart (à placer après material.dart pour la règle directives_ordering). — _ag1, t11_

### dart/lib/src/note_syntax.dart
- **m17** Dans NoteSyntax.splice, lorsque delta != 0, les entrées déjà cachées dans _lines pour les blocs table (TableLine.first/last) et figure top-level (FigureLine.first/last) situés après le splice doivent être invalidées (_lines.fillRange(t.line, t.last + 1, null)), sinon syntax.line(i) renvoie des indices de lignes périmés. — _ag1, t7_

## contrat

### bref.go
- **m5** bref.go : `n.editors[by.ID]` est enregistré dans `Follow` (jamais dans `Check`), pour que seuls les édits acceptés et appliqués par trame soient attribués dans OnSave ; Follow évite `ot.Compose` hors `Body` ou avec un seul changement texte. Dans trame, room.flush relâche r.mu entre le clonage et Encode/Store.Save/Saved : `(*note).Encode` fige donc les auteurs dans `n.saving` (réunis à ceux d'une sauvegarde échouée, `n.editors` repart vide) et `(*note).Saved` (trame.SavedFile, appelé après Store.Save et SaveMeta réussis) livre à OnSave les auteurs figés triés, les efface et porte report (OnLinks) : aucun état « depuis la dernière sauvegarde » ne se lit en direct dans Saved, et une sauvegarde échouée ne perd ni auteurs ni liens (TestOnSaveDeliversTheAuthorsFrozenAtEncode, TestOnSaveJoinsTheAuthorsOfAFailedSave). — _a4, t2_

### dart/lib/bref.dart
- **m12** Rétrocompatibilité stricte de bref depuis la v1.0.0 (tag publié le 2026-12-04) : les API Go (v0.10.1) et Dart (v0.12.0) sont figées, donc aucune signature publique (`bref`, `bref/md`, bref.dart) ni aucun membre des 72 de `BrefStrings` (que NoteStrings override dans app) ne se renomme, ne change ni ne disparaît ; toute évolution 1.x est additive, et chaque nouveau membre de `BrefStrings` porte une valeur anglaise par défaut. Dart : garder `BrefEditor` compatible avec un enrobage externe `Semantics(container: true, textField: true, multiline: true, label: 'Message')` et marquer `figure: true` tout nouveau bloc graphique dans `blocks()` ; Go : ne dépendre que de la stdlib et de `trame`, garder `GOWORK=off` et l'échappement du HTML brut par défaut. compat_test.go, md/compat_test.go et dart/test/compat_test.dart figent ces signatures, les exports de bref.dart et les membres de `BrefStrings`. — _orchestra_

### dart/lib/src/controller.dart
- **m11** controller.dart : BrefComments._touchesMark demande un rescan des fils (_scan) pour tout Op à attributs qui n'est pas un insert, et pour tout insert portant un attribut `c.<id>`, afin qu'un undo qui restaure un passage supprimé ré-attache son fil. — _a4, t5_

### dart/lib/src/editing.dart
- **m7** editing.dart : navigation et sélection par mot sur des points de code UTF-16 entiers, sans jamais couper une paire de surrogates. host_cache.dart : HostCache borne ses caches en LRU (maxPictures = 100 images, maxLabels = 500 libellés). math/ : les boîtes TextBox libèrent leur Paragraph par dispose() (idempotent), à propager à tout nouveau conteneur de boîtes. — _a4, t4_

### dart/lib/src/editor.dart
- **m25** BrefEditor (dart/lib/src/editor.dart) est enveloppé dans un Semantics(textField, multiline, readOnly: !_editable, onTap: focus) sans label (l'hôte peut l'enrober, cf. m12), dont value n'expose le texte de la note que quand les sémantiques sont actives. Sortie clavier sans piège Tab : Ctrl+Tab / Ctrl+Maj+Tab → nextFocus/previousFocus ; Échap arme _leaving (le Tab suivant sort), désarmé par toute autre touche, _focusChanged et _pointerDown. Ctrl/Cmd+Entrée (_activate) ouvre le lien sous le curseur ou coche la tâche de la ligne, trouvée via _syntax.line(line).swaps (donc jamais dans un bloc de code) ; NoteLayout.taskAt donne la cible tactile (44 px). — _a4, t11_

### dart/lib/src/layout.dart
- **m18** layout.dart : NoteLayout suit dans `_built` les vues réellement construites (ajout dans view(), retrait dans splice, forget, answered, _dropFormula, _dropFigure, dispose), si bien que forget/answered/_dropFormula coûtent O(vues construites) ; toute nouvelle voie qui crée ou libère une vue doit tenir `_built` à jour. — _a4, t7_

### dart/lib/src/theme.dart
- **m15** theme.dart : BrefTheme.of choisit explicitement des palettes claires ou sombres (callouts, peers, series ; highlight, diffAdded et diffRemoved fondus sur colors.surface) et BrefTheme.onPeer(color) retourne noir ou blanc pour un contraste WCAG ≥ 4.5:1 : toute nouvelle couleur doit être définie pour les deux thèmes et rester lisible. — _a4, t9_

### md/html.go
- **m6** md/html.go safeURL lit le schéma avant ':' en ignorant espaces et caractères de contrôle (≤ 0x20, 0x7f), refuse javascript/vbscript/file et n'admet data: que pour data:image/(png|gif|jpeg|webp) suivi de ';' ou ',' (SVG refusé) ; les cas d'attaque sont dans md/html_test.go. md/inline.go : inlineParser.find mémoïse la dernière recherche par sous-chaîne (finds), ce qui évite l'analyse quadratique des balises HTML non fermées (<!--, <?, <![CDATA[). — _a4, t3_

### meta.go
- **m10** meta.go : ReadMeta valide et borne ce qu'il lit du store — positions en unités UTF-16 remappées sur le texte courant (newRemap), ids de fils et de messages valides, uniques et absents du document, nombres bornés (maxThreads 500, maxMessages 200, maxAnchors 64, maxName 256, maxMessage 10000), clés réparties par ot.Keys(n) : appeler ot.KeyBetween(last, "") en boucle pour des centaines de nœuds frères ferait dépasser à la clé ot.maxName (64 octets, dans trame/ot). Toute nouvelle donnée lue de metaNote doit être validée et bornée de même, avec un test dans meta_test.go. — _a4, t1_

## décision

### README.md
- **m55** bref n'a plus qu'un .md, README.md (40 lignes au plus) : CHANGELOG.md, docs/carte.md et dart/README.md supprimés le 2026-12-22 à la demande de l'humain. Publier : tag trame dans go.mod et dart/pubspec.yaml, version: de dart/pubspec.yaml, commit, git tag, sans changelog. — _ag1, t30_

### dart/
- **m34** Le code Dart de bref est formaté par `dart format` à 120 colonnes (`formatter: page_width: 120` dans dart/analysis_options.yaml) et la CI le contrôle (`dart format --output=none --set-exit-if-changed .`, Flutter épinglé 3.47.4) ; décision de l'humain du 2026-12-03. Toute modification Dart ultérieure doit passer `cd dart && dart format .` avant commit. — _orchestra_

### dart/lib/src/diagram/
- **m3** (à_revérifier) (dormante : jamais utile, 0/8) Décision produit bref 1.0 (humain, 2026-12-01) : les diagrammes (« Diagrams come next ») utilisent un sous-ensemble Mermaid dans les blocs clôturés ```mermaid et ```diagram, couvrant les organigrammes (flowchart/graph TD/LR/BT/RL) et les diagrammes de séquence (sequenceDiagram), rendus à 100 % en pur Dart/Canvas sans WebView, avec repli en code brut si invalide et entrées figure: true dans le menu `/`. — _orchestra_

## préférence
- **m21** (dormante : jamais utile, 0/8) Depuis le 2026-12-03, l'humain veut que le sous-système bref tourne sur le harness claude (opus pour l'orchestra et les agents, sonnet pour les subagents, le lead et le librarian) et non plus sur agy/Gemini : les nouvelles tâches de bref se profilent en claude (opus ou sonnet). — _orchestra_
