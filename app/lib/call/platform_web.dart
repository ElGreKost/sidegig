// Browser helpers for the web build.

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'audio_output.dart';

@JS('isSecureContext')
external bool? get _isSecureContext;

@JS('open')
external JSAny? _open(String url, String target, String features);

/// Whether the page may use the microphone. Browsers allow it only on https (and localhost).
bool get isSecureContext => _isSecureContext ?? false;

/// Opens [url] in a new tab, without handing the new page a way back to this one.
void openInNewTab(String url) {
  _open(url, '_blank', 'noopener,noreferrer');
}

CallAudio createCallAudio() => WebCallAudio();

/// Plays the agent's voice and reads levels, with the browser's own audio objects.
class WebCallAudio implements CallAudio {
  web.AudioContext? _ctx;
  web.MediaStream? _mic;
  web.AnalyserNode? _micAnalyser;
  web.AnalyserNode? _agentAnalyser;
  web.MediaStream? _agentStream;
  final Uint8List _buf = Uint8List(512);

  web.AudioContext? _context() {
    try {
      return _ctx ??= web.AudioContext();
    } catch (_) {
      return null;
    }
  }

  List<web.HTMLAudioElement> _elements() {
    final out = <web.HTMLAudioElement>[];
    try {
      final all = web.document.querySelectorAll('audio');
      for (var i = 0; i < all.length; i++) {
        final n = all.item(i);
        if (n != null && n.instanceOfString('HTMLAudioElement')) out.add(n as web.HTMLAudioElement);
      }
    } catch (_) {}
    return out;
  }

  @override
  void unlock() {
    // Inside the tap: wake the audio context with a one-sample silent sound, and let any voice
    // element that already exists play.
    try {
      final ctx = _context();
      if (ctx != null) {
        ctx.resume();
        final src = ctx.createBufferSource()..buffer = ctx.createBuffer(1, 1, 22050);
        src.connect(ctx.destination);
        src.start();
      }
    } catch (_) {}
    for (final el in _elements()) {
      try {
        el.muted = false;
        el.volume = 1;
        el.play();
      } catch (_) {}
    }
  }

  web.AnalyserNode? _analyserFor(web.MediaStream stream) {
    try {
      final ctx = _context();
      if (ctx == null) return null;
      final an = ctx.createAnalyser()
        ..fftSize = 512
        ..smoothingTimeConstant = 0.5;
      // Into the analyser only, never to the speakers: the <audio> element keeps playing the voice.
      ctx.createMediaStreamSource(stream).connect(an);
      return an;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> startMeters() async {
    try {
      // A second capture of the already allowed microphone, only to draw the wave.
      final stream = await web.window.navigator.mediaDevices
          .getUserMedia(web.MediaStreamConstraints(audio: true.toJS))
          .toDart;
      _mic = stream;
      _micAnalyser = _analyserFor(stream);
    } catch (_) {
      _micAnalyser = null;
    }
  }

  @override
  void stopMeters() {
    working(false);
    try {
      final tracks = _mic?.getTracks().toDart ?? const [];
      for (final t in tracks) {
        t.stop();
      }
    } catch (_) {}
    _mic = null;
    _micAnalyser = null;
    _agentAnalyser = null;
    _agentStream = null;
  }

  @override
  AgentAudio agentAudio() {
    final els = _elements();
    if (els.isEmpty) return AgentAudio.none;
    for (final el in els) {
      if (el.paused || el.muted) return AgentAudio.blocked;
    }
    return AgentAudio.playing;
  }

  @override
  Future<AgentAudio> playAgentAudio() async {
    try {
      await _context()?.resume().toDart;
    } catch (_) {}
    for (final el in _elements()) {
      try {
        el.muted = false;
        el.volume = 1;
        await el.play().toDart;
      } catch (_) {}
    }
    return agentAudio();
  }

  String? _sinkId;

  bool _supportsSinkId() {
    try {
      return web.HTMLAudioElement().hasProperty('setSinkId'.toJS).toDart;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<AudioRoutes> routes() async {
    // Chrome on Android has no setSinkId (crbug 41276355) and no selectAudioOutput (crbug 372214870):
    // a web page there cannot choose where sound goes, only the phone's own switch can.
    const cannot = 'This browser does not let a web page choose where the sound plays (Chrome on Android '
        'cannot). Use the phone volume buttons and its own sound output switch for Bluetooth.';
    if (!_supportsSinkId()) return const AudioRoutes(note: cannot);
    try {
      final all = (await web.window.navigator.mediaDevices.enumerateDevices().toDart).toDart;
      final routes = <AudioRoute>[];
      for (final d in all) {
        if (d.kind != 'audiooutput') continue;
        final label = d.label.isEmpty ? 'Sound output ${routes.length + 1}' : d.label;
        routes.add(AudioRoute(d.deviceId, label));
      }
      if (routes.length < 2) {
        return const AudioRoutes(note: 'This browser lists only one place for the sound, so there is nothing to choose.');
      }
      return AudioRoutes(canChoose: true, routes: routes, selectedId: _sinkId ?? 'default');
    } catch (_) {
      return const AudioRoutes(note: cannot);
    }
  }

  @override
  Future<void> selectRoute(String id) async {
    _sinkId = id;
    applyOutput();
  }

  @override
  void applyOutput() {
    final id = _sinkId;
    if (id == null) return;
    for (final el in _elements()) {
      try {
        final current = el.getProperty<JSString?>('sinkId'.toJS)?.toDart;
        if (current != id) el.callMethod('setSinkId'.toJS, id.toJS);
      } catch (_) {}
    }
  }

  double _level(web.AnalyserNode? an) {
    if (an == null) return 0;
    try {
      an.getByteTimeDomainData(_buf.toJS);
      var sum = 0.0;
      for (final v in _buf) {
        final d = (v - 128) / 128;
        sum += d * d;
      }
      return math.min(1.0, math.sqrt(sum / _buf.length) * 5);
    } catch (_) {
      return 0;
    }
  }

  Timer? _pulse;

  @override
  void working(bool on) {
    _pulse?.cancel();
    _pulse = null;
    if (!on) return;
    _blip();
    _pulse = Timer.periodic(const Duration(milliseconds: 1800), (_) => _blip());
  }

  /// Two soft notes a fifth apart, quiet and short, like a thinking chime. Through the audio context
  /// the Start tap unlocked, so the browser lets it play.
  void _blip() {
    try {
      final ctx = _context();
      if (ctx == null) return;
      final t0 = ctx.currentTime;
      for (final (i, hz) in const [(0, 587.33), (1, 880.0)]) {
        final start = t0 + i * 0.16;
        final osc = ctx.createOscillator()
          ..type = 'sine'
          ..frequency.value = hz;
        final gain = ctx.createGain();
        gain.gain
          ..setValueAtTime(0, start)
          ..linearRampToValueAtTime(0.035, start + 0.03)
          ..exponentialRampToValueAtTime(0.0001, start + 0.45);
        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start(start);
        osc.stop(start + 0.5);
      }
    } catch (_) {
      // No sound is fine: the screen still says Claude is working.
    }
  }

  @override
  double micLevel() => _level(_micAnalyser);

  @override
  double agentLevel() {
    if (_agentAnalyser == null) {
      for (final el in _elements()) {
        final s = el.srcObject;
        if (s != null && s.isA<web.MediaStream>()) {
          final stream = s as web.MediaStream;
          if (!identical(stream, _agentStream)) {
            _agentStream = stream;
            _agentAnalyser = _analyserFor(stream);
          }
          break;
        }
      }
    }
    return _level(_agentAnalyser);
  }
}
