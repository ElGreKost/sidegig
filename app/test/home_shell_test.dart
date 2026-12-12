// The first screen with a fake board: the rail, the sections, the badge, Activity, pins, phone tabs.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidegig_app/board.dart';
import 'package:sidegig_app/chats.dart';
import 'package:sidegig_app/models.dart';
import 'package:sidegig_app/screens/account.dart';
import 'package:sidegig_app/screens/chat_list.dart';
import 'package:sidegig_app/screens/home.dart';
import 'package:sidegig_app/screens/nav.dart';
import 'package:sidegig_app/theme.dart';

import 'fakes.dart';

Board board() {
  final b = fakeBoard(FakeApi(firstText: 'Hello'));
  b.loadingLists = false;
  b.directory = AgentDirectory.fromJson({
    'agents': [
      {'id': 'kostis-dev', 'owner': 'kostis'},
      {'id': 'giannis', 'owner': 'giannis'},
      {'id': 'giannis-dev', 'owner': 'giannis'},
      {'id': 'security'},
    ],
    'groups': {
      'dept:dev': ['kostis-dev'],
    },
  });
  Map<String, dynamic> g(String id, String title, String asker, String to, String updated) =>
      {'id': id, 'title': title, 'status': 'open', 'asker': asker, 'to_agent': to, 'updated': updated};
  final pr = g('g1', 'PR 1230 is ready, merge or wait?', 'giannis-dev', 'kostis', '2026-12-01 12:00');
  final older = g('g0', 'Fix the unread count', 'giannis-dev', 'kostis', '2026-12-01 09:00');
  final mine = g('g6', 'My agent asks me', 'kostis-dev', 'person:kostis', '2026-12-01 12:30');
  b.gigs = Gig.listFrom([
    pr,
    g('g2', 'Can you check the store listing text?', 'giannis', 'kostis', '2026-12-01 11:00'),
    g('g3', 'Weekly dependency scan: no new alerts', 'security', 'kostis', '2026-12-01 10:00'),
    older,
    g('g4', 'The Play upload passed', 'giannis', 'dept:dev', '2026-12-01 08:00'),
    g('g5', 'Notes for Giannis', 'kostis-dev', 'person:giannis', '2026-12-01 07:00'),
    mine,
    g('g7', 'Giannis-dev asks my agent', 'giannis-dev', 'kostis-dev', '2026-12-01 12:40'),
  ]);
  b.inbox = InboxData.fromJson({
    'to_answer': [pr, mine],
  });
  return b;
}

Widget app(Board b) => MaterialApp(theme: AppTheme.light(), home: HomeShell(board: b));

void size(WidgetTester tester, double w, double h) {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    chatClock = () => DateTime(2026, 12, 1, 13);
  });
  tearDown(() => chatClock = DateTime.now);

  testWidgets('wide: rail, one list in four sections, badge only on the row that needs me', (tester) async {
    size(tester, 1300, 800);
    await tester.pumpWidget(app(board()));
    await tester.pump();

    for (final label in ['Activity', 'Chat', 'Groups']) {
      expect(find.text(label), findsWidgets);
    }
    for (final chip in ['Unread', 'People', 'Agents']) {
      expect(find.text(chip), findsOneWidget);
    }
    // One list: no Needs you section; what needs me heads Chats.
    expect(find.text('Needs you'), findsNothing);
    expect(find.text('Chats'), findsOneWidget);
    // Each conversation is its own row: its title, and who it is with under it.
    expect(find.text('PR 1230 is ready, merge or wait?'), findsOneWidget);
    expect(find.text('Fix the unread count'), findsOneWidget);
    expect(find.text('giannis-dev'), findsNWidgets(2));
    expect(find.text('Can you check the store listing text?'), findsOneWidget);
    expect(find.text('Giannis'), findsOneWidget);
    expect(find.text('The Play upload passed'), findsOneWidget);
    expect(find.text('Dev \u00b7 Giannis'), findsOneWidget);
    // A number badge only on what needs me: one of the two with giannis-dev, and my agent's question.
    expect(find.byType(CountBadge), findsNWidgets(2));
  });

  testWidgets('wide: tapping a conversation opens its thread, with no strip of others above it', (tester) async {
    size(tester, 1300, 800);
    await tester.pumpWidget(app(board()));
    await tester.pump();
    await tester.tap(find.text('Fix the unread count'));
    await tester.pumpAndSettle();
    expect(find.text('Launch details'), findsWidgets); // the thread (fake) opened
    expect(find.textContaining('conversations'), findsNothing);
  });

  testWidgets('wide: collapsing a section hides its rows', (tester) async {
    size(tester, 1300, 800);
    await tester.pumpWidget(app(board()));
    await tester.pump();
    expect(find.text('Weekly dependency scan: no new alerts'), findsOneWidget);
    await tester.tap(find.text('Chats'));
    await tester.pump();
    expect(find.text('Weekly dependency scan: no new alerts'), findsNothing);
  });

  testWidgets('wide: pinning from the row menu moves it to Favorites', (tester) async {
    size(tester, 1300, 800);
    await tester.pumpWidget(app(board()));
    await tester.pump();
    expect(find.text('Favorites'), findsNothing);
    await tester.longPress(find.text('Weekly dependency scan: no new alerts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to Favorites'));
    await tester.pumpAndSettle();
    expect(find.text('Favorites'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('sidegig.pinned_chats'), ['g3']);
  });

  testWidgets('wide: the Unread chip with nothing unread says nothing matches', (tester) async {
    size(tester, 1300, 800);
    await tester.pumpWidget(app(board()));
    await tester.pump();
    await tester.tap(find.text('Unread'));
    await tester.pump();
    expect(find.text('Nothing matches'), findsOneWidget);
  });

  testWidgets('wide: Activity lists what needs me, tapping opens the chat at that thread, no buttons', (tester) async {
    size(tester, 1300, 800);
    await tester.pumpWidget(app(board()));
    await tester.pump();
    await tester.tap(find.text('Activity'));
    await tester.pump();
    expect(find.text('2 waiting'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
    await tester.tap(find.text('PR 1230 is ready, merge or wait?'));
    await tester.pumpAndSettle();
    // Back on the Chat tab with the thread open.
    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('Launch details'), findsWidgets);
  });

  testWidgets('wide: the account button at the bottom left holds who I am, the account in use and sign out',
      (tester) async {
    size(tester, 1300, 800);
    var out = false;
    final b = board();
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: HomeShell(board: b, onSignOut: () => out = true)));
    await tester.pump();
    expect(find.text('You'), findsNothing);
    final button = find.byType(AccountButton);
    expect(tester.getBottomLeft(button).dy, greaterThan(700));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Kostis'), findsWidgets);
    expect(find.text('Speaking as'), findsOneWidget);
    expect(find.text('Send a test'), findsNothing);
    expect(find.text('Talk to Claude'), findsNothing);
    expect(find.text('Appearance'), findsOneWidget);
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(out, isTrue);
  });

  testWidgets('the list shows only the account in use: my agent talking to Giannis shows under that agent',
      (tester) async {
    size(tester, 1300, 800);
    final b = board();
    await tester.pumpWidget(app(b));
    await tester.pump();
    // As Kostis: my own conversations, not kostis-dev's note to Giannis.
    expect(find.text('Notes for Giannis'), findsNothing);
    expect(find.text('Can you check the store listing text?'), findsOneWidget);

    await tester.tap(find.byType(AccountButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('as:kostis-dev')));
    await tester.pumpAndSettle();
    expect(b.viewAs, 'kostis-dev');
    expect(find.text('Notes for Giannis'), findsOneWidget);
    expect(find.text('Can you check the store listing text?'), findsNothing);
  });

  testWidgets('a thread with my agent shows in both accounts; its talk with others only in its account, with a count',
      (tester) async {
    size(tester, 1300, 800);
    final b = board();
    await tester.pumpWidget(app(b));
    await tester.pump();
    expect(find.text('My agent asks me'), findsOneWidget);
    expect(find.text('Giannis-dev asks my agent'), findsNothing);
    // The button counts what waits in my other accounts.
    expect(find.descendant(of: find.byType(AccountButton), matching: find.text('1')), findsOneWidget);
    await tester.tap(find.byType(AccountButton));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey('as:kostis-dev')), matching: find.text('1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('as:kostis-dev')));
    await tester.pumpAndSettle();
    expect(b.viewAs, 'kostis-dev');
    expect(find.text('My agent asks me'), findsOneWidget);
    expect(find.text('Giannis-dev asks my agent'), findsOneWidget);
    expect(needsYouFor(b).map((g) => g.id), containsAll(['g6', 'g7']));
    // As Kostis, I answer my agent's question myself.
    expect(needsYouFor(b, as: 'kostis').map((g) => g.id), unorderedEquals(['g1', 'g6']));
  });

  testWidgets('opening a conversation clears its count, also after a reload', (tester) async {
    size(tester, 1300, 800);
    final b = board();
    await tester.pumpWidget(app(b));
    await tester.pump();
    final tabCounts = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_NavItem' && ((w as dynamic).badge as int) > 0);
    expect(find.byType(CountBadge), findsNWidgets(2));
    expect(tabCounts, findsWidgets);
    await tester.tap(find.text('PR 1230 is ready, merge or wait?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('My agent asks me'));
    await tester.pumpAndSettle();
    // Both were opened: no count on the rows or on the Activity and Chat tabs, though both still
    // need me, head the list and stay on Activity.
    expect(find.byType(CountBadge), findsNothing);
    expect(tabCounts, findsNothing);
    await tester.tap(find.text('Activity').first);
    await tester.pumpAndSettle();
    expect(find.text('2 waiting'), findsOneWidget);
    final pr = b.gigs.firstWhere((g) => g.id == 'g1');
    expect(b.openedSinceChange(pr), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('sidegig.read'), contains('g1'));
    // A new board in the same browser remembers it.
    final again = board();
    await again.loadViewAs();
    expect(again.openedSinceChange(again.gigs.firstWhere((g) => g.id == 'g1')), isTrue);
  });

  testWidgets('phone: bottom tabs, the same sections, a row opens the thread as a page', (tester) async {
    size(tester, 400, 800);
    await tester.pumpWidget(app(board()));
    await tester.pump();
    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('Unread'), findsOneWidget);
    await tester.tap(find.text('Weekly dependency scan: no new alerts'));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(NavBar), matching: find.text('Groups')));
    await tester.pump();
    expect(find.text('The Play upload passed'), findsOneWidget);
    expect(find.text('Dev \u00b7 Giannis'), findsOneWidget);
  });

  testWidgets('hover shows the row menu button', (tester) async {
    size(tester, 1300, 800);
    await tester.pumpWidget(app(board()));
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Weekly dependency scan: no new alerts')));
    await tester.pump();
    expect(find.byTooltip('More'), findsOneWidget);
  });
}
