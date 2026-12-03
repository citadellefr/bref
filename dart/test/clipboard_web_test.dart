@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:bref/src/clipboard_web.dart';
import 'package:flutter_test/flutter_test.dart';

bool paste(String text) {
  final transfer = (globalContext['DataTransfer'] as JSFunction).callAsConstructor<JSObject>();
  (transfer['setData'] as JSFunction).callAsFunction(transfer, 'text/plain'.toJS, text.toJS);
  final init = JSObject()
    ..['clipboardData'] = transfer
    ..['cancelable'] = true.toJS;
  final event = (globalContext['ClipboardEvent'] as JSFunction).callAsConstructor<JSObject>('paste'.toJS, init);
  final document = globalContext['document'] as JSObject;
  (document['dispatchEvent'] as JSFunction).callAsFunction(document, event);
  return (event['defaultPrevented'] as JSBoolean).toDart;
}

void main() {
  test('hands the pasted text over and cancels the browser paste when it is taken', () {
    final seen = <String>[];
    final stop = watchPaste((text) {
      seen.add(text);
      return true;
    })!;
    addTearDown(stop);
    expect(paste('hello'), isTrue);
    expect(seen, ['hello']);
  });

  test('leaves the browser paste alone when the text is declined or empty', () {
    final seen = <String>[];
    final stop = watchPaste((text) {
      seen.add(text);
      return false;
    })!;
    addTearDown(stop);
    expect(paste('hello'), isFalse);
    expect(paste(''), isFalse);
    expect(seen, ['hello']);
  });

  test('stops hearing the paste events once stopped', () {
    var calls = 0;
    final stop = watchPaste((text) {
      calls++;
      return true;
    })!;
    stop();
    expect(paste('hello'), isFalse);
    expect(calls, 0);
  });
}
