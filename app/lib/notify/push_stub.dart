// Where there is no browser (tests, the Android build) there are no web notifications.

import 'push.dart';

PushBrowser createPushBrowser() => const _NoPush();

class _NoPush implements PushBrowser {
  const _NoPush();

  @override
  Future<PushState> state() async => PushState.unsupported;

  @override
  Future<PushAnswer> enable(String serverKey) async => const PushAnswer(PushState.unsupported);

  @override
  Future<PushAnswer> current() async => const PushAnswer(PushState.unsupported);

  @override
  Future<String> disable() async => '';

  @override
  void listen(void Function(String gigId) onGig) {}
}
