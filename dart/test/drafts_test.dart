import 'package:bref/bref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trame/testing.dart';

class _Drafts implements DocDrafts {
  String? kept;

  @override
  Future<String?> load() async => kept;

  @override
  Future<void> save(String draft) async => kept = draft;

  @override
  Future<void> clear() async => kept = null;
}

void main() {
  late FakeHub hub;
  late _Drafts drafts;

  setUp(() {
    hub = FakeHub('one\ntwo');
    drafts = _Drafts();
  });

  Future<DocSession> open({String? clientId}) async {
    final s = DocSession(hub.connect, clientId: clientId, drafts: drafts, draftDelay: const Duration(hours: 1))
      ..start();
    await pumpEventQueue();
    await hub.settle();
    return s;
  }

  Future<void> goOffline() async {
    await hub.links.single.drop();
    await pumpEventQueue();
  }

  test('what is typed offline is kept on dispose and restored by the next session', () async {
    final a = await open(clientId: 'a');
    await goOffline();
    a.replace(3, 3, ' (a)');
    expect(drafts.kept, isNull);
    a.dispose();
    await pumpEventQueue();
    expect(drafts.kept, contains(' (a)'));

    final b = await open();
    expect(b.text, 'one (a)\ntwo');
    expect(b.clientId, 'a');
    expect(hub.text, 'one (a)\ntwo');
    b.dispose();
  });

  test('flushDraft keeps the draft without dispose; an empty or synced one is cleared', () async {
    final s = await open();
    await s.flushDraft();
    expect(drafts.kept, isNull);

    await goOffline();
    s.replace(3, 3, ' (a)');
    await s.flushDraft();
    expect(drafts.kept, contains(' (a)'));

    s.undo();
    s.redo();
    s.undo();
    await s.flushDraft();
    expect(drafts.kept, isNotNull, reason: 'the hub has not confirmed the undo');

    s.retry();
    await pumpEventQueue();
    await hub.settle();
    expect(hub.text, 'one\ntwo');
    await s.flushDraft();
    expect(drafts.kept, isNull);
    s.dispose();
  });

  test('a corrupted draft is told in rejections, then cleared', () async {
    drafts.kept = '{"base":';
    final s = DocSession(hub.connect, drafts: drafts)..start();
    final rejected = <String>[];
    s.rejections.listen(rejected.add);
    await pumpEventQueue();
    await hub.settle();
    expect(rejected.single, contains('FormatException'));
    expect(drafts.kept, isNull);
    expect(s.text, 'one\ntwo');
    s.dispose();
  });
}
