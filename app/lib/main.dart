// Entry point: the start gate checks whether the server knows this device, and
// starts Google sign-in (Firebase, from the build-time values) when it does not.

import 'package:flutter/material.dart';

import 'auth_gate.dart';
import 'deep_link.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // `#/gig/<id>` and `#/gig/<id>/call` open that conversation once the board is up.
  setLaunchLink(parseDeepLink(Uri.base.fragment));
  runApp(const SidegigApp(home: StartGate()));
}

class SidegigApp extends StatelessWidget {
  const SidegigApp({super.key, required this.home});

  final Widget home;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'sidegig',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.system,
        // The page's own address (a gig link) is read by hand; the app always starts on its home.
        initialRoute: '/',
        home: home,
      );
}
