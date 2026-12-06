// The first screen with a fake board: the rail, the sections, the badge, Activity, pins, phone tabs.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidegig_app/board.dart';
import 'package:sidegig_app/models.dart';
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
      {'id': 'security'},
    ],
    'groups': {
      'dept:dev': ['kostis-dev'],
    },
  });
  Map<String, dynamic> g(String id, String title, String asker, String to, String updated) =>
      {'id': id, 'title': title, 'status': 'open', 'asker': asker, 'to_agent': to, 'updated': updated};
  final pr = g('g1', 'PR 1230 is ready, merge or wait?', 'kostis-dev', 'kostis', '2026-12-01 12:00');
  final older = g('g0', 'Fix the unread count', 'kostis-dev', 'kostis', '2026-12-01 09:00');
  b.gigs = Gig.listFrom([
    pr,
    g('g2', 'Can you check the store listing text?', 'giannis', 'kostis', '2026-12-01 11:00'),
    g('g3', 'Weekly dependency scan: no new alerts', 'security', 'kostis', '2026-12-01 10:00'),
    older,
    g('g4', 'The Play upload passed', 'giannis', 'dept:dev', '2026-12-01 08:00'),
  ]);
  b.inbox = InboxData.fromJson({
    'to_answer': [pr],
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
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('wide: rail, one list in four sections, badge only on the row that needs me', (tester) async {
    size(tester, 1300, 800);
    await tester.pumpWidget(app(board()));
    await tester.pump();

    for (final label in ['Activity', 'Chat', 'Groups', 'You']) {
      expect(find.text(label), findsWidgets);
    }
    for (final chip in ['Unread', 'People', 'Agents']) {
      expect(find.text(chip), findsOneWidget);
    }
    expect(find.text('Needs you'), findsOneWidget);
    expect(find.text('Chats'), findsOneWidget);
    // The session that needs me is shown by its name, with the gig title as the preview.
    expect(find.text('kostis-dev'), findsOneWidget);
    expect(find.text('PR 1230 is ready, merge or wait?'), findsOneWidget);
    // Two gigs with kostis-dev, one row.
    expect(find.text('Fix the unread count'), findsNothing);
    expect(find.text('Giannis'), findsOneWidget);
    expect(find.text('Giannis: The Play upload passed'), findsOneWidget);
    expect(find.text('Dev'), findsOneWidget);
    // A number badge only on the row that needs me (two gigs with it, one needs me).
    expect(find.byType(CountBadge), findsOneWidget);
  });

  testWidgets('wide: tapping a row opens the thread, several gigs show a strip to reach the others', (tester) async {
    size(tester, 1300, 800);
    await tester.pumpWidget(app(board()));
    await tester.pump();
    await tester.tap(find.text('kostis-dev'));
    await tester.pumpAndSettle();
    expect(find.text('2 conversations'), findsOneWidget);
    expect(find.text('Fix the unread count'), findsOneWidget);
    expect(find.text('Launch details'), findsWidgets); // the thread (fake) opened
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
    await tester.longPress(find.text('security'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to Favorites'));
    await tester.pumpAndSettle();
    expect(find.text('Favorites'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('sidegig.pinned_chats'), ['security']);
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
    expect(find.text('1 waiting'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
    await tester.tap(find.text('PR 1230 is ready, merge or wait?'));
    await tester.pumpAndSettle();
    // Back on the Chat tab with the thread open.
    expect(find.text('Needs you'), findsOneWidget);
    expect(find.text('2 conversations'), findsOneWidget);
  });

  testWidgets('wide: You holds the identity and the sign out', (tester) async {
    size(tester, 1300, 800);
    var out = false;
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: HomeShell(board: board(), onSignOut: () => out = true)));
    await tester.pump();
    await tester.tap(find.text('You'));
    await tester.pump();
    expect(find.text('Kostis'), findsOneWidget);
    expect(find.text('You can speak as'), findsOneWidget);
    await tester.tap(find.text('Sign out'));
    expect(out, isTrue);
  });

  testWidgets('phone: bottom tabs, the same sections, a row opens the thread as a page', (tester) async {
    size(tester, 400, 800);
    await tester.pumpWidget(app(board()));
    await tester.pump();
    expect(find.text('Needs you'), findsOneWidget);
    expect(find.text('Unread'), findsOneWidget);
    await tester.tap(find.text('security'));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(NavBar), matching: find.text('Groups')));
    await tester.pump();
    expect(find.text('Dev'), findsWidgets);
  });

  testWidgets('hover shows the row menu button', (tester) async {
    size(tester, 1300, 800);
    await tester.pumpWidget(app(board()));
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('security')));
    await tester.pump();
    expect(find.byTooltip('More'), findsOneWidget);
  });
}
