// A dictation that listens to nothing: the test says the words with [say].

import 'package:sidegig_app/dictation.dart';

class FakeDictation extends Dictation {
  FakeDictation({this.isAvailable = true, String startLang = 'en'}) : _lang = startLang;

  final bool isAvailable;
  String _lang;
  Object? _owner;
  void Function(String, bool)? _onText;
  void Function()? _onDone;
  final started = <String>[];

  @override
  bool get checked => true;

  @override
  bool get available => isAvailable;

  @override
  String get lang => _lang;

  @override
  Object? get owner => _owner;

  @override
  Future<void> check() async {}

  @override
  Future<void> setLang(String lang) async {
    if (_owner != null) await stop();
    _lang = lang;
    notifyListeners();
  }

  @override
  Future<void> start(Object owner, void Function(String, bool) onText, void Function() onDone) async {
    if (_owner != null) await stop();
    _owner = owner;
    _onText = onText;
    _onDone = onDone;
    started.add(_lang);
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    final done = _onDone;
    _owner = null;
    _onDone = null;
    notifyListeners();
    done?.call();
  }

  void say(String words, {bool isFinal = false}) => _onText?.call(words, isFinal);
}
