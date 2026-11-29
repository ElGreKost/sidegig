// Speech to text for the answer boxes: the person talks, the words appear in the box (partial results
// first, then final), and he sends them. Nothing here talks to the ElevenLabs agent, so its daily call
// limit does not apply. One package covers both builds: speech_to_text uses the browser's Web Speech
// API on the web and Android's SpeechRecognizer in the app (free, no account).
//
// Language: Greek when the device's locale is Greek, otherwise English, switchable with the EL/EN
// toggle; the choice is remembered. When recognition cannot run (no API, an origin that is not secure,
// permission refused) [available] is false and the boxes hide the mic.

import 'dart:async';

import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'call/platform.dart' show isSecureContext;

/// What an answer box needs from speech recognition. Tests swap [instance] for a fake.
abstract class Dictation extends ChangeNotifier {
  static Dictation instance = SpeechDictation();

  /// Whether the check for speech recognition has finished.
  bool get checked;

  /// True when recognition can run here. False hides the mic.
  bool get available;

  /// `el` or `en`.
  String get lang;

  /// The box that is listening now, or null.
  Object? get owner;

  /// Looks once whether recognition works here and loads the remembered language.
  Future<void> check();

  Future<void> setLang(String lang);

  /// Starts listening for [owner]. [onText] gets the words so far and whether they are final; [onDone]
  /// says listening stopped (by a tap, a pause, or an error).
  Future<void> start(Object owner, void Function(String words, bool isFinal) onText, void Function() onDone);

  Future<void> stop();

  /// The language for a given choice, from the device locale when nothing is remembered.
  static String defaultLang([Locale? locale]) => (locale ?? PlatformDispatcher.instance.locale).languageCode == 'el' ? 'el' : 'en';

  /// BCP 47 tag for the recognizer (the web wants hyphens; Android accepts them).
  static String localeFor(String lang) => lang == 'el' ? 'el-GR' : 'en-US';
}

class SpeechDictation extends Dictation {
  SpeechDictation({SpeechToText? stt}) : _stt = stt ?? SpeechToText();

  final SpeechToText _stt;
  static const _prefKey = 'dictation_lang';

  bool _checked = false;
  bool _available = false;
  String _lang = Dictation.defaultLang();
  Object? _owner;
  void Function(String, bool)? _onText;
  void Function()? _onDone;
  Future<void>? _checking;

  @override
  bool get checked => _checked;

  @override
  bool get available => _available;

  @override
  String get lang => _lang;

  @override
  Object? get owner => _owner;

  @override
  Future<void> check() => _checking ??= _check();

  Future<void> _check() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKey);
      if (saved == 'el' || saved == 'en') _lang = saved!;
    } catch (_) {
      // No storage here: the device language stays the default for this run.
    }
    try {
      // Browsers give the microphone (and so speech recognition) only to secure pages.
      if (!isSecureContext) {
        _available = false;
      } else {
        _available = await _stt.initialize(onError: _onError, onStatus: _onStatus);
      }
    } catch (_) {
      _available = false;
    }
    _checked = true;
    notifyListeners();
  }

  void _onError(dynamic error) {
    final text = error.toString();
    // A refused permission or a blocked service ends dictation here; a quiet room (no speech) or
    // nothing recognised only stops this listen.
    if (text.contains('permission') || text.contains('not-allowed') || text.contains('service-not-allowed')) {
      _available = false;
    }
    _finish();
  }

  void _onStatus(String status) {
    if (status == 'notListening' || status == 'done') _finish();
  }

  void _finish() {
    final done = _onDone;
    _owner = null;
    _onDone = null; // _onText stays: a final result can still arrive just after the stop
    notifyListeners();
    done?.call();
  }

  @override
  Future<void> setLang(String lang) async {
    if (lang != 'el' && lang != 'en') return;
    if (_owner != null) await stop();
    _lang = lang;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, lang);
    } catch (_) {
      // Not remembered, still used now.
    }
  }

  @override
  Future<void> start(Object owner, void Function(String, bool) onText, void Function() onDone) async {
    if (!_available) return;
    if (_owner != null) await stop();
    _owner = owner;
    _onText = onText;
    _onDone = onDone;
    notifyListeners();
    try {
      await _stt.listen(
        onResult: (r) => _onText?.call(r.recognizedWords, r.finalResult),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
          localeId: Dictation.localeFor(_lang),
          listenFor: const Duration(seconds: 90),
          pauseFor: const Duration(seconds: 8),
        ),
      );
    } catch (_) {
      _finish();
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _stt.stop();
    } catch (_) {
      // Already stopped.
    }
    _finish();
  }
}
