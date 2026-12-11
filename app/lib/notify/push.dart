// Notifications (web push): what the browser can do, what the server knows, and the one object the
// screens listen to. The browser part is in push_web.dart (web/push.js); elsewhere it is a stub.
//
// A notification says who wrote and which conversation, never what was written.

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import 'push_browser.dart';

export 'push_browser.dart' show createPushBrowser;

/// What this browser can do about notifications right now.
enum PushState {
  /// The browser has no push at all.
  unsupported,

  /// Plain http: browsers offer push only on https.
  insecure,

  /// An iPhone or iPad where the page is not on the Home Screen yet.
  homeScreen,

  /// The person said no in the browser; only the browser's site settings undo that.
  blocked,
  off,
  on,
}

PushState pushStateOf(Object? name) => switch (name) {
      'on' => PushState.on,
      'off' => PushState.off,
      'blocked' => PushState.blocked,
      'home-screen' => PushState.homeScreen,
      'insecure' => PushState.insecure,
      _ => PushState.unsupported,
    };

/// One browser's push subscription, as the browser gives it.
class PushSubscription {
  const PushSubscription({required this.endpoint, required this.p256dh, required this.auth, this.label = ''});

  final String endpoint;
  final String p256dh;
  final String auth;

  /// A short name for the device, for example "Chrome on Android".
  final String label;

  /// Reads `{subscription: {endpoint, keys: {p256dh, auth}}, label}`. Null when a part is missing.
  static PushSubscription? fromJson(Map<String, dynamic> j) {
    final s = j['subscription'];
    if (s is! Map) return null;
    final keys = s['keys'];
    final endpoint = s['endpoint'];
    if (keys is! Map || endpoint is! String || keys['p256dh'] is! String || keys['auth'] is! String) return null;
    return PushSubscription(
      endpoint: endpoint,
      p256dh: keys['p256dh'] as String,
      auth: keys['auth'] as String,
      label: j['label'] is String ? j['label'] as String : '',
    );
  }

  Map<String, dynamic> toJson() => {
        'endpoint': endpoint,
        'keys': {'p256dh': p256dh, 'auth': auth},
        'label': label,
      };
}

/// What the server says about notifications.
class PushInfo {
  const PushInfo({required this.enabled, this.key = '', this.devices = 0});

  final bool enabled;
  final String key;
  final int devices;

  factory PushInfo.fromJson(Map<String, dynamic> j) => PushInfo(
        enabled: j['enabled'] == true,
        key: j['key'] is String ? j['key'] as String : '',
        devices: j['devices'] is int ? j['devices'] as int : 0,
      );
}

/// What the browser answered to enable() or current().
class PushAnswer {
  const PushAnswer(this.state, {this.subscription, this.error = ''});

  final PushState state;
  final PushSubscription? subscription;
  final String error;
}

/// The browser side. Tests pass a fake.
abstract class PushBrowser {
  Future<PushState> state();

  /// Asks the person and subscribes. Call it straight from a tap, with nothing awaited before it.
  Future<PushAnswer> enable(String serverKey);

  /// The subscription this browser holds now, if any.
  Future<PushAnswer> current();

  /// Drops the subscription. Gives its endpoint so the server can forget it ('' when there was none).
  Future<String> disable();

  /// [onGig] runs when the person taps a notification while the app is open.
  void listen(void Function(String gigId) onGig);
}

/// Notifications for the signed-in person on this device.
class PushController extends ChangeNotifier {
  PushController({required this.api, required this.browser});

  static const _askedKey = 'sidegig.push_asked';

  final ApiClient api;
  final PushBrowser browser;

  PushState state = PushState.unsupported;

  /// False until the server says it sends notifications.
  bool serverOn = false;
  bool loaded = false;
  bool busy = false;

  /// One line for the person: the last failure, or what a test did.
  String note = '';
  String _key = '';
  bool _disposed = false;

  bool get canTurnOn => loaded && serverOn && state == PushState.off;

  /// Reads the browser and the server. When this browser is already subscribed it hands the
  /// subscription to the server again, so a server that lost it gets it back.
  Future<void> load() async {
    try {
      state = await browser.state();
      if (state == PushState.on || state == PushState.off || state == PushState.blocked) {
        final info = await api.pushInfo();
        serverOn = info.enabled;
        _key = info.key;
        if (serverOn && state == PushState.on) {
          final sub = (await browser.current()).subscription;
          if (sub != null) await api.pushSubscribe(sub);
        }
      }
    } catch (_) {
      // The card stays quiet; the next load tries again.
    }
    loaded = true;
    _changed();
  }

  /// True once: the first time this browser could turn notifications on and was never asked.
  Future<bool> shouldAsk() async {
    if (!canTurnOn) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_askedKey) == true) return false;
      await prefs.setBool(_askedKey, true);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Call straight from a tap.
  Future<void> enable() async {
    if (busy || !serverOn || _key.isEmpty) return;
    final asking = browser.enable(_key); // first, so the browser still sees the tap
    await _busy(() async {
      final a = await asking;
      state = a.state;
      final sub = a.subscription;
      if (a.error.isNotEmpty) {
        note = 'The browser could not turn notifications on: ${a.error}';
      } else if (state == PushState.on && sub != null) {
        await api.pushSubscribe(sub);
      }
    });
  }

  Future<void> disable() => _busy(() async {
        final endpoint = await browser.disable();
        state = await browser.state();
        if (endpoint.isNotEmpty) await api.pushUnsubscribe(endpoint);
      });

  Future<void> test() => _busy(() async {
        final sent = await api.pushTest();
        note = sent > 0 ? 'Sent. It should show on this device in a moment.' : 'No device took it. Turn notifications off and on again.';
      });

  Future<void> _busy(Future<void> Function() work) async {
    if (busy) return;
    busy = true;
    note = '';
    _changed();
    try {
      await work();
    } on ApiException catch (e) {
      note = e.message;
    } catch (_) {
      note = 'That did not work. Try again.';
    }
    busy = false;
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
