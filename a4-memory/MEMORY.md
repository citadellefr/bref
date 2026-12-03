# Mémoire du projet (export a4)

Vue générée par a4 — ne pas éditer (outils remember / forget, `a4 mem`, panneau Mémoire).

## convention

### bref.go
- **m2** (à_revérifier) (dormante : jamais utile, 0/8) Tests dans bref (Dart et Go) — Dart : créer une fois `/data/tmp/app-env.sh` via `TMPDIR=/data/tmp nix-shell /home/me/Code/Citadelle/app/shell.nix --run 'export -p' > /data/tmp/app-env.sh`, puis lancer `cd dart && bash -c '. /data/tmp/app-env.sh; export TMPDIR=/data/tmp; flutter analyze && flutter test test/<fichier>.dart'`. Go : toujours `GOWORK=off go vet . ./md` et `GOWORK=off go test -race . ./md` (lister `. ./md` et `test/<fichier>.dart` explicitement pour rester compatible avec test_guard). — _orchestra_

### dart/lib/src/editor.dart
- **m13** (à_revérifier) BrefEditor distingue ses propres édits (_local autour de _edit/_replaceAll), les édits distants (flux synchrone _session.authored -> _remoteEdit) et les édits locaux externes (session.undo/redo/restoreText résolus dans _sessionChanged via _pending) ; _pending n'est posé que si le texte de noteBody a effectivement changé (splice != null), évitant tout _select intempestif sur les édits d'attributs seuls ou de fils de commentaires. — _ag6, t6_

### dart/lib/src/syntax.dart
- **m28** bref/dart : dans LineSyntax, les swaps (start/end) sont relatifs au début de la ligne. Pour trouver la case d'une tâche d'une ligne en tenant compte des blocs de code, filtrer `_syntax.line(i).swaps` sur SwapKind.box/doneBox : la position dans le document est text.lineStart(i) + swap.start. — _ag1, t13_

### dart/test/a11y_editor_test.dart
- **m23** bref/dart tests : pour simuler une session en lecture seule avec FakeHub (trame/testing), envelopper le DocTransport de hub.connect et ajouter 'ro': true au message 'hello' (voir _ReadOnly dans dart/test/a11y_editor_test.dart). — _ag1, t11_
- **m27** bref/dart tests : pour vérifier la couleur d'un texte peint par TextPainter sur un canvas espion, transmettre drawParagraph au canvas réel, recadrer la Picture (translate + drawPicture), puis toImageSync et `await tester.runAsync(image.toByteData)`. La police de test (FlutterTest) peint des glyphes pleins, donc la couleur exacte de l'encre apparaît dans les pixels. — _ag1, t13_

## piège

### (général)
- **m24** Hook test-guard a4 : 'flutter test -r failures-only fichier' est refusé (le motif voit 'flutter test -') ; écrire 'flutter test test/x_test.dart -r failures-only' avec le fichier en premier. — _ag1, t11_

### bref.go
- **m4** Dans trame.Hub, room.flush appelle File.Encode(doc.Clone()) hors r.mu (sous saveMu), en concurrence avec Follow : un simple drapeau bodyDirty remis à false dans Encode peut manquer un édit appliqué entre Clone() et Encode() s'il n'est pas couplé à une empreinte du contenu encodé (maphash.Bytes). — _ag2, t2_

### dart/lib/src/editor.dart
- **m9** (à_revérifier) Dans BrefEditor._changed (editor.dart:342), tout Edit non émis par l'éditeur (y compris session.reply qui ne touche pas noteBody) appelle _select -> _openThreadAt(_marks.extent), ce qui peut changer BrefComments.selected de façon synchrone pendant session.reply() ; dans CommentsPane._sendReply, ne vider _reply que si _opened == thread.id après session.reply(). — _ag5, t5_
- **m19** (à_revérifier) (dormante : jamais utile, 0/8) Dans trame, Node.text (`_flow?.delta`) matérialise tout le Delta du Flow à chaque accès après un édit ; côté éditeur, maintenir les runs d'attributs (`by`) incrémentalement depuis les Deltas de `session.changes` évite de reconstruire un Delta de 1 Mo à chaque frappe (attention : `Op.retain(n, {'by': ''})` supprime l'attribut `by`). — _ag2, t8_
- **m22** bref/dart : flutter/material.dart n'exporte pas SemanticsBinding ; il faut importer package:flutter/semantics.dart (à placer après material.dart pour la règle directives_ordering). — _ag1, t11_

### dart/lib/src/note_syntax.dart
- **m17** Dans NoteSyntax.splice, lorsque delta != 0, les entrées déjà cachées dans _lines pour les blocs table (TableLine.first/last) et figure top-level (FigureLine.first/last) situés après le splice doivent être invalidées (_lines.fillRange(t.line, t.last + 1, null)), sinon syntax.line(i) renvoie des indices de lignes périmés. — _ag1, t7_

### meta.go
- **m8** Dans trame/ot, appeler ot.KeyBetween(last, "") en boucle pour créer des centaines de nœuds frères fait croître la longueur de clé au-delà de ot.maxName (64 octets) ; utiliser ot.Keys(n) pour répartir uniformément n clés courtes lors du chargement en masse. — _ag1, t1_

## contrat

### bref.go
- **m1** (à_revérifier) (dormante : jamais utile, 0/8) Rétrocompatibilité stricte bref 1.0 (côté Go / server) : conserver toutes les signatures publiques de `bref` et `bref/md`, ne dépendre que de la stdlib et de `trame`, garder `GOWORK=off` et l'échappement du HTML brut par défaut. — _orchestra_
- **m5** Dans `bref.go`, `n.editors[by.ID]` est enregistré dans `Follow` (et jamais dans `Check`) afin que seuls les édits acceptés et appliqués par `trame` soient attribués dans `OnSave`, y compris ceux hors `Body` ou sans édit dérivé (`more`) ; `Follow` évite aussi `ot.Compose` hors `Body` ou lorsqu'il n'y a qu'un seul changement texte sur `Body`. — _a4, t2_

### dart/lib/bref.dart
- **m12** Rétrocompatibilité stricte bref 1.0 (côté Dart / app) : ne jamais renommer, modifier ou supprimer les 62 membres existants de `BrefStrings` (tout ajout doit avoir une valeur par défaut), garder `BrefEditor` compatible avec un enrobage externe `Semantics(container: true, textField: true, multiline: true, label: 'Message')`, et marquer `figure: true` tout nouveau bloc graphique dans `blocks()`. — _orchestra_

## décision

### dart/lib/src/diagram/
- **m3** (à_revérifier) (dormante : jamais utile, 0/8) Décision produit bref 1.0 (humain, 2026-12-01) : les diagrammes (« Diagrams come next ») utilisent un sous-ensemble Mermaid dans les blocs clôturés ```mermaid et ```diagram, couvrant les organigrammes (flowchart/graph TD/LR/BT/RL) et les diagrammes de séquence (sequenceDiagram), rendus à 100 % en pur Dart/Canvas sans WebView, avec repli en code brut si invalide et entrées figure: true dans le menu `/`. — _orchestra_

## préférence
- **m21** Depuis le 2026-12-03, l'humain veut que le sous-système bref tourne sur le harness claude (opus pour l'orchestra et les agents, sonnet pour les subagents, le lead et le librarian) et non plus sur agy/Gemini : les nouvelles tâches de bref se profilent en claude (opus ou sonnet). — _orchestra_
