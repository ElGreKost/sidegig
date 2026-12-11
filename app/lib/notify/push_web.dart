// The browser side of notifications: calls window.sidegigPush (web/push.js), which answers every
// call with a JSON string and never throws.

import 'dart:convert';
import 'dart:js_interop';

import 'push.dart';

@JS('sidegigPush')
external _PushJs? get _js;

extension type _PushJs._(JSObject _) implements JSObject {
  external JSPromise<JSString> state();
  external JSPromise<JSString> enable(String key);
  external JSPromise<JSString> current();
  external JSPromise<JSString> disable();
  external void listen(JSFunction onGig);
}

PushBrowser createPushBrowser() => const _WebPush();

class _WebPush implements PushBrowser {
  const _WebPush();

  Future<Map<String, dynamic>> _read(JSPromise<JSString>? call) async {
    if (call == null) return const {};
    try {
      final j = jsonDecode((await call.toDart).toDart);
      return j is Map<String, dynamic> ? j : const {};
    } catch (_) {
      return const {};
    }
  }

  PushAnswer _answer(Map<String, dynamic> j) => PushAnswer(
        pushStateOf(j['state']),
        subscription: PushSubscription.fromJson(j),
        error: j['error'] is String ? j['error'] as String : '',
      );

  @override
  Future<PushState> state() async => pushStateOf((await _read(_js?.state()))['state']);

  @override
  Future<PushAnswer> enable(String serverKey) {
    final call = _js?.enable(serverKey); // not awaited before: the browser must still see the tap
    return _read(call).then((j) => j['error'] is String ? PushAnswer(PushState.off, error: j['error'] as String) : _answer(j));
  }

  @override
  Future<PushAnswer> current() async => _answer(await _read(_js?.current()));

  @override
  Future<String> disable() async {
    final e = (await _read(_js?.disable()))['endpoint'];
    return e is String ? e : '';
  }

  @override
  void listen(void Function(String gigId) onGig) {
    _js?.listen(((JSString gig) => onGig(gig.toDart)).toJS);
  }
}
