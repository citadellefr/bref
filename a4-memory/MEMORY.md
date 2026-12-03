# Mémoire du projet (export a4)

Vue générée par a4 — ne pas éditer (outils remember / forget, `a4 mem`, panneau Mémoire).

## convention

### bref.go
- **m2** (à_revérifier) (dormante : jamais utile, 0/8) Tests dans bref (Dart et Go) — Dart : créer une fois `/data/tmp/app-env.sh` via `TMPDIR=/data/tmp nix-shell /home/me/Code/Citadelle/app/shell.nix --run 'export -p' > /data/tmp/app-env.sh`, puis lancer `cd dart && bash -c '. /data/tmp/app-env.sh; export TMPDIR=/data/tmp; flutter analyze && flutter test test/<fichier>.dart'`. Go : toujours `GOWORK=off go vet . ./md` et `GOWORK=off go test -race . ./md` (lister `. ./md` et `test/<fichier>.dart` explicitement pour rester compatible avec test_guard). — _orchestra_

### dart/lib/src/editor.dart
- **m13** (à_revérifier) BrefEditor distingue ses propres édits (_local autour de _edit/_replaceAll), les édits distants (flux synchrone _session.authored -> _remoteEdit) et les édits locaux externes (session.undo/redo/restoreText résolus dans _sessionChanged via _pending) ; _pending n'est posé que si le texte de noteBody a effectivement changé (splice != null), évitant tout _select intempestif sur les édits d'attributs seuls ou de fils de commentaires. — _ag6, t6_

### dart/lib/src/layout.dart
- **m31** (à_revérifier) layout.dart : les figures en cache par source (charts, diagrammes) passent par NoteLayout._cached(map, source, make) (LRU borné _maxFigures=100, dispose + _dropFigure des vues). Le setter `width` ne vide que les charts (_clearCharts : ChartFigure se construit à la largeur) ; les restyles passent par _clearFigures (charts et diagrammes). Une nouvelle sorte de figure ajoute sa map, son wrapper Figure (dispose no-op, la cache possède la figure) et un cas dans _usesFigure. — _ag1, t14_

### dart/lib/src/syntax.dart
- **m28** (à_revérifier) bref/dart : dans LineSyntax, les swaps (start/end) sont relatifs au début de la ligne. Pour trouver la case d'une tâche d'une ligne en tenant compte des blocs de code, filtrer `_syntax.line(i).swaps` sur SwapKind.box/doneBox : la position dans le document est text.lineStart(i) + swap.start. — _ag1, t13_

### dart/test/a11y_editor_test.dart
- **m23** (à_revérifier) bref/dart tests : pour simuler une session en lecture seule avec FakeHub (trame/testing), envelopper le DocTransport de hub.connect et ajouter 'ro': true au message 'hello' (voir _ReadOnly dans dart/test/a11y_editor_test.dart). — _ag1, t11_
- **m27** (à_revérifier) bref/dart tests : pour vérifier la couleur d'un texte peint par TextPainter sur un canvas espion, transmettre drawParagraph au canvas réel, recadrer la Picture (translate + drawPicture), puis toImageSync et `await tester.runAsync(image.toByteData)`. La police de test (FlutterTest) peint des glyphes pleins, donc la couleur exacte de l'encre apparaît dans les pixels. — _ag1, t13_

## piège

### bref.go
- **m4** (à_revérifier) Dans trame, room.flush appelle File.Encode(doc.Clone()) hors r.mu (sous saveMu), en concurrence avec Follow, puis Saved(doc, data) : dans bref.go report, un simple drapeau bodyDirty remis à false peut manquer un édit appliqué entre Clone() et Encode() s'il n'est pas couplé à une empreinte du contenu encodé (bodyHash = maphash.Bytes(hashSeed, data)). — _ag2, t2_
- **m43** (à_revérifier) (dormante : jamais utile, 0/8) Dans trame room.flush, r.mu est relâché entre le clonage du document et Encode/Store.Save/Saved : des éditions (et donc des appels à (*note).Check de bref) peuvent survenir pendant la sauvegarde. Tout état « depuis la dernière sauvegarde » (auteurs, liens) doit être figé à Encode et livré à Saved, jamais lu en direct dans Saved. — _orchestra_

### dart/lib/src/editor.dart
- **m9** (à_revérifier) Dans CommentsPane._sendReply (comments_pane.dart:124), ne vider _reply que si _opened == thread.id après session.reply() : BrefComments.selected peut changer de façon synchrone pendant l'appel, car tout édit de texte de noteBody non émis par l'éditeur passe par BrefEditor._sessionChanged → _select → _openThreadAt ; les édits d'attributs ou de fils seuls ne sélectionnent plus rien. — _ag5, t5_
- **m19** (à_revérifier) (dormante : jamais utile, 0/8) Dans trame, Node.text (`_flow?.delta`) matérialise tout le Delta du Flow à chaque accès après un édit : BrefEditor maintient donc les runs d'auteur (`by`, `_authorship` de type _AuthorshipRuns dans editor.dart) incrémentalement depuis les Deltas de `session.changes` au lieu de relire le Delta d'1 Mo à chaque frappe (attention : `Op.retain(n, {'by': ''})` supprime l'attribut `by`). De même RenderNote.paint (render.dart) n'interroge qu'un index des passages (triés par `from`, arbre de segments `_treeMaxTo`) sur la plage visible. — _ag2, t8_
- **m22** (à_revérifier) bref/dart : flutter/material.dart n'exporte pas SemanticsBinding ; il faut importer package:flutter/semantics.dart (à placer après material.dart pour la règle directives_ordering). — _ag1, t11_

### dart/lib/src/note_syntax.dart
- **m17** (à_revérifier) Dans NoteSyntax.splice, lorsque delta != 0, les entrées déjà cachées dans _lines pour les blocs table (TableLine.first/last) et figure top-level (FigureLine.first/last) situés après le splice doivent être invalidées (_lines.fillRange(t.line, t.last + 1, null)), sinon syntax.line(i) renvoie des indices de lignes périmés. — _ag1, t7_

### dart/test/
- **m24** Hook test-guard a4 : refuse `flutter test` quand une option précède le chemin (`flutter test -r failures-only x_test.dart`, `flutter test --update-goldens …`) ou quand il n'y a aucun chemin. Écrire le chemin en premier : `flutter test test/x_test.dart -r failures-only` ; pour la suite complète, passer le dossier : `flutter test test -r failures-only` (depuis dart/, après `. /data/tmp/app-env.sh; export TMPDIR=/data/tmp`). — _ag1, t11_

### dart/test/diagram_editor_test.dart
- **m32** (à_revérifier) (dormante : jamais utile, 0/8) bref/dart tests : pour vérifier qu'une Figure est disposée sans hook de test, peindre la LineView sur un faux Canvas (implements Canvas + noSuchMethod qui note les appels) : une DiagramFigure disposée ne fait plus aucun draw*. — _ag1, t14_

### meta.go
- **m8** Dans trame/ot, appeler ot.KeyBetween(last, "") en boucle pour créer des centaines de nœuds frères fait croître la longueur de clé au-delà de ot.maxName (64 octets) ; utiliser ot.Keys(n) pour répartir uniformément n clés courtes lors du chargement en masse. — _ag1, t1_

## contrat

### bref.go
- **m1** (à_revérifier) (dormante : jamais utile, 0/8) Rétrocompatibilité stricte bref 1.0 (côté Go / server) : conserver toutes les signatures publiques de `bref` et `bref/md`, ne dépendre que de la stdlib et de `trame`, garder `GOWORK=off` et l'échappement du HTML brut par défaut. — _orchestra_
- **m5** (à_revérifier) bref.go : `n.editors[by.ID]` est enregistré dans `Follow` (jamais dans `Check`) pour que seuls les édits acceptés et appliqués par trame soient attribués dans OnSave, y compris ceux hors `Body` ou sans édit dérivé (`more`) ; Follow évite `ot.Compose` hors `Body` ou avec un seul changement texte sur `Body`. Depuis trame v0.6.0, `(*note).Encode` ne fait qu'encoder : `(*note).Saved(doc, data)` (trame.SavedFile, appelé par room.flush une fois Store.Save et SaveMeta réussis) porte report (OnLinks), OnSave et la remise à zéro de `editors`, si bien qu'une sauvegarde échouée ne perd ni auteurs ni liens. — _a4, t2_

### dart/lib/bref.dart
- **m12** (à_revérifier) Rétrocompatibilité stricte bref 1.0 (côté Dart / app) : ne jamais renommer, modifier ou supprimer un membre existant de `BrefStrings` (tout ajout doit avoir une valeur par défaut), garder `BrefEditor` compatible avec un enrobage externe `Semantics(container: true, textField: true, multiline: true, label: 'Message')`, et marquer `figure: true` tout nouveau bloc graphique dans `blocks()`. — _orchestra_
- **m50** Depuis le 2026-12-03 (t1333 du principal), server (go.mod) et app (pubspec, git ref v0.12.0, path dart) épinglent bref v0.12.0. La référence de rétrocompatibilité est donc le tag v0.12.0 : toutes les signatures Go et Dart publiques et tous les membres de BrefStrings de la v0.12.0, que NoteStrings override dans app. loffice v1.1.0 épingle trame Dart à la ref v0.5.1 : pour résoudre app contre un bref qui exige trame v0.6.0, il faut un dependency_overrides de trame, ce qui relève du principal. — _orchestra_

### dart/lib/src/controller.dart
- **m11** (à_revérifier) controller.dart : BrefComments._touchesMark demande un rescan des fils (_scan) pour tout Op à attributs qui n'est pas un insert, et pour tout insert portant un attribut `c.<id>`, afin qu'un undo qui restaure un passage supprimé ré-attache son fil. — _a4, t5_

### dart/lib/src/editing.dart
- **m7** (à_revérifier) editing.dart : navigation et sélection par mot sur des points de code UTF-16 entiers, sans jamais couper une paire de surrogates. host_cache.dart : HostCache borne ses caches en LRU (maxPictures = 100 images, maxLabels = 500 libellés). math/ : les boîtes TextBox libèrent leur Paragraph par dispose() (idempotent), à propager à tout nouveau conteneur de boîtes. — _a4, t4_

### dart/lib/src/editor.dart
- **m25** (à_revérifier) BrefEditor (dart/lib/src/editor.dart) est enveloppé dans un Semantics(textField, multiline, readOnly: !_editable, onTap: focus) sans label (l'hôte peut l'enrober, cf. m12), dont value n'expose le texte de la note que quand les sémantiques sont actives. Sortie clavier sans piège Tab : Ctrl+Tab / Ctrl+Maj+Tab → nextFocus/previousFocus ; Échap arme _leaving (le Tab suivant sort), désarmé par toute autre touche, _focusChanged et _pointerDown. Ctrl/Cmd+Entrée (_activate) ouvre le lien sous le curseur ou coche la tâche de la ligne, trouvée via _syntax.line(line).swaps (donc jamais dans un bloc de code) ; NoteLayout.taskAt donne la cible tactile (44 px). — _a4, t11_

### dart/lib/src/layout.dart
- **m18** (à_revérifier) (dormante : jamais utile, 0/8) layout.dart : NoteLayout suit dans `_built` les vues réellement construites (ajout dans view(), retrait dans splice, forget, answered, _dropFormula, _dropFigure, dispose), si bien que forget/answered/_dropFormula coûtent O(vues construites) ; toute nouvelle voie qui crée ou libère une vue doit tenir `_built` à jour. — _a4, t7_

### dart/lib/src/theme.dart
- **m15** (dormante : jamais utile, 0/8) theme.dart : BrefTheme.of choisit explicitement des palettes claires ou sombres (callouts, peers, series ; highlight, diffAdded et diffRemoved fondus sur colors.surface) et BrefTheme.onPeer(color) retourne noir ou blanc pour un contraste WCAG ≥ 4.5:1 : toute nouvelle couleur doit être définie pour les deux thèmes et rester lisible. — _a4, t9_

### md/html.go
- **m6** md/html.go safeURL lit le schéma avant ':' en ignorant espaces et caractères de contrôle (≤ 0x20, 0x7f), refuse javascript/vbscript/file et n'admet data: que pour data:image/(png|gif|jpeg|webp) suivi de ';' ou ',' (SVG refusé) ; les cas d'attaque sont dans md/html_test.go. md/inline.go : inlineParser.find mémoïse la dernière recherche par sous-chaîne (finds), ce qui évite l'analyse quadratique des balises HTML non fermées (<!--, <?, <![CDATA[). — _a4, t3_

### meta.go
- **m10** meta.go : ReadMeta valide et borne ce qu'il lit du store — positions en unités UTF-16 remappées sur le texte courant (newRemap), ids de fils et de messages valides, uniques et absents du document, nombres bornés (maxThreads 500, maxMessages 200, maxAnchors 64, maxName 256, maxMessage 10000), clés réparties par ot.Keys. Toute nouvelle donnée lue de metaNote doit être validée et bornée de même, avec un test dans meta_test.go. — _a4, t1_

## décision

### dart/
- **m34** (à_revérifier) Le code Dart de bref est formaté par `dart format` à 120 colonnes (`formatter: page_width: 120` dans dart/analysis_options.yaml) et la CI le contrôle (`dart format --output=none --set-exit-if-changed .`, Flutter épinglé 3.47.4) ; décision de l'humain du 2026-12-03. Toute modification Dart ultérieure doit passer `cd dart && dart format .` avant commit. — _orchestra_

### dart/lib/src/diagram/
- **m3** (à_revérifier) (dormante : jamais utile, 0/8) Décision produit bref 1.0 (humain, 2026-12-01) : les diagrammes (« Diagrams come next ») utilisent un sous-ensemble Mermaid dans les blocs clôturés ```mermaid et ```diagram, couvrant les organigrammes (flowchart/graph TD/LR/BT/RL) et les diagrammes de séquence (sequenceDiagram), rendus à 100 % en pur Dart/Canvas sans WebView, avec repli en code brut si invalide et entrées figure: true dans le menu `/`. — _orchestra_

## préférence
- **m21** (dormante : jamais utile, 0/8) Depuis le 2026-12-03, l'humain veut que le sous-système bref tourne sur le harness claude (opus pour l'orchestra et les agents, sonnet pour les subagents, le lead et le librarian) et non plus sur agy/Gemini : les nouvelles tâches de bref se profilent en claude (opus ou sonnet). — _orchestra_
