// Pinned chats ("Favorites"), kept in the browser's local storage through shared_preferences, the
// same store the dictation language uses. Where no storage exists the pins live in memory for the run.

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PinStore extends ChangeNotifier {
  static const _prefKey = 'sidegig.pinned_chats';

  final Set<String> _pinned = {};

  Set<String> get pinned => Set.unmodifiable(_pinned);

  bool isPinned(String key) => _pinned.contains(key);

  /// Reads the saved pins. Without storage it leaves the set as it is.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_prefKey);
      if (saved != null) {
        _pinned
          ..clear()
          ..addAll(saved);
        notifyListeners();
      }
    } catch (_) {
      // No storage here: pins last for this run only.
    }
  }

  Future<void> toggle(String key) async {
    if (!_pinned.remove(key)) _pinned.add(key);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefKey, _pinned.toList()..sort());
    } catch (_) {
      // Kept in memory only.
    }
  }
}
