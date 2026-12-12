// Light, dark or auto, chosen in the account menu (as in GrowApps) and kept in this browser.

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The theme the app draws in. Auto follows the device.
final appearance = ValueNotifier<ThemeMode>(ThemeMode.system);

const _key = 'sidegig.appearance';

Future<void> loadAppearance() async {
  try {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    appearance.value = ThemeMode.values.firstWhere((m) => m.name == saved, orElse: () => ThemeMode.system);
  } catch (_) {
    // No storage (a private window): Auto.
  }
}

Future<void> setAppearance(ThemeMode mode) async {
  appearance.value = mode;
  try {
    await (await SharedPreferences.getInstance()).setString(_key, mode.name);
  } catch (_) {
    // Not kept: it still applies until the page reloads.
  }
}
