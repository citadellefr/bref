# Bref

Collaborative Markdown notes: a Go package that hosts them on
[trame](https://github.com/citadellefr/trame), and a Flutter editor (`dart/`).
MIT license.

```go
hub := bref.NewHub(store, bref.Options{})

// in the handler of an authorized WebSocket
err := hub.Serve(ctx, conn, "notes/meeting.md", trame.Peer{ID: "42", Name: "Alice", Client: clientID})
```

```dart
final session = DocSession(
  webSocketConnector((clientId) async => Uri.parse('wss://example.com/note?client=$clientId')),
)..start();

BrefEditor(session: session);
```

## Pitfalls

- The public 1.x API is frozen, additive changes only (`compat_test.go`,
  `md/compat_test.go`, `dart/test/compat_test.dart`).
- In a Citadelle checkout, run Go with `GOWORK=off`: its `go.work` does not
  list bref.
- `go test ./md -update` rewrites `testdata/md/vectors.json`, which the Dart
  parser replays.
- Test the editor with `flutter test`, not `dart test`.
- The trame tag is set in two places: `go.mod` and the `ref:` of
  `dart/pubspec.yaml`.
- For a local trame, use an untracked `dart/pubspec_overrides.yaml`.
