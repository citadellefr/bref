@TestOn('browser')
library;

import 'package:bref/src/clipboard_web.dart';
import 'package:flutter_test/flutter_test.dart';

/// Compiles the browser side of the clipboard: the VM never builds it.
void main() {
  test('watches the paste events until told to stop', () {
    final stop = watchPaste((text) => true);
    expect(stop, isNotNull);
    stop!();
  });
}
