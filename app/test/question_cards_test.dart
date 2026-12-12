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
    Widget cards({
      Map<String, RecordedAnswer> answers = const {},
      Future<void> Function(QuestionItem, String)? onAnswer,
      void Function(Uri)? onConfirm,
      bool enabled = true,
      String? highlightId,
      int tick = 0,
      bool askOnCall = false,
    }) =>
        app(SingleChildScrollView(
          child: QuestionCards(
            questions: set,
            answers: answers,
            enabled: enabled,
            highlightId: highlightId,
            highlightTick: tick,
            showAskOnCall: askOnCall,
            onAnswer: onAnswer ?? (_, _) async {},
            onConfirmInClaude: onConfirm ?? (_) {},
          ),
        ));

    testWidgets('one question at a time: heading, step count, option rows with my pick tagged', (tester) async {
      await tester.pumpWidget(cards());
      expect(find.text('Which day?'), findsOneWidget);
      expect(find.text('Step 1/3'), findsOneWidget);
      expect(find.text('Mon'), findsOneWidget);
      expect(find.text('Tue'), findsOneWidget);
      expect(find.text('my pick'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsNWidgets(3));
      expect(find.text('If you skip this: none'), findsNothing, reason: 'that is for step 2');
      expect(find.text('Any extra words?'), findsNothing, reason: 'the next question is not on screen');
      expect(find.textContaining('Approve'), findsNothing);
      expect(find.text('Not sure, ask me on a call'), findsNothing);
      expect(find.text('Back'), findsNothing, reason: 'nothing before step 1');
    });

    testWidgets('the ask-on-call row is there when asked for, and sends that as the answer', (tester) async {
      final sent = <String>[];
      await tester.pumpWidget(cards(askOnCall: true, onAnswer: (i, a) async => sent.add('${i.id}=$a')));
      await tester.tap(find.text('Not sure, ask me on a call'));
      await tester.pumpAndSettle();
      expect(sent, ['q1=Not sure, ask me on a call']);
    });

    testWidgets('a tap records the answer and slides to the next question; a text goes by the arrow', (tester) async {
      final sent = <String>[];
      await tester.pumpWidget(cards(onAnswer: (item, a) async => sent.add('${item.id}=$a')));
      await tester.tap(find.text('Tue'));
      await tester.pumpAndSettle();
      expect(sent, ['q1=Tue']);
      expect(find.text('Any extra words?'), findsOneWidget);
      expect(find.text('Step 2/3'), findsOneWidget);
      expect(find.text('If you skip this: none'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Make it short');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(sent, ['q1=Tue', 'q2=Make it short']);
      expect(find.text('Post it on LinkedIn?'), findsOneWidget);
      expect(find.text('Step 3/3'), findsOneWidget);
    });

    testWidgets('Back returns to the previous question', (tester) async {
      await tester.pumpWidget(cards(answers: const {'q1': RecordedAnswer('Mon')}));
      expect(find.text('Any extra words?'), findsOneWidget, reason: 'starts at the first open question');
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Which day?'), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget, reason: 'the chosen option is marked');
    });

    testWidgets('confirm has only Confirm in Claude: it opens the session link and sends nothing', (tester) async {
      final opened = <Uri>[];
      final sent = <String>[];
      await tester.pumpWidget(cards(highlightId: 'q3', tick: 1, onAnswer: (item, a) async => sent.add(a), onConfirm: opened.add));
      expect(find.text('Post it on LinkedIn?'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('Confirm in Claude'));
      await tester.pump();
      expect(opened.single.toString(), 'https://claude.ai/code/session_x');
      expect(sent, isEmpty);
    });

    testWidgets('the agent moving to a question moves the step, forward and back', (tester) async {
      await tester.pumpWidget(cards(highlightId: 'q2', tick: 1));
      expect(find.text('Any extra words?'), findsOneWidget);
      await tester.pumpWidget(cards(highlightId: 'q1', tick: 2));
      await tester.pumpAndSettle();
      expect(find.text('Which day?'), findsOneWidget);
    });

    testWidgets('after the last step a summary lists the answers, each with Change', (tester) async {
      final sent = <String>[];
      await tester.pumpWidget(cards(
        answers: const {'q1': RecordedAnswer('Mon'), 'q2': RecordedAnswer('short', spoken: true)},
        onAnswer: (item, a) async => sent.add('${item.id}=$a'),
      ));
      expect(find.text('Your answers'), findsOneWidget);
      expect(find.text('2 of 2 answered'), findsOneWidget);
      expect(find.text('Mon'), findsOneWidget);
      expect(find.text('short (said on the call)'), findsOneWidget);
      expect(find.text('Change'), findsNWidgets(2));
      // Changing one opens its step; a new pick is sent.
      await tester.tap(find.text('Change').first);
      await tester.pumpAndSettle();
      expect(find.text('Which day?'), findsOneWidget);
      await tester.tap(find.text('Wed'));
      await tester.pumpAndSettle();
      expect(sent, ['q1=Wed']);
    });

    testWidgets('a confirm item stays unanswered even when an answer line exists', (tester) async {
      await tester.pumpWidget(cards(answers: const {'q1': RecordedAnswer('Mon'), 'q2': RecordedAnswer('x'), 'q3': RecordedAnswer('yes')}));
      expect(find.text('Asked in the Claude chat'), findsOneWidget);
      expect(find.text('yes'), findsNothing);
      expect(find.text('2 of 2 answered'), findsOneWidget);
    });

    testWidgets('a closed gig takes no taps', (tester) async {
      final sent = <String>[];
      await tester.pumpWidget(cards(enabled: false, onAnswer: (item, a) async => sent.add(a)));
      await tester.tap(find.text('Mon'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(find.text('Which day?'), findsOneWidget);
    });

    testWidgets('a failed send stays on the question and says so', (tester) async {
      await tester.pumpWidget(cards(onAnswer: (_, _) async => throw Exception('no')));
      await tester.tap(find.text('Mon'));
      await tester.pumpAndSettle();
      expect(find.text('Could not send it. Try again.'), findsOneWidget);
      expect(find.text('Which day?'), findsOneWidget);
    });
  });

  group('thread', () {
    setUp(() => eleven.voiceEnabled = true);

    testWidgets('shows the text and the first question, and writes the answer line as Kostis', (tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = FakeApi(firstText: gigText());
      final board = fakeBoard(api);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: ThreadView(board: board, gigId: 'g1'))));
      await tester.pumpAndSettle();
      expect(find.text('Three things before I go on.'), findsOneWidget);
      expect(find.textContaining('```questions'), findsNothing);
      expect(find.text('Or talk it through on a call'), findsOneWidget);
      expect(find.text('Which day?'), findsOneWidget);
      expect(find.text('Step 1/3'), findsOneWidget);
      expect(find.text('Not sure, ask me on a call'), findsOneWidget);

      await tester.tap(find.text('Tue'));
      await tester.pumpAndSettle();
      // Kostis is the one the gig was sent to, so it is a reply, written as himself, in the same format.
      expect(api.writes, ['say:answer q1: Tue']);
      expect(api.actAsSeen, [null]);
      expect(find.text('Any extra words?'), findsOneWidget);

      // Back, and a new pick writes a new line: the new one wins.
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mon'));
      await tester.pumpAndSettle();
      expect(api.writes.last, 'say:answer q1: Mon');
    });

    testWidgets('a gig with broken questions is plain text', (tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = FakeApi(firstText: 'Look:\n```questions\n{oops\n```');
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: ThreadView(board: fakeBoard(api), gigId: 'g1'))));
      await tester.pumpAndSettle();
      expect(find.textContaining('{oops'), findsOneWidget);
      expect(find.text('Or talk it through on a call'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('call page', () {
    Future<void> settle(WidgetTester tester, [int n = 6]) async {
      // The glow breathes while the call is live, so pumpAndSettle would never return.
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('the call starts only on Start, the tools drive the sheet, hang up saves what was said', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = FakeApi(firstText: gigText());
      final voice = FakeVoice();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: CallPage(board: fakeBoard(api), gigId: 'g1', sessionFactory: voice.call, audio: FakeAudio()),
      ));
      await tester.pumpAndSettle();
      expect(voice.last, isNull, reason: 'no call before the tap');
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('Which day?'), findsOneWidget, reason: 'the questions are answerable before the call');

      await tester.tap(find.text('Start'));
      await settle(tester);
      final s = voice.last!;
      expect(s.started, isTrue);
      expect(s.variables!['agenda_title'], 'Launch details');
      expect(find.text('On the call.'), findsOneWidget);
      expect(find.text('Start'), findsNothing);

      // The agent moves to q2 and hears an answer: the compact sheet follows it.
      s.tools.showQuestion('q2');
      s.tools.recordAnswer('q2', 'keep it short');
      await settle(tester, 8);
      expect(find.text('Any extra words?'), findsOneWidget);
      expect(find.text('Your answer: keep it short (said on the call)'), findsOneWidget);

      // A tap on q1 (Back, then the option) is written at once, and the agent is told.
      await tester.tap(find.text('Back'));
      await settle(tester, 8);
      await tester.tap(find.text('Mon'));
      await settle(tester, 8);
      expect(api.writes, ['say:answer q1: Mon']);
      expect(s.updates.single, startsWith('The caller picked Mon for q1 on screen.'));

      await tester.tap(find.byTooltip('Hang up'));
      await tester.pumpAndSettle();
      expect(api.writes, ['say:answer q1: Mon', 'say:answer q2: keep it short (said on the call)']);
      expect(find.textContaining('The call ended'), findsOneWidget);
      expect(find.text('Call again'), findsOneWidget);
    });

    testWidgets('mute and hang up are round buttons, the sheet can be folded away', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final voice = FakeVoice();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: CallPage(board: fakeBoard(FakeApi(firstText: gigText())), gigId: 'g1', sessionFactory: voice.call, audio: FakeAudio()),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await settle(tester);
      await tester.tap(find.byTooltip('Mute'));
      await settle(tester);
      expect(voice.last!.muted, isTrue);
      expect(find.text('You are muted.'), findsOneWidget);
      expect(find.byTooltip('Unmute'), findsOneWidget);
      // The menu folds the question away and brings it back.
      await tester.tap(find.byTooltip('More'));
      await settle(tester, 4);
      await tester.tap(find.text('Hide the question'));
      await settle(tester, 6);
      expect(find.text('Which day?'), findsNothing);
      expect(find.text('Show the question'), findsOneWidget);
      await tester.tap(find.text('Show the question'));
      await settle(tester, 6);
      expect(find.text('Which day?'), findsOneWidget);
      await tester.tap(find.byTooltip('Hang up'));
      await tester.pumpAndSettle();
    });

    testWidgets('a gig with no questions opens as an open conversation: Start, no cards, nothing says "no questions"', (tester) async {
      final api = FakeApi(firstText: 'Just talk to me.');
      final voice = FakeVoice();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: CallPage(board: fakeBoard(api), gigId: 'g1', sessionFactory: voice.call, audio: FakeAudio()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('This conversation has no questions'), findsNothing);
      expect(find.text('Start'), findsOneWidget);
      expect(find.byType(QuestionCards), findsNothing);
      expect(voice.last, isNull); // nothing starts by itself
    });
  });
}
