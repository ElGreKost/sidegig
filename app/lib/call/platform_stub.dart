// Browser helpers, stub for tests and the native apps (no browser here). On Android the audio comes
// from flutter_webrtc through livekit_client, which can route it to the loudspeaker, the earpiece or
// a Bluetooth or wired headset; nothing else needs doing there.

import 'dart:io' show Platform;

import 'package:livekit_client/livekit_client.dart' show Hardware, MediaDevice;
import 'package:url_launcher/url_launcher.dart';

import 'audio_output.dart';

/// Whether the page may use the microphone. Browsers allow it only on https (and localhost).
bool get isSecureContext => true;

/// Opens [url] outside the app: the phone's browser (the web build opens a new tab instead). Never
/// throws: a link that cannot open just does nothing.
void openInNewTab(String url) {
  try {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) return;
    launchUrl(uri, mode: LaunchMode.externalApplication).then((_) {}, onError: (Object _) {});
  } catch (_) {
    // No browser to open it with.
  }
}

CallAudio createCallAudio() => Platform.isAndroid ? AndroidCallAudio() : NoCallAudio();

const _routeLabels = {
  'speaker': 'Loudspeaker',
  'earpiece': 'Earpiece',
  'bluetooth': 'Bluetooth',
  'wired-headset': 'Headphones',
};

/// Android: the sound routes flutter_webrtc's audio switch knows (device ids speaker, earpiece,
/// bluetooth, wired-headset). The SDK starts on the loudspeaker.
class AndroidCallAudio extends NoCallAudio {
  String _selected = 'speaker';
  final Map<String, MediaDevice> _devices = {};

  @override
  Future<AudioRoutes> routes() async {
    try {
      final all = await Hardware.instance.audioOutputs();
      _devices
        ..clear()
        ..addEntries(all.map((d) => MapEntry(d.deviceId, d)));
      final routes = [
        for (final d in all) AudioRoute(d.deviceId, _routeLabels[d.deviceId] ?? (d.label.isEmpty ? d.deviceId : d.label)),
      ];
      if (routes.length < 2) {
        return const AudioRoutes(note: 'This phone offers only one place for the sound right now.');
      }
      return AudioRoutes(canChoose: true, routes: routes, selectedId: _selected);
    } catch (_) {
      return const AudioRoutes(note: 'The phone would not list its sound outputs.');
    }
  }

  @override
  Future<void> selectRoute(String id) async {
    final d = _devices[id];
    if (d == null) return;
    await Hardware.instance.selectAudioOutput(d);
    _selected = id;
  }
}
