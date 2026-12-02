import 'package:flutter/widgets.dart';

import 'host.dart';

/// What the host answered for the links of a note: the pictures behind
/// them, loaded, and how they are shown. Each is asked once; [onChanged] is
/// told of the links whose answer arrived later, [onFrame] of a picture
/// that moved on to its next frame.
class HostCache {
  HostCache(this.host, {required this.onChanged, required this.onFrame});

  static const maxPictures = 100;
  static const maxLabels = 500;

  final BrefHost host;
  final ValueChanged<String> onChanged;
  final VoidCallback onFrame;

  ImageConfiguration _configuration = ImageConfiguration.empty;
  final _pictures = <String, _Picture>{};
  final _labels = <String, _Label>{};
  var _disposed = false;

  ImageConfiguration get configuration => _configuration;

  set configuration(ImageConfiguration value) {
    if (value == _configuration) return;
    _configuration = value;
    if (_disposed) return;
    final invalidated = <String>[];
    for (final entry in _pictures.entries) {
      if (entry.value.stream != null) {
        entry.value.dispose();
        invalidated.add(entry.key);
      }
    }
    for (final dest in invalidated) {
      _pictures.remove(dest);
    }
    for (final dest in invalidated) {
      if (_disposed) break;
      onChanged(dest);
    }
  }

  /// The picture [dest] leads to, once it is loaded.
  ImageInfo? picture(String dest) {
    if (_disposed) return null;
    final known = _pictures.remove(dest);
    if (known != null) {
      _pictures[dest] = known;
      return known.info;
    }
    final uri = linkUri(host, dest, wiki: false);
    final provider = uri == null ? null : host.image(uri);
    if (provider == null) {
      _evictPictures();
      _pictures[dest] = _Picture();
      return null;
    }
    final stream = provider.resolve(_configuration);
    _evictPictures();
    final picture = _pictures[dest] = _Picture();
    var sync = true;
    final listener = ImageStreamListener(
      (info, _) {
        if (_disposed || _pictures[dest] != picture) {
          info.dispose();
          return;
        }
        final first = picture.info == null;
        picture.info?.dispose();
        picture.info = info;
        if (sync) return;
        first ? onChanged(dest) : onFrame();
      },
      onError: (_, _) {
        if (_pictures[dest] != picture) return;
        _pictures.remove(dest);
        picture.dispose();
      },
    );
    picture
      ..stream = stream
      ..listener = listener;
    stream.addListener(listener);
    sync = false;
    return picture.info;
  }

  /// How the link to [dest] is shown, once the host said it.
  LinkLabel? label(String dest) {
    if (_disposed) return null;
    final known = _labels.remove(dest);
    if (known != null) {
      _labels[dest] = known;
      return known.value;
    }
    _evictLabels();
    final entry = _labels[dest] = _Label();
    final uri = linkUri(host, dest, wiki: false);
    if (uri == null) return null;
    final Future<LinkLabel?> pending;
    try {
      pending = host.describe(uri);
    } catch (_) {
      _labels.remove(dest);
      return null;
    }
    pending.then(
      (label) {
        if (_disposed || _labels[dest] != entry || label == null) return;
        entry.value = label;
        onChanged(dest);
      },
      onError: (Object _) {
        if (_labels[dest] == entry) _labels.remove(dest);
      },
    );
    return null;
  }

  void _evictPictures() {
    while (_pictures.length >= maxPictures) {
      _pictures.remove(_pictures.keys.first)!.dispose();
    }
  }

  void _evictLabels() {
    while (_labels.length >= maxLabels) {
      _labels.remove(_labels.keys.first);
    }
  }

  void dispose() {
    _disposed = true;
    for (final p in _pictures.values) {
      p.dispose();
    }
    _pictures.clear();
    _labels.clear();
  }
}

class _Picture {
  ImageStream? stream;
  ImageStreamListener? listener;
  ImageInfo? info;

  void dispose() {
    if (listener case final l?) stream?.removeListener(l);
    listener = null;
    stream = null;
    info?.dispose();
    info = null;
  }
}

class _Label {
  LinkLabel? value;
}
