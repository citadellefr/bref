# Mémoire du projet (export a4)

Vue générée par a4 — ne pas éditer (outils remember / forget, `a4 mem`, panneau Mémoire).

## convention

### dart/
- **m54** Dans bref, les builds, tests et analyses passent par forge (demande de l'humain du 2026-12-06). Toutes les commandes se lancent depuis la racine du dépôt ou du worktree, et ce sont aussi les lignes check:. Go (~25 s) : `forge run -- nix shell nixpkgs#go nixpkgs#gcc -c sh -c 'GOWORK=off go vet . ./md && GOWORK=off go test -race . ./md'`. Dart, analyse et tests (~1 min ; prévoir un timeout de 600000 ms) : `forge run -- nix shell nixpkgs#flutter -c sh -c 'cd dart && flutter analyze && flutter test test -r failures-only'`. Format : `forge run -- nix shell nixpkgs#flutter -c sh -c 'cd dart && dart format --output=none --set-exit-if-changed .'`. Pour cibler un seul test, écrire le chemin avant les options (`flutter test test/x_test.dart -r failures-only`) et lister `. ./md` plutôt que `./...` : test_guard refuse les autres formes. Un `go build` lancé sur forge depuis un worktree demande `-buildvcs=false`. — _orchestra_

## piège

### dart/lib/src/host.dart
- **m57** Éditeur Dart de bref : ne pas prendre `file` comme schéma dans `BrefHost.schemes`, Dart lit `file:9` comme `file:///9`. Le commentaire de `schemes` (dart/lib/src/host.dart) le cite pourtant en exemple : à corriger à la prochaine modification de ce fichier. app utilise `user` et `urn`. — _orchestra_

## contrat

### bref.go
- **m5** bref.go : `n.editors[by.ID]` est enregistré dans `Follow` (jamais dans `Check`), pour que seuls les édits acceptés et appliqués par trame soient attribués dans OnSave ; Follow évite `ot.Compose` hors `Body` ou avec un seul changement texte. Dans trame, room.flush relâche r.mu entre le clonage et Encode/Store.Save/Saved : `(*note).Encode` fige donc les auteurs dans `n.saving` (réunis à ceux d'une sauvegarde échouée, `n.editors` repart vide) et `(*note).Saved` (trame.SavedFile, appelé après Store.Save et SaveMeta réussis) livre à OnSave les auteurs figés triés, les efface et porte report (OnLinks) : aucun état « depuis la dernière sauvegarde » ne se lit en direct dans Saved, et une sauvegarde échouée ne perd ni auteurs ni liens (TestOnSaveDeliversTheAuthorsFrozenAtEncode, TestOnSaveJoinsTheAuthorsOfAFailedSave). — _a4, t2_

### dart/lib/bref.dart
- **m12** Rétrocompatibilité stricte de bref depuis la v1.0.0 (tag publié le 2026-12-04) : aucune signature publique Go (`bref`, `bref/md`) ou Dart (bref.dart), ni aucun membre de `BrefStrings` (que NoteStrings override dans app), ne se renomme, ne change ni ne disparaît ; toute évolution 1.x est additive, et chaque nouveau membre de `BrefStrings` porte une valeur anglaise par défaut. Dart : garder `BrefEditor` compatible avec un enrobage externe `Semantics(container: true, textField: true, multiline: true, label: 'Message')` et marquer `figure: true` tout nouveau bloc graphique dans `blocks()` ; Go : ne dépendre que de la stdlib et de `trame`, garder `GOWORK=off` et l'échappement du HTML brut par défaut. compat_test.go, md/compat_test.go et dart/test/compat_test.dart figent ces signatures, mais le test Dart ne couvre les membres de `BrefStrings` que jusqu'à la v0.12.0 (`flowchart`, `sequenceDiagram`, `step` et `message`, ajoutés ensuite, n'y figurent pas et sont figés aussi). — _orchestra_

## décision

### README.md
- **m55** bref n'a plus qu'un .md, README.md (40 lignes au plus) : CHANGELOG.md, docs/carte.md et dart/README.md supprimés le 2026-12-22 à la demande de l'humain. Publier : tag trame dans go.mod et dart/pubspec.yaml, version: de dart/pubspec.yaml, commit, git tag, sans changelog. — _ag1, t30_

## préférence
- **m58** Le sous-système bref tourne sur le harness claude (pas agy/Gemini). Depuis le 2026-12-25, l'humain veut moins d'opus : sonnet pour les tâches de tous les jours (corrections courantes, mises à jour, contrôles, documents), opus seulement pour celles qui demandent de la réflexion ou sont importantes (sécurité, architecture, migrations de données) et pour le design ou l'UI. Le modèle par défaut des agents étant opus, model et effort s'écrivent explicitement dans chaque tâche. — _orchestra_
