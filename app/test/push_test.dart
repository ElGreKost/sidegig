// Notifications: the first-time question, the offer in the account menu while off, and a tap on a notification.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidegig_app/notify/push.dart';
import 'package:sidegig_app/screens/chat_thread.dart';
import 'package:sidegig_app/screens/home.dart';
import 'package:sidegig_app/screens/account.dart';
import 'package:sidegig_app/theme.dart';

import 'fakes.dart';

void main() {
  late FakeApi api;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = FakeApi(firstText: 'Hello');
  });

  Future<void> openAccount(WidgetTester tester) async {
    await tester.tap(find.byType(AccountButton));
    await tester.pumpAndSettle();
  }

  Future<void> pumpHome(WidgetTester tester, FakePushBrowser browser, {double width = 1300}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final board = fakeBoard(api)..loadingLists = false;
    addTearDown(board.dispose);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: HomeShell(board: board, pushBrowser: browser)));
    await tester.pumpAndSettle();
  }

  testWidgets('after sign-in it asks once; Turn on subscribes this browser with the server key', (tester) async {
    final browser = FakePushBrowser();
    await pumpHome(tester, browser);
    expect(find.text('Turn on notifications?'), findsOneWidget);
    expect(find.textContaining('says who wrote, never what'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Turn on'));
    await tester.pumpAndSettle();
    expect(browser.keySeen, 'server-key');
    expect(api.pushEndpoints, [FakePushBrowser.sub.endpoint]);
    // Once on, the account menu offers nothing about them: no test, no switch.
    await openAccount(tester);
    expect(find.text('Turn on notifications'), findsNothing);
    expect(find.text('Send a test'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    // The next start does not ask again.
    await tester.pumpWidget(const SizedBox());
    await pumpHome(tester, FakePushBrowser());
    expect(find.text('Turn on notifications?'), findsNothing);
  });

  testWidgets('Not now closes the question and the account menu still offers it', (tester) async {
    final browser = FakePushBrowser();
    await pumpHome(tester, browser);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(api.pushEndpoints, isEmpty);
    await openAccount(tester);
    await tester.tap(find.text('Turn on notifications'));
    await tester.pumpAndSettle();
    expect(api.pushEndpoints, hasLength(1));
  });

  testWidgets('a browser that is already on hands its subscription to the server again, and is not asked', (tester) async {
    await pumpHome(tester, FakePushBrowser(PushState.on));
    expect(find.text('Turn on notifications?'), findsNothing);
    expect(api.pushEndpoints, [FakePushBrowser.sub.endpoint]);
  });

  testWidgets('no question and no offer where notifications cannot work', (tester) async {
    for (final (state, words) in [
      (PushState.insecure, 'need the https address'),
      (PushState.homeScreen, 'Add to Home Screen'),
      (PushState.blocked, 'blocked for this site'),
      (PushState.unsupported, 'not available in this browser'),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pumpHome(tester, FakePushBrowser(state));
      expect(find.text('Turn on notifications?'), findsNothing, reason: '$state $words');
      await openAccount(tester);
      expect(find.text('Turn on notifications'), findsNothing, reason: '$state');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a server without notifications: no question, no switch', (tester) async {
    api.pushServerOn = false;
    await pumpHome(tester, FakePushBrowser());
    expect(find.text('Turn on notifications?'), findsNothing);
    await openAccount(tester);
    expect(find.text('Turn on notifications'), findsNothing);
  });

  testWidgets('saying no in the browser leaves it off', (tester) async {
    final browser = FakePushBrowser()..grant = false;
    await pumpHome(tester, browser);
    await tester.tap(find.widgetWithText(FilledButton, 'Turn on'));
    await tester.pumpAndSettle();
    expect(api.pushEndpoints, isEmpty);
  });

  testWidgets('a tap on a notification while the app is open opens that conversation', (tester) async {
    final browser = FakePushBrowser(PushState.on);
    await pumpHome(tester, browser, width: 420);
    browser.onGig!('g7');
    await tester.pumpAndSettle();
    expect(find.byType(ChatThreadPage), findsOneWidget);
    expect(tester.widget<ChatThreadPage>(find.byType(ChatThreadPage)).gigId, 'g7');
  });

  test('the card text never promises what was written', () {
    expect(pushPitch, contains('never what'));
  });
}
