// The cards, the thread with its cards, and the call screen, with a fake board and a fake line.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidegig_app/call/call_page.dart';
import 'package:sidegig_app/call/eleven_session.dart' as eleven;
import 'package:sidegig_app/question_cards.dart';
import 'package:sidegig_app/questions.dart';
import 'package:sidegig_app/screens/thread.dart';
import 'package:sidegig_app/theme.dart';

import 'fakes.dart';

final _json = {
  'title': 'Launch details',
  'call': true,
  'session_link': 'https://claude.ai/code/session_x',
  'items': [
    {'id': 'q1', 'kind': 'choice', 'text': 'Which day?', 'options': ['Mon', 'Tue', 'Wed'], 'pick': 'Tue'},
    {'id': 'q2', 'kind': 'text', 'text': 'Any extra words?', 'default': 'none'},
    {'id': 'q3', 'kind': 'confirm', 'text': 'Post it on LinkedIn?'},
  ],
};

String gigText() => 'Three things before I go on.\n\n```questions\n${jsonEncode(_json)}\n```';

Widget app(Widget child) => MaterialApp(theme: AppTheme.light(), home: Scaffold(body: child));

void main() {
  final set = parseQuestionsJson(jsonEncode(_json))!;

  group('QuestionCards', () {
    testWidgets('choice shows the options with my pick marked, confirm only has its button', (tester) async {
      await tester.pumpWidget(app(SingleChildScrollView(
        child: QuestionCards(
          questions: set,
          answers: const {},
          onAnswer: (_, _) async {},
          onConfirmInClaude: (_) {},
        ),
      )));
      expect(find.text('Mon'), findsOneWidget);
      expect(find.text('Tue (my pick)'), findsOneWidget);
      expect(find.text('Wed'), findsOneWidget);
      expect(find.text('If you skip this: none'), findsOneWidget);
      expect(find.text('Confirm in Claude'), findsOneWidget);
      // The confirm card has no approve, yes or send of its own: one Send, for the text card.
      expect(find.text('Send'), findsOneWidget);
      expect(find.textContaining('Approve'), findsNothing);
      expect(find.text('0 of 2 answered'), findsNothing);
      expect(find.textContaining('(0 of 2 answered)'), findsOneWidget);
    });

    testWidgets('a tap sends the option, a sent text sends the text', (tester) async {
      final sent = <String>[];
      await tester.pumpWidget(app(SingleChildScrollView(
        child: QuestionCards(
          questions: set,
          answers: const {},
          onAnswer: (item, a) async => sent.add('${item.id}=$a'),
          onConfirmInClaude: (_) {},
        ),
      )));
      await tester.tap(find.text('Tue (my pick)'));
      await tester.pump();
      expect(sent, ['q1=Tue']);
      await tester.enterText(find.byType(TextField), 'Make it short');
      await tester.tap(find.text('Send'));
      await tester.pump();
      expect(sent, ['q1=Tue', 'q2=Make it short']);
    });

    testWidgets('confirm opens the session link and nothing else', (tester) async {
      final opened = <Uri>[];
      final sent = <String>[];
      await tester.pumpWidget(app(SingleChildScrollView(
        child: QuestionCards(
          questions: set,
          answers: const {},
          onAnswer: (item, a) async => sent.add(a),
          onConfirmInClaude: opened.add,
        ),
      )));
      await tester.tap(find.text('Confirm in Claude'));
      await tester.pump();
      expect(opened.single.toString(), 'https://claude.ai/code/session_x');
      expect(sent, isEmpty);
    });

    testWidgets('a confirm item stays unanswered even when an answer line exists', (tester) async {
      await tester.pumpWidget(app(SingleChildScrollView(
        child: QuestionCards(
          questions: set,
          answers: const {'q3': RecordedAnswer('yes')},
          onAnswer: (_, _) async {},
          onConfirmInClaude: (_) {},
        ),
      )));
      expect(find.text('Answer: yes'), findsNothing);
    });

    testWidgets('answered cards show the answer, spoken ones say so, and can be changed', (tester) async {
      final sent = <String>[];
      await tester.pumpWidget(app(SingleChildScrollView(
        child: QuestionCards(
          questions: set,
          answers: const {'q1': RecordedAnswer('Mon'), 'q2': RecordedAnswer('short', spoken: true)},
          onAnswer: (item, a) async => sent.add('${item.id}=$a'),
          onConfirmInClaude: (_) {},
        ),
      )));
      expect(find.text('Answer: Mon'), findsOneWidget);
      expect(find.text('Answer: short (said on the call)'), findsOneWidget);
      expect(find.textContaining('(2 of 2 answered)'), findsOneWidget);
      await tester.tap(find.text('Wed'));
      await tester.pump();
      expect(sent, ['q1=Wed']);
    });

    testWidgets('a closed gig takes no taps', (tester) async {
      final sent = <String>[];
      await tester.pumpWidget(app(SingleChildScrollView(
        child: QuestionCards(
          questions: set,
          answers: const {},
          enabled: false,
          onAnswer: (item, a) async => sent.add(a),
          onConfirmInClaude: (_) {},
        ),
      )));
      await tester.tap(find.text('Mon'), warnIfMissed: false);
      await tester.pump();
      expect(sent, isEmpty);
    });

    testWidgets('a failed send keeps the card usable and says so', (tester) async {
      await tester.pumpWidget(app(SingleChildScrollView(
        child: QuestionCards(
          questions: set,
          answers: const {},
          onAnswer: (_, _) async => throw Exception('no'),
          onConfirmInClaude: (_) {},
        ),
      )));
      await tester.tap(find.text('Mon'));
      await tester.pump();
      expect(find.text('Could not send it. Try again.'), findsOneWidget);
    });
  });

  group('thread', () {
    setUp(() => eleven.voiceEnabled = true);

    testWidgets('shows the text, the cards, and writes the answer line as Kostis', (tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = FakeApi(firstText: gigText());
      final board = fakeBoard(api);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: ThreadView(board: board, gigId: 'g1'))));
      await tester.pumpAndSettle();
      expect(find.text('Three things before I go on.'), findsOneWidget);
      expect(find.textContaining('```questions'), findsNothing);
      expect(find.text('Talk it through'), findsOneWidget);
      expect(find.text('Tue (my pick)'), findsOneWidget);

      await tester.tap(find.text('Tue (my pick)'));
      await tester.pumpAndSettle();
      // Kostis is the one the gig was sent to, so it is a reply, written as himself.
      expect(api.writes, ['say:answer q1: Tue']);
      expect(api.actAsSeen, [null]);
      expect(find.text('Answer: Tue'), findsOneWidget);

      // Changing it writes a new line, and the new one wins.
      await tester.tap(find.text('Mon'));
      await tester.pumpAndSettle();
      expect(api.writes.last, 'say:answer q1: Mon');
      expect(find.text('Answer: Mon'), findsOneWidget);
      expect(find.text('Answer: Tue'), findsNothing);
    });

    testWidgets('a gig with broken questions is plain text', (tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = FakeApi(firstText: 'Look:\n```questions\n{oops\n```');
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: ThreadView(board: fakeBoard(api), gigId: 'g1'))));
      await tester.pumpAndSettle();
      expect(find.textContaining('{oops'), findsOneWidget);
      expect(find.text('Talk it through'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('call page', () {
    testWidgets('the call starts only on Start, the tools drive the cards, hang up saves what was said', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = FakeApi(firstText: gigText());
      final voice = FakeVoice();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: CallPage(board: fakeBoard(api), gigId: 'g1', sessionFactory: voice.call),
      ));
      await tester.pumpAndSettle();
      expect(voice.last, isNull, reason: 'no call before the tap');
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('Tue (my pick)'), findsOneWidget);

      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      final s = voice.last!;
      expect(s.started, isTrue);
      expect(s.variables!['agenda_title'], 'Launch details');
      expect(find.text('Listening.'), findsOneWidget);

      // The agent moves to q2 and hears an answer.
      s.tools.showQuestion('q2');
      s.tools.recordAnswer('q2', 'keep it short');
      await tester.pumpAndSettle();
      expect(find.text('Answer: keep it short (said on the call)'), findsOneWidget);

      // A tap on q1 is written at once, and the agent is told.
      await tester.tap(find.text('Mon'));
      await tester.pumpAndSettle();
      expect(api.writes, ['say:answer q1: Mon']);
      expect(s.updates.single, startsWith('Kostis picked Mon for q1 on screen.'));

      await tester.tap(find.byTooltip('Hang up'));
      await tester.pumpAndSettle();
      expect(api.writes, ['say:answer q1: Mon', 'say:answer q2: keep it short (said on the call)']);
      expect(find.textContaining('The call ended'), findsOneWidget);
      expect(find.text('Call again'), findsOneWidget);
    });

    testWidgets('a gig with no questions says so and never builds a call', (tester) async {
      final api = FakeApi(firstText: 'Just talk to me.');
      final voice = FakeVoice();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: CallPage(board: fakeBoard(api), gigId: 'g1', sessionFactory: voice.call),
      ));
      await tester.pumpAndSettle();
      expect(find.text('This conversation has no questions'), findsOneWidget);
      expect(find.text('Start'), findsNothing);
    });
  });
}
