import 'dart:ui' as ui;

import 'package:bref/src/host.dart';
import 'package:bref/src/host_cache.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ui.Image sample;

  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 2, 2), Paint());
    sample = await recorder.endRecording().toImage(2, 2);
  });

  tearDownAll(() => sample.dispose());

  ImageInfo makeInfo({double scale = 1.0}) => ImageInfo(image: sample.clone(), scale: scale);

  test('evicts least-recently-used pictures, removing listeners and disposing ImageInfo', () {
    final completers = <String, _TestCompleter>{};
    final host = _TestHost(
      onImage: (uri) {
        final key = uri.toString();
        final c = _TestCompleter();
        completers[key] = c;
        return _TestProvider(c);
      },
    );
    final cache = HostCache(host, onChanged: (_) {}, onFrame: () {});
    addTearDown(cache.dispose);

    final infos = <String, ImageInfo>{};
    for (var i = 0; i < HostCache.maxPictures; i++) {
      final dest = 'drive:$i';
      expect(cache.picture(dest), isNull);
      completers[dest]!.emit(makeInfo());
      infos[dest] = cache.picture(dest)!;
      expect(infos[dest]!.image.debugDisposed, isFalse);
      expect(completers[dest]!.activeListeners, 1);
    }

    // Touch drive:0 so drive:1 becomes least-recently-used.
    expect(cache.picture('drive:0'), same(infos['drive:0']));
    expect(host.imageCalls['drive:0'], 1);

    // Adding one more entry evicts drive:1, not drive:0.
    cache.picture('drive:${HostCache.maxPictures}');
    expect(completers['drive:1']!.activeListeners, 0);
    expect(infos['drive:1']!.image.debugDisposed, isTrue);
    expect(completers['drive:0']!.activeListeners, 1);
    expect(infos['drive:0']!.image.debugDisposed, isFalse);

    // Evicted entry is fetched again; kept entry is served from cache.
    expect(cache.picture('drive:0'), same(infos['drive:0']));
    expect(host.imageCalls['drive:0'], 1);
    cache.picture('drive:1');
    expect(host.imageCalls['drive:1'], 2);
  });

  test('evicts least-recently-used labels', () async {
    final host = _TestHost(
      onDescribe: (uri) async => LinkLabel('label:$uri'),
    );
    final cache = HostCache(host, onChanged: (_) {}, onFrame: () {});
    addTearDown(cache.dispose);

    for (var i = 0; i < HostCache.maxLabels; i++) {
      cache.label('user:$i');
    }
    await Future<void>.delayed(Duration.zero);

    // Promote user:0 so user:1 is least-recently-used.
    expect(cache.label('user:0')?.text, 'label:user:0');
    expect(host.describeCalls['user:0'], 1);

    // Inserting one more evicts user:1, keeps user:0.
    cache.label('user:${HostCache.maxLabels}');
    expect(cache.label('user:0')?.text, 'label:user:0');
    expect(host.describeCalls['user:0'], 1);

    expect(cache.label('user:1'), isNull);
    expect(host.describeCalls['user:1'], 2);
  });

  test('retries pictures after transient stream error while still caching direct null', () {
    final changed = <String>[];
    final completers = <_TestCompleter>[];
    var failNext = true;
    final host = _TestHost(
      onImage: (uri) {
        if (uri.toString() == 'drive:none') return null;
        final c = _TestCompleter();
        completers.add(c);
        return _TestProvider(c);
      },
    );
    final cache = HostCache(host, onChanged: changed.add, onFrame: () {});
    addTearDown(cache.dispose);

    // Direct null from host.image is cached (not re-queried).
    expect(cache.picture('drive:none'), isNull);
    expect(cache.picture('drive:none'), isNull);
    expect(host.imageCalls['drive:none'], 1);

    // Async stream error evicts the failed entry and detaches its listener.
    expect(cache.picture('drive:flaky'), isNull);
    expect(host.imageCalls['drive:flaky'], 1);
    expect(completers.last.activeListeners, 1);
    if (failNext) {
      failNext = false;
      completers.last.fail(Exception('transient'));
    }
    expect(completers.last.activeListeners, 0);
    expect(changed, isEmpty);

    // Subsequent call retries and succeeds.
    expect(cache.picture('drive:flaky'), isNull);
    expect(host.imageCalls['drive:flaky'], 2);
    completers.last.emit(makeInfo());
    expect(changed, ['drive:flaky']);
    expect(cache.picture('drive:flaky'), isNotNull);
    expect(host.imageCalls['drive:flaky'], 2);

    // Synchronous onError during addListener also removes the entry for retry.
    final syncFail = _TestCompleter()..fail(Exception('sync failure'));
    final syncOk = _TestCompleter()..emit(makeInfo());
    var attempt = 0;
    final host2 = _TestHost(
      onImage: (_) => _TestProvider(attempt++ == 0 ? syncFail : syncOk),
    );
    final cache2 = HostCache(host2, onChanged: (_) {}, onFrame: () {});
    addTearDown(cache2.dispose);

    expect(cache2.picture('drive:sync'), isNull);
    expect(syncFail.activeListeners, 0);
    expect(cache2.picture('drive:sync'), isNotNull);
    expect(host2.imageCalls['drive:sync'], 2);
  });

  test('retries labels after transient describe error while caching explicit null', () async {
    final changed = <String>[];
    var failAsync = true;
    var failSync = true;
    final host = _TestHost(
      onDescribe: (uri) {
        final key = uri.toString();
        if (key == 'user:none') return Future.value();
        if (key == 'user:flaky') {
          if (failAsync) {
            failAsync = false;
            return Future.error(Exception('offline'));
          }
          return Future.value(const LinkLabel('Alice'));
        }
        if (key == 'user:syncfail') {
          if (failSync) {
            failSync = false;
            throw StateError('boom');
          }
          return Future.value(const LinkLabel('Bob'));
        }
        return Future.value();
      },
    );
    final cache = HostCache(host, onChanged: changed.add, onFrame: () {});
    addTearDown(cache.dispose);

    // Explicit null is cached and does not trigger onChanged.
    expect(cache.label('user:none'), isNull);
    await Future<void>.delayed(Duration.zero);
    expect(cache.label('user:none'), isNull);
    expect(host.describeCalls['user:none'], 1);
    expect(changed, isEmpty);

    // Async describe error allows retry.
    expect(cache.label('user:flaky'), isNull);
    await Future<void>.delayed(Duration.zero);
    expect(changed, isEmpty);
    expect(cache.label('user:flaky'), isNull);
    expect(host.describeCalls['user:flaky'], 2);
    await Future<void>.delayed(Duration.zero);
    expect(changed, ['user:flaky']);
    expect(cache.label('user:flaky')?.text, 'Alice');

    // Synchronous throw from describe allows retry.
    expect(cache.label('user:syncfail'), isNull);
    expect(cache.label('user:syncfail'), isNull);
    expect(host.describeCalls['user:syncfail'], 2);
    await Future<void>.delayed(Duration.zero);
    expect(cache.label('user:syncfail')?.text, 'Bob');
  });

  test('changing configuration disposes and invalidates resolved pictures, then re-resolves', () {
    final changed = <String>[];
    final seenConfigs = <ImageConfiguration>[];
    final completers = <_TestCompleter>[];
    final host = _TestHost(
      onImage: (uri) {
        if (uri.toString() == 'drive:none') return null;
        final c = _TestCompleter();
        completers.add(c);
        return _TestProvider(c, onResolve: seenConfigs.add);
      },
    );
    final cache = HostCache(host, onChanged: changed.add, onFrame: () {});
    addTearDown(cache.dispose);

    const dpr1 = ImageConfiguration(devicePixelRatio: 1.0);
    const dpr2 = ImageConfiguration(devicePixelRatio: 2.0);
    cache.configuration = dpr1;
    expect(cache.configuration, dpr1);

    cache.picture('drive:loaded');
    final firstCompleter = completers.last..emit(makeInfo(scale: 1.0));
    final firstInfo = cache.picture('drive:loaded')!;
    cache.picture('drive:pending');
    final pendingCompleter = completers.last;
    cache.picture('drive:none');
    changed.clear();

    // Setting an equal configuration is a no-op.
    cache.configuration = const ImageConfiguration(devicePixelRatio: 1.0);
    expect(changed, isEmpty);
    expect(firstInfo.image.debugDisposed, isFalse);
    expect(firstCompleter.activeListeners, 1);
    expect(pendingCompleter.activeListeners, 1);

    // Changing devicePixelRatio disposes resolved pictures and notifies for them.
    cache.configuration = dpr2;
    expect(cache.configuration, dpr2);
    expect(firstInfo.image.debugDisposed, isTrue);
    expect(firstCompleter.activeListeners, 0);
    expect(pendingCompleter.activeListeners, 0);
    expect(changed, containsAll(['drive:loaded', 'drive:pending']));
    expect(changed, isNot(contains('drive:none')));

    // Next lookup resolves with the new configuration; direct null stays cached.
    cache.picture('drive:loaded');
    expect(seenConfigs.last, dpr2);
    completers.last.emit(makeInfo(scale: 2.0));
    final reloaded = cache.picture('drive:loaded')!;
    expect(reloaded.scale, 2.0);
    expect(reloaded.image.debugDisposed, isFalse);
    expect(cache.picture('drive:none'), isNull);
    expect(host.imageCalls['drive:none'], 1);
  });

  test('disposes previous frame on animation and cleans up all resources on dispose', () {
    final changed = <String>[];
    var frames = 0;
    final completer = _TestCompleter();
    final host = _TestHost(onImage: (_) => _TestProvider(completer));
    final cache = HostCache(host, onChanged: changed.add, onFrame: () => frames++);

    cache.picture('drive:anim');
    completer.emit(makeInfo());
    final frame1 = cache.picture('drive:anim')!;
    expect(changed, ['drive:anim']);
    expect(frames, 0);
    expect(frame1.image.debugDisposed, isFalse);

    completer.emit(makeInfo());
    final frame2 = cache.picture('drive:anim')!;
    expect(frames, 1);
    expect(frame1.image.debugDisposed, isTrue);
    expect(frame2.image.debugDisposed, isFalse);

    cache.dispose();
    expect(completer.activeListeners, 0);
    expect(frame2.image.debugDisposed, isTrue);
    expect(cache.picture('drive:other'), isNull);
    expect(cache.label('user:other'), isNull);
  });
}

class _TestHost extends BrefHost {
  _TestHost({this.onImage, this.onDescribe});

  final ImageProvider? Function(Uri uri)? onImage;
  final Future<LinkLabel?> Function(Uri uri)? onDescribe;

  final imageCalls = <String, int>{};
  final describeCalls = <String, int>{};

  @override
  Set<String> get schemes => const {'drive', 'user'};

  @override
  ImageProvider? image(Uri uri) {
    final key = uri.toString();
    imageCalls[key] = (imageCalls[key] ?? 0) + 1;
    return onImage?.call(uri);
  }

  @override
  Future<LinkLabel?> describe(Uri uri) {
    final key = uri.toString();
    describeCalls[key] = (describeCalls[key] ?? 0) + 1;
    return onDescribe?.call(uri) ?? Future.value();
  }
}

class _TestCompleter extends ImageStreamCompleter {
  int activeListeners = 0;

  void emit(ImageInfo info) => setImage(info);

  void fail(Object error) => reportError(exception: error, silent: true);

  @override
  void addListener(ImageStreamListener listener) {
    activeListeners++;
    super.addListener(listener);
  }

  @override
  void removeListener(ImageStreamListener listener) {
    activeListeners--;
    super.removeListener(listener);
  }
}

class _TestProvider extends ImageProvider<Object> {
  _TestProvider(this.completer, {this.onResolve});

  final _TestCompleter completer;
  final ValueChanged<ImageConfiguration>? onResolve;

  @override
  void resolveStreamForKey(
    ImageConfiguration configuration,
    ImageStream stream,
    Object key,
    ImageErrorListener handleError,
  ) {
    stream.setCompleter(completer);
  }

  @override
  Future<Object> obtainKey(ImageConfiguration configuration) {
    onResolve?.call(configuration);
    return SynchronousFuture(this);
  }
}
