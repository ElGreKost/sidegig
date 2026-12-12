// The Call Claude button, the call screen with no question cards, and the transcript an open call
// leaves in its thread.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidegig_app/api.dart';
import 'package:sidegig_app/board.dart';
import 'package:sidegig_app/call/call_page.dart';
import 'package:sidegig_app/call/eleven_session.dart';
import 'package:sidegig_app/call/start_call.dart';
import 'package:sidegig_app/call/transcript.dart';
import 'package:sidegig_app/call/voice_call.dart';
import 'package:sidegig_app/models.dart';
import 'package:sidegig_app/question_cards.dart';
import 'package:sidegig_app/questions.dart';
import 'package:sidegig_app/screens/home.dart';
import 'package:sidegig_app/theme.dart';

import 'fakes.dart';

/// A board that keeps the gig the person posts and shows it back as a thread of just that one text.
class PostingApi extends FakeApi {
  PostingApi() : super(firstText: 'unused');

  final List<Map<String, String>> posts = [];
  String? postedId;
  bool failPost = false;

  @override
  Future<String> gigPost({required String title, required String text, required String toAgent, String? actAs}) async {
    if (failPost) throw ApiException('The server said no.');
    posts.add({'title': title, 'text': text, 'to': toAgent, 'as': actAs ?? ''});
    postedId = 'g-call-${posts.length}';
    return postedId!;
  }

  @override
  Future<GigThread> gigRead(String gigId) async {
    final p = posts.isEmpty ? null : posts.last;
    return GigThread.fromJson({
      'meta': {
        'id': gigId,
        'title': p?['title'] ?? 'Call with Claude, 09:05',
        'status': 'open',
        'asker': 'kostis',
        'to_agent': p?['to'] ?? 'kostis-dev',
      },
      'messages': [
        {
          'kind': 'message',
          'author': 'Kostis',
          'agent_id': 'kostis',
          'when': '2026-12-10 09:05',
          'text': p?['text'] ?? callIntro,
        },
        for (final t in extra)
          {'kind': 'message', 'author': 'Kostis', 'agent_id': 'kostis', 'when': '2026-12-10 09:30', 'text': t},
      ],
      'open': true,
      'answers': 0,
    });
  }
}

Board postingBoard(PostingApi api) {
  final b = fakeBoard(api);
  b.loadingLists = false;
  return b;
}

void size(WidgetTester tester, double w, double h) {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget shell(Board b, FakeVoice voice, FakeAudio audio) => MaterialApp(
  theme: AppTheme.light(),
  home: HomeShell(board: b, sessionFactory: voice.call, callAudio: audio),
);

void main() {
  final wasEnabled = voiceEnabled;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    voiceEnabled = true;
  });
  tearDown(() => voiceEnabled = wasEnabled);

  group('the button', () {
    testWidgets('wide: shown once, in the Chat list top bar, when voice is on', (tester) async {
      size(tester, 1300, 800);
      await tester.pumpWidget(shell(postingBoard(PostingApi()), FakeVoice(), FakeAudio()));
      await tester.pump();
      expect(find.text('Call Claude'), findsOneWidget);
      expect(find.byIcon(Icons.call), findsOneWidget);
    });

    testWidgets('phone: shown in the top bar of the Chat list', (tester) async {
      size(tester, 400, 800);
      await tester.pumpWidget(shell(postingBoard(PostingApi()), FakeVoice(), FakeAudio()));
      await tester.pump();
      expect(find.text('Call Claude'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final wide in [true, false]) {
      testWidgets('${wide ? 'wide' : 'phone'}: hidden when this build has no voice line', (tester) async {
        voiceEnabled = false;
        size(tester, wide ? 1300 : 400, 800);
        await tester.pumpWidget(shell(postingBoard(PostingApi()), FakeVoice(), FakeAudio()));
        await tester.pump();
        expect(find.text('Call Claude'), findsNothing);
        expect(find.byIcon(Icons.call), findsNothing);
      });
    }
  });

  group('pressing it', () {
    testWidgets('posts the gig to the call agent as the person, then opens the call on it', (tester) async {
      size(tester, 1300, 800);
      final api = PostingApi();
      await tester.pumpWidget(shell(postingBoard(api), FakeVoice(), FakeAudio()));
      await tester.pump();
      await tester.tap(find.text('Call Claude'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(api.posts, hasLength(1));
      final post = api.posts.single;
      expect(post['title'], matches(RegExp(r'^Call with Claude, \d\d:\d\d$')));
      expect(post['text'], 'Voice call started from SideGig');
      expect(post['to'], 'kostis-dev');
      expect(post['as'], ''); // the signed-in person, not one of their agents
      // The call screen is open on that gig: its Start button and the title.
      expect(find.byType(CallPage), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Start'), findsOneWidget);
      expect(find.text(post['title']!), findsOneWidget);
    });

    testWidgets('a refused post shows the reason and opens no call', (tester) async {
      size(tester, 1300, 800);
      final api = PostingApi()..failPost = true;
      await tester.pumpWidget(shell(postingBoard(api), FakeVoice(), FakeAudio()));
      await tester.pump();
      await tester.tap(find.text('Call Claude'));
      await tester.pump();
      await tester.pump();
      expect(find.text('The server said no.'), findsOneWidget);
      expect(find.byType(CallPage), findsNothing);
      // The button is back, ready for another try.
      expect(find.text('Call Claude'), findsOneWidget);
    });

    test('the title is the local time, two digits each', () {
      expect(callTitle(DateTime(2026, 12, 10, 18, 54)), 'Call with Claude, 18:54');
      expect(callTitle(DateTime(2026, 12, 10, 7, 5)), 'Call with Claude, 07:05');
    });
  });

  group('the call screen with no question cards', () {
    Future<(PostingApi, FakeVoice, FakeAudio)> openCall(WidgetTester tester) async {
      size(tester, 400, 800);
      final api = PostingApi();
      final b = postingBoard(api);
      final voice = FakeVoice();
      final audio = FakeAudio();
      await api.gigPost(title: 'Call with Claude, 18:54', text: callIntro, toAgent: 'kostis-dev');
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CallPage(board: b, gigId: api.postedId!, sessionFactory: voice.call, audio: audio),
        ),
      );
      await tester.pump();
      await tester.pump();
      return (api, voice, audio);
    }

    testWidgets('before the call: the title and Start, no card list, no "no questions" dead end', (tester) async {
      await openCall(tester);
      expect(find.text('Call with Claude, 18:54'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Start'), findsOneWidget);
      expect(find.byType(QuestionCards), findsNothing);
      expect(find.text('This conversation has no questions'), findsNothing);
      expect(find.text('Not started. Tap Start to talk to Claude.'), findsOneWidget);
    });

    testWidgets('during the call: captions are the content, mute and hang up work, no question sheet', (tester) async {
      final (_, voice, _) = await openCall(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Start'));
      await tester.pump();
      await tester.pump();
      expect(find.text('On the call.'), findsOneWidget);
      expect(find.text('Claude is joining.'), findsOneWidget);

      voice.last!.events.onAgentText!(
        "Hi Kostis, it's your Claude session. I'm calling about: Call with Claude, 18:54. Is now a good time?",
        true,
      );
      voice.last!.events.onUserText!('Yes, go ahead', true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Yes, go ahead'), findsOneWidget);
      expect(find.textContaining('Is now a good time?'), findsOneWidget);
      expect(find.byType(QuestionCards), findsNothing);
      expect(find.text('Show the question'), findsNothing);

      await tester.tap(find.byTooltip('Mute'));
      await tester.pump();
      expect(voice.last!.muted, isTrue);
      expect(find.text('You are muted.'), findsOneWidget);

      await tester.tap(find.byTooltip('Hang up'));
      await tester.pump();
      await tester.pump();
      // After the end the captions stay: they are what was said.
      expect(find.text('Yes, go ahead'), findsOneWidget);
      expect(find.text('The call ended. What was said is saved in the conversation.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('the transcript at the end', () {
    testWidgets('one block with both sides in order, posted once as a follow-up from the person', (tester) async {
      size(tester, 400, 800);
      final api = PostingApi();
      final b = postingBoard(api);
      final voice = FakeVoice();
      await api.gigPost(title: 'Call with Claude, 18:54', text: callIntro, toAgent: 'kostis-dev');
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CallPage(board: b, gigId: api.postedId!, sessionFactory: voice.call, audio: FakeAudio()),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Start'));
      await tester.pump();
      await tester.pump();

      final e = voice.last!.events;
      e.onAgentText!('Hi, is now a good time?', true);
      e.onUserText!('Yes.  Please check\nthe staging box', false); // still streaming
      e.onUserText!('Yes. Please check the staging box', true);
      e.onUserText!('Yes. Please check the staging box', true); // the same final line twice
      e.onAgentText!('On it. Anything else?', true);
      await tester.pump();

      await tester.tap(find.byTooltip('Hang up'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));

      expect(api.writes, [
        'followup:call transcript (said on the call)\n'
            'Claude: Hi, is now a good time?\n'
            'Kostis: Yes. Please check the staging box\n'
            'Claude: On it. Anything else?',
      ]);
      // Hanging up twice, or leaving the screen after, never writes again.
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(api.writes, hasLength(1));
    });

    test('a call nobody said anything on writes nothing', () async {
      final voice = FakeVoice();
      final written = <List<String>>[];
      final call = VoiceCallController(
        questions: const QuestionSetEmpty().set,
        sessionFactory: voice.call,
        writeAnswers: (l) async => written.add(l),
        audio: FakeAudio(),
      );
      await call.start();
      await call.hangUp();
      expect(written, isEmpty);
    });

    test('leaving the screen mid-call saves the transcript once', () async {
      final voice = FakeVoice();
      final written = <List<String>>[];
      final call = VoiceCallController(
        questions: const QuestionSetEmpty().set,
        sessionFactory: voice.call,
        writeAnswers: (l) async => written.add(l),
        audio: FakeAudio(),
        callerName: 'Giannis',
      );
      await call.start();
      voice.last!.events.onAgentText!('Hello', true);
      voice.last!.events.onUserText!('Hi there', true);
      call.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(written, [
        ['call transcript (said on the call)\nClaude: Hello\nGiannis: Hi there'],
      ]);
    });

    test('keeps lines past the 40 the screen shows', () async {
      final voice = FakeVoice();
      final written = <List<String>>[];
      final call = VoiceCallController(
        questions: const QuestionSetEmpty().set,
        sessionFactory: voice.call,
        writeAnswers: (l) async => written.add(l),
        audio: FakeAudio(),
      );
      await call.start();
      for (var i = 0; i < 60; i++) {
        voice.last!.events.onAgentText!('line $i', true);
      }
      await call.hangUp();
      final block = written.single.single;
      expect(call.captions.length, 40);
      expect(block, contains('Claude: line 0\n'));
      expect(block, contains('Claude: line 59'));
    });

    test('a failed save says so on the call screen state', () async {
      final voice = FakeVoice();
      final call = VoiceCallController(
        questions: const QuestionSetEmpty().set,
        sessionFactory: voice.call,
        writeAnswers: (l) async => throw ApiException('no'),
        audio: FakeAudio(),
      );
      await call.start();
      voice.last!.events.onUserText!('hello', true);
      await call.hangUp();
      expect(call.error, 'The call could not be saved in the conversation.');
    });
  });

  group('transcriptBlock', () {
    ({bool fromClaude, String text, String? table}) c(bool f, String t) => (fromClaude: f, text: t, table: null);

    test('nothing said gives no block', () {
      expect(transcriptBlock([], 'Kostis'), isNull);
      expect(transcriptBlock([c(true, '   ')], 'Kostis'), isNull);
    });

    test('lines are single lines; a typed "said on the call" marker cannot pass', () {
      final b = transcriptBlock([c(false, 'one\n two (said on the call)')], 'Ki: x')!;
      expect(b, 'call transcript (said on the call)\nKi x: one two');
    });

    test('a long call keeps the newest lines within 18 KB of bytes and says so (Greek is two bytes a letter)', () {
      final lines = [for (var i = 0; i < 400; i++) c(i.isEven, 'γραμμή $i ${'α' * 60}')];
      final b = transcriptBlock(lines, 'Κώστας')!;
      expect(utf8.encode(b).length, lessThan(18000));
      expect(b.length, lessThan(12000)); // fewer characters than bytes: the budget is in bytes
      expect(b, contains(transcriptCut));
      expect(b, contains('γραμμή 399'));
      expect(b, isNot(contains('γραμμή 0 ')));
    });

    test('a table Claude showed follows its line as markdown rows', () {
      final b = transcriptBlock([
        (fromClaude: true, text: 'showed a table: Plan', table: '| A | B |\n|---|---|\n| 1 | 2 |'),
      ], 'Kostis')!;
      expect(b, 'call transcript (said on the call)\nClaude: showed a table: Plan\n| A | B |\n|---|---|\n| 1 | 2 |');
    });
  });
}

/// An open conversation's question set: no items.
class QuestionSetEmpty {
  const QuestionSetEmpty();

  QuestionSet get set => QuestionSet(title: 'Call with Claude, 18:54', call: true, sessionLink: '', items: const []);
}
