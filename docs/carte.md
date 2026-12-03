# Carte de bref

## But et place
Notes Markdown éditées à plusieurs en temps réel : analyseur Markdown Go (CommonMark + GFM), hub de notes
au-dessus de trame, éditeur Flutter (maths, graphiques, commentaires, historique).
Dépend de **trame** (Go : `go.mod` ; Dart : `ref:` de `dart/pubspec.yaml`, les deux tags peuvent différer ; tous deux à v0.6.0).
Dépendants : **server** (`go.mod`) et **app** (`pubspec.yaml`, `ref:`).

## Arborescence
- `.` : paquet Go `bref`, hub de notes (`bref.go`), fils de commentaires et métadonnées (`meta.go`).
- `md/` : analyseur Markdown Go (blocs, inline, tableaux, HTML), tests de spécification et fuzz.
- `testdata/md/` : cas de référence rejoués par Go et Dart.
- `dart/lib/src/` : éditeur Flutter ; `md/` analyseur Dart, `math/` formules, `chart/` graphiques,
  `diagram/` moteur Mermaid ; les blocs `mermaid` et `diagram` sont dessinés dans l'éditeur.

## Où est X ?
- Session (liaison au hub) : celle de trame, `trame/dart/lib/src/session.dart` ; note sans hub : `localNote` (`dart/lib/src/local.dart`)
- Curseurs des autres : `_session.presence` lu dans `dart/lib/src/editor.dart`, dessinés par `dart/lib/src/render.dart` (`PeerMark`) ; trames : `trame/frames.go`
- Commentaires : état partagé `BrefComments` (`dart/lib/src/controller.dart`), métadonnées Go `meta.go`
- Réponses du `BrefHost` (images, libellés) mises en cache : `dart/lib/src/host_cache.dart`
- Format sur le fil : celui de trame (`trame/README.md` § Protocol) ; texte = nœud `body` (`Body` dans `bref.go`)
- Analyseur Markdown Go / Dart : `md/block.go`, `md/inline.go` / `dart/lib/src/md/block.dart`, `dart/lib/src/md/inline.dart`
- Éditeur et rendu : `dart/lib/src/editor.dart`, `dart/lib/src/render.dart`

## Construire et tester vite
Go, toujours avec `GOWORK=off` (le go.work de Citadelle ne liste pas bref) :
- `GOWORK=off go vet . ./md` ; `GOWORK=off go test -race . ./md` (test_guard d'a4 refuse un motif en `/...`)
- un test : `GOWORK=off go test -run TestCommonMark ./md`
- vecteurs Go → Dart : `GOWORK=off go test ./md -update` réécrit `testdata/md/vectors.json`
Dart : `flutter test`, pas `dart test`, via le shell.nix d'app (`../../app/shell.nix` depuis `dart/`, dans un checkout de Citadelle) :
- `cd dart && TMPDIR=/data/tmp nix-shell ../../app/shell.nix --run 'flutter analyze && flutter test test/md_test.dart'` (~1 min, nix-shell compris)
- voie rapide (environnement sourcé, sans nix-shell à chaque commande) : `app/docs/carte.md` de Citadelle
- banc : `BREF_BENCH=1 flutter test test/bench_test.dart`
Contre un trame local : `dart/pubspec_overrides.yaml` non suivi (`dependency_overrides`).

## CI et commandes locales
`.github/workflows/ci.yml` lance deux jobs :
- Go : `go vet`, `gofmt`, `go test -race` avec couverture Go ≥ 95 %, benchmark `Keystroke`.
- Flutter : `flutter analyze`, `flutter test` avec couverture Dart ≥ 95 %, benchmarks `BREF_BENCH=1`,
  test Web sous Chrome (`test/clipboard_web_test.dart`), contrôle `dart format` à 120 colonnes
  (`page_width: 120` dans `dart/analysis_options.yaml`).

En local : `GOWORK=off go test -race ./...` puis, dans `dart/`, `flutter analyze` et `flutter test test`.

## Publier
Rien n'est poussé sans l'humain. 1. Si trame change, passer son tag dans `go.mod` et
`dart/pubspec.yaml`. 2. Entrée en tête de `CHANGELOG.md`. 3. `version:` de `dart/pubspec.yaml`.
4. Commit puis `git tag vX.Y.Z`. 5. Server (`go.mod`) et app (`pubspec.yaml`) changent ensuite leur version.

## Renvois
`README.md` (principes, API publique : serveur, client, blocs, maths, graphiques, diagrammes, Markdown, tests), `CHANGELOG.md`.
